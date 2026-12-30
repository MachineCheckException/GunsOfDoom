extends SceneTree
## A magazine fired at a standing target, then a predicted runner and a real
## match driven by identical packed commands. No sockets or frame timers.
const Arena = preload("res://logic/arena_match.gd")
const Command = preload("res://logic/controls.gd")
const Guns = preload("res://logic/ballistics.gd")
const Hit = preload("res://logic/hit_zones.gd")
const Inputs = preload("res://logic/net_input.gd")
const Runner = preload("res://logic/runner.gd")
const Wire = preload("res://logic/net_wire.gd")
const DT := 1.0 / Wire.HZ
var room := Arena.new()
var volley := PackedByteArray()
var failed := false
var matches := 0

class Series:
	var hits := 0
	var damage := 0

func _check(ok: bool, why: String) -> void:
	if not ok:
		if not failed:
			printerr("FAIL weapon balance: ", why, " at tick ", room.tick)
		failed = true

# No recoil compensation. Aim at the torso by default using the actual server
# volumes and damage curves. A shotgun shell counts once regardless of pellets.
func _series(weapon: int, metres: float, ticks: int, aimed := false,
		speed := 0.0, air := false, count := Guns.MAG_SIZE, height := 1.12) -> Series:
	var gun := Guns.new()
	gun.profile = weapon
	gun.steady = 1.0 if aimed else 0.0
	var origin := Vector3.UP * Runner.EYE
	var box := Vector4(metres, 0, 0, Runner.STANDING)
	var pitch := atan((height - Runner.EYE) / metres)
	var result := Series.new()
	_check(ticks >= Guns.cooldown_ticks(weapon), "impossible firing rate")
	for shot in count:
		var wait := 16 if shot == 0 else ticks
		if shot > 0 and shot % Guns.capacity(weapon) == 0:
			wait = Guns.reload_duration(weapon) + (Guns.AIM_TICKS[weapon - 1] if aimed else 0)
		for i in wait:
			gun.tick(DT, Vector3.FORWARD * speed, not air, false)
		var amount := 0
		for ray in gun.directions(0.0, pitch, Guns.projectile_count(weapon) > 1):
			var contact := Hit.intersect(origin, ray, box)
			if contact.x >= 0:
				amount += Guns.damage(weapon, contact.x, int(contact.y))
		if amount > 0:
			result.hits += 1
		result.damage += amount
		gun.kick(Guns.projectile_count(weapon) > 1)
	print("%s %dm %dt aim=%s v=%.2f air=%s hits=%d/%d damage=%d" % [
		Guns.weapon_name(weapon), metres, ticks, aimed, speed, air, result.hits, count, result.damage])
	return result

func _targets() -> void:
	_check(_series(4, 30, 42).hits <= 3, "no accurate PIKE taps from the hip")
	_check(_series(4, 30, 31, true).hits < 12, "rapid follow-up shots are less precise")
	_check(_series(4, 30, 42, true, Guns.AIM_SPEED[3]).hits < 12, "moving scope")
	_check(_series(4, 30, 42, true, 0.0, true).hits <= 2, "jumping scope")
	_check(_series(4, 30, 42, true).hits == 30, "settled scope")
	_check(_series(4, 90, 42, true).hits == 30, "settled long-range scope")
	_check(_series(1, 30, 28).hits == 30, "paced rifle taps")
	_check(_series(1, 30, 10).hits < 15, "rifle burst climb")
	_check(_series(2, 3, 43).damage >= 3000, "shotgun up close")
	_check(_series(2, 10, 43).damage < 1200, "shotgun limited reach")
	var rifle := _series(1, 8, 10, false, Runner.RUN)
	_check(_series(3, 8, 5, false, Runner.RUN).hits > rifle.hits, "SMG mobility up close")
	_check(_series(3, 30, 5).hits < 15, "SMG long spray")
	_check(_series(5, 6, 17).damage == 270, "starter at close range")
	_check(_series(5, 9, 17, false, 0.0, false, 6, Runner.EYE).damage == 102, "six DART headshots")
	_check(_series(5, 20, 17).hits < _series(5, 20, 20).hits, "paced pistol taps beat spam")
	if "--sample" in OS.get_cmdline_user_args():
		for distance in [5, 10, 20, 30]:
			_series(4, distance, 42, false, 0.0, false, 900)
			_series(4, distance, 42, false, Runner.RUN, false, 900)
			_series(4, distance, 42, true, 0.0, true, 900)
			_series(4, distance, 42, true, Guns.AIM_SPEED[3], false, 900)
			_series(4, distance, 31, true, 0.0, false, 900)
			_series(4, distance, 42, true, 0.0, false, 900)

func _input_at(tick: int, pike: bool) -> Command:
	var cmd := Command.new()
	if pike:
		cmd.aim = (tick >= 26 and tick < 359) or (tick >= 384 and tick < 401)
		cmd.shoot = tick in [0, 42, 84, 115, 157, 199, 241, 283, 317, 359, 401, 443]
		if tick >= 177 and tick < 210:
			cmd.move = Vector2.RIGHT
		cmd.jump = tick == 233
		cmd.crouch = tick >= 425
		# Draw the sidearm and switch back on the next available tick.
		if tick == 284:
			cmd.switch_to = Guns.PISTOL
		elif tick == 285:
			cmd.switch_to = Guns.PIKE
	else:
		cmd.aim = tick >= 26
		cmd.shoot = tick >= 0
		if tick >= 30 and tick < 60:
			cmd.move = Vector2.RIGHT
		cmd.jump = tick == 75
	return cmd

func _pike_at(tick: int, body: Runner, ray: Vector3) -> void:
	var cone := rad_to_deg(body.ballistics.deviation())
	match tick:
		0: _check(ray.angle_to(Vector3.RIGHT) > deg_to_rad(3.0), "PIKE opening shot")
		42: _check(body.aim_blend > 0.99 and cone > 3.0, "PIKE 17/18 ADS")
		84, 157, 283: _check(ray == Vector3.RIGHT, "reset on tick 42")
		115: _check(cone > 2.0, "PIKE at minimum interval")
		199: _check(cone > 2.5, "PIKE strafe")
		241: _check(cone > 20.0, "PIKE jump")
		317: _check(body.aim_blend == 1.0 and cone > 1.5, "double swap keeps recovery")
		359: _check(body.aim_blend > 0.90 and cone > 4.0, "release after full scope")
		401: _check(body.aim_blend > 0.80 and cone > 4.0, "release after partial scope")
		443: _check(body.crouched and cone >= 10.0, "crouching cannot replace ADS")

func _event(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT:
		volley = data

func _compare(local: Runner, peer: Arena.Fighter, weapon: int) -> void:
	var writer := Inputs.new()
	for body: Runner in [local, peer.body]:
		body.reset_inventory(true)
		body.weapon = weapon
		body.reset(Vector3.UP * 0.005)
	var pike := weapon == Guns.PIKE
	for tick in range(-16, 444 if pike else 125):
		var cmd := _input_at(tick, pike)
		local.run_tick(cmd, DT, room._sound)
		if pike and cmd.shoot:
			_check(local.weapon == Guns.PIKE and local.can_fire(), "missing PIKE shot")
		var predicted := PackedVector3Array()
		if local.wants_shot(cmd.shoot):
			predicted = local.shot_directions()
			_check(predicted == local.shot_directions(), "preview consumed a random draw")
			if pike:
				_pike_at(tick, local, predicted[0])
			elif weapon == 1 and tick in [0, 10, 20]:
				_check(predicted[0] == Vector3.RIGHT, "three exact PULSE shots")
			local.kick_weapon()
		volley.clear()
		_check(writer.push(cmd, local, room.tick, true), "active input unexpectedly suppressed")
		room._inputs(peer, writer.encode(peer.life, peer.received + 1, peer.ack))
		room.tick += 1
		room._advance(DT)
		_check(peer.body.gear() == local.gear() and peer.body.extra_gear() == local.extra_gear() and peer.body.aim_blend == local.aim_blend, "gear or ADS mismatch")
		_check(predicted.is_empty() == volley.is_empty(), "trigger mismatch")
		if not volley.is_empty():
			var start := Wire.vector(volley, 3)
			var ends := Wire.endpoints(volley)
			_check(ends.size() == predicted.size(), "pellet count mismatch")
			for i in mini(ends.size(), predicted.size()):
				_check(start.direction_to(ends[i]).distance_to(predicted[i]) < 0.00001, "server direction mismatch")
				matches += 1

func _initialize() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	shape.shape = box
	floor_body.position.y = -0.5
	floor_body.add_child(shape)
	root.add_child(floor_body)
	root.add_child(room)
	room.outgoing.connect(_event)
	_run.call_deferred()

func _run() -> void:
	_targets()
	await physics_frame
	var peer := room._create_fighter(1)
	peer.aim_enabled = true
	var player := Arena.PLAYER_SCENE.instantiate()
	player.set_script(Runner)
	room.add_child(player)
	for id in range(1, Guns.WEAPON_COUNT + 1):
		var before := matches
		_compare(player, peer, id)
		_check(matches > before, "no verified trajectories for %d" % id)
		if id == Guns.RIVET:
			_check(matches == 108, "original six trajectory count")
	if not failed:
		print("PASS: target series and ", matches, " predicted trajectories matched the server")
	quit(1 if failed else 0)
