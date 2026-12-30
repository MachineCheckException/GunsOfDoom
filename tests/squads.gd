extends SceneTree
## Real map and runner physics, no socket. Exercise all slots together, then
## stage isolated decisions so another bot cannot hide a missed assertion.
const Match = preload("res://logic/team_match.gd")
const Wire = preload("res://logic/net_wire.gd")
const Runner = preload("res://logic/runner.gd")
const Marks = preload("res://logic/net_spawns.gd")
var arena := Match.new()
var bodies: Array[Runner] = []
var failures := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(arena)

func _check(condition: bool, why: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL squads ", why)

func _formation(delta: float) -> void:
	var empty: Array[Runner] = []
	arena._refresh_contacts()
	for team in 2:
		_check(arena._sides[team].alive.size() == Wire.TEAM_SIZE, "incomplete roster")
	for slot in Wire.TEAM_SIZE:
		var red := arena._brains[slot]
		var yellow := arena._brains[slot + Wire.TEAM_SIZE]
		var route := red._lane.duplicate()
		route.reverse()
		_check(route == yellow._lane, "wrong direction for slot %d" % slot)
	# Don't let a kill or respawn hide a bot trapped in a crowd.
	for tick in 700:
		for slot in Wire.TEAM_SLOTS:
			var body := bodies[slot]
			var allies := arena._sides[Wire.side(slot)].alive
			var command := arena._brains[slot].decide(body, empty, allies, delta, arena._commands[slot])
			body.run_tick(command, delta, arena._sound)
	var left := [0, 0]
	for slot in Wire.TEAM_SLOTS:
		var team := Wire.side(slot)
		if bodies[slot].position.distance_to(Marks.feet(team * 8)) >= 12:
			left[team] += 1
	_check(left.min() >= Wire.TEAM_SIZE * 0.9, "queue at spawn positions %s" % [left])
	print("Squads clear of base at 10 s ", left)

func _attention() -> void:
	var brain := arena._brains[0]
	brain.reset(0)
	var first := brain._lane.duplicate()
	brain.reset(0, 1)
	_check(brain._lane != first, "repeated flank after death")
	var actor := bodies[0]
	var friend := bodies[1]
	var runner := bodies[Wire.TEAM_SIZE]
	var threat := bodies[Wire.TEAM_SIZE + 1]
	var enemies: Array[Runner] = [runner]
	var allies: Array[Runner] = [actor]
	actor.reset(Marks.feet(12))
	actor.yaw = -PI / 2
	runner.reset(actor.position + Vector3.BACK * 3)
	brain._scan_enemies(actor, enemies, allies)
	_check(not brain._focus and brain._pursuit <= 0, "located silent enemy behind back")
	runner.velocity = Vector3.FORWARD * Runner.WALK
	brain._scan_enemies(actor, enemies, allies)
	_check(not brain._focus and brain._pursuit <= 0, "velocity alone leaked a position")
	brain.hear(actor, runner.position, 6.0, &"step")
	_check(not brain._focus and brain._pursuit > 0, "missed footsteps or aimed before turning")
	runner.reset(actor.position + Vector3.FORWARD * 9)
	runner.yaw = actor.yaw
	threat.reset(actor.position + Vector3.FORWARD * 11 + Vector3.LEFT * 3)
	threat.yaw = PI / 2
	enemies.append(threat)
	brain._scan_enemies(actor, enemies, allies)
	_check(brain._focus == threat, "ignored a weapon pointed at us")
	friend.reset(actor.position.lerp(threat.position, 0.5))
	allies.append(friend)
	brain._scan_enemies(actor, enemies, allies)
	_check(brain._focus == runner, "failed to switch after an ally crossed the muzzle")
	actor.reset(Marks.feet(8))
	runner.reset(Marks.feet(9))
	runner.cooldown = 5
	enemies.pop_back()
	brain.reset(0)
	brain._leg = brain._lane.size()
	brain._scan_enemies(actor, enemies, allies)
	var patrol := brain._destination(actor, enemies)
	_check(not brain._focus and brain._pursuit <= 0 and patrol != runner.position,
			"tracked a target through the bridge")

func _obstructions(delta: float) -> void:
	var brain := arena._brains[Wire.TEAM_SIZE - 1]
	var actor := bodies[0]
	var friend := bodies[1]
	var enemy := bodies[Wire.TEAM_SIZE]
	var enemies: Array[Runner] = [enemy]
	var allies: Array[Runner] = [actor, friend]
	for distance in [3, 12]:
		brain.reset(Wire.TEAM_SIZE - 1)
		actor.reset(Marks.feet(12))
		actor.yaw = -PI / 2
		enemy.reset(actor.position + Vector3.FORWARD * float(distance))
		friend.reset(actor.position.lerp(enemy.position, 0.5))
		var fired := false
		for tick in 180:
			var cmd := brain.decide(actor, enemies, allies, delta)
			actor.run_tick(cmd, delta, arena._sound)
			if not cmd.shoot:
				continue
			var ally := Vector4(friend.position.x, friend.position.y, friend.position.z, Runner.STANDING)
			for dir in actor.shot_directions():
				_check(Match.cylinder_distance(actor.eye(), dir, ally) < 0, "shot through teammate")
			fired = true
			break
		_check(fired, "failed to step past stationary teammate at %dm" % distance)

func _loadout(actor: Runner, upgraded: bool) -> void:
	actor.reset_inventory()
	if upgraded:
		actor.credits = Runner.Ballistics.price(1) + Runner.Ballistics.price(2)
		_check(actor.purchase(1) and actor.purchase(2) and actor.credits == 0, "bot purchase")
		actor.select(1, arena._sound)
	actor.reset(Marks.feet(12))
	actor.yaw = -PI / 2

func _weapons(delta: float) -> void:
	var brain := arena._brains[Wire.TEAM_SIZE - 1]
	var actor := bodies[0]
	var enemy := bodies[Wire.TEAM_SIZE]
	var enemies: Array[Runner] = [enemy]
	var allies: Array[Runner] = [actor]
	for weapon: int in [Runner.Ballistics.PISTOL, 1, 2]:
		var distance := 3 if weapon == 2 else 18
		_loadout(actor, weapon != Runner.Ballistics.PISTOL)
		enemy.reset(actor.position + Vector3.FORWARD * float(distance))
		brain.reset(Wire.TEAM_SIZE - 1)
		var shots: Array[int] = []
		for tick in 300:
			var cmd := brain.decide(actor, enemies, allies, delta)
			actor.run_tick(cmd, delta, arena._sound)
			if not cmd.shoot:
				continue
			_check(actor.cooldown == 0 and tick * delta >= 0.32, "instant shot")
			_check(actor.weapon == weapon, "wrong weapon")
			shots.append(tick)
			actor.cooldown = Runner.Ballistics.cooldown_ticks(actor.weapon)
			actor.kick_weapon()
			if shots.size() == 4 or distance < 5:
				break
		_check(not shots.is_empty(), "never engaged at %dm" % distance)
		if distance > 5:
			var cadence := 17 if weapon == Runner.Ballistics.PISTOL else Runner.Ballistics.PULSE_COOLDOWN
			_check(shots.size() == 4 and shots[1] - shots[0] == cadence
					and shots[3] - shots[0] >= 2 * cadence + 28,
					"missing short burst or recoil recovery %s" % [shots])

func _reload(delta: float, upgraded: bool) -> void:
	var brain := arena._brains[0]
	var actor := bodies[0]
	var enemy := bodies[Wire.TEAM_SIZE]
	var enemies: Array[Runner] = [enemy]
	var allies: Array[Runner] = [actor]
	var cmd := arena._commands[0]
	_loadout(actor, upgraded)
	var duration := Runner.Ballistics.reload_duration(actor.weapon)
	enemy.reset(Marks.feet(6))
	brain.reset(0)
	actor.magazines[actor.weapon - 1] = 4
	var top_ups := 0
	for tick in duration + 80:
		brain.decide(actor, enemies, allies, delta, cmd)
		top_ups += int(cmd.reload)
		actor.run_tick(cmd, delta, arena._sound)
	_check(top_ups == 1 and actor.ammo() == Runner.Ballistics.MAG_SIZE, "missed safe reload")

	# Fire the last shot, then let the opponent run into shotgun range and
	# back out. Swapping halfway would cancel the reload and strand the bot.
	actor.reset(Marks.feet(12))
	actor.yaw = -PI / 2
	actor.magazines[actor.weapon - 1] = 1
	brain.reset(0)
	var shots := 0
	var busy := 0
	var moved := false
	for tick in duration + 200:
		var loading := actor.reload_ticks > 0
		var near := loading and actor.reload_ticks > duration * 0.65
		enemy.position = actor.position + Vector3.FORWARD * (3.0 if near else 8.0)
		brain.decide(actor, enemies, allies, delta, cmd)
		if loading:
			busy += 1
			moved = moved or not cmd.move.is_zero_approx()
			_check(not cmd.shoot and not cmd.reload and not cmd.switch_to, "interrupted reload")
		actor.run_tick(cmd, delta, arena._sound)
		if cmd.shoot:
			_check(actor.can_fire(), "dry fire")
			actor.cooldown = Runner.Ballistics.cooldown_ticks(actor.weapon)
			actor.kick_weapon()
			shots += 1
			if shots == 2:
				break
	_check(moved and shots == 2 and busy == duration and actor.ammo() == Runner.Ballistics.MAG_SIZE - 1,
			"failed to evade, refill and resume shooting")

func _support(delta: float) -> void:
	var count := [0, 0]
	for f: Match.Fighter in arena.fighters.values():
		if arena._bot_primary(f) == Runner.Ballistics.RIVET:
			count[f.team] += 1
	_check(count == [5, 5], "covering wave on both sides")
	var slot := Wire.TEAM_SIZE - 1
	var fighter := arena.fighters[-1 - slot]
	var gunner := fighter.body
	var brain := arena._brains[slot]
	var target := bodies[Wire.TEAM_SIZE]
	var enemies: Array[Runner] = [target]
	var allies: Array[Runner] = [gunner]
	var cmd := arena._commands[slot]
	_loadout(gunner, false)
	gunner.credits = 399
	arena._move(fighter, delta)
	_check(gunner.credits == 399 and gunner.weapon == Runner.Ballistics.PISTOL, "saving for a box gun")
	gunner.credits += 1
	arena._move(fighter, delta)
	_check(gunner.weapon == Runner.Ballistics.RIVET and gunner.credits == 0 and gunner.ammo() == 100,
		"earned purchase, no bot grant")
	gunner.reset(Marks.feet(12))
	gunner.yaw = -PI / 2
	target.reset(gunner.position + Vector3.FORWARD * 14)
	brain.reset(slot)
	var shots: Array[int] = []
	for tick in 220:
		brain.decide(gunner, enemies, allies, delta, cmd)
		gunner.run_tick(cmd, delta, arena._sound)
		if not cmd.shoot:
			continue
		_check(gunner.can_fire() and gunner.aim_blend == 1.0, "aimed gunner before burst")
		if not shots.is_empty() and tick - shots.back() > 25:
			break
		shots.append(tick)
		gunner.kick_weapon()
	_check(shots.size() >= 8 and shots.size() <= 12, "suppressive burst %s" % [shots])
	if shots.size() >= 8:
		# The pilot may wait a tick to line up the target again.
		var fastest := 100
		for i in range(1, shots.size()):
			fastest = mini(fastest, shots[i] - shots[i - 1])
		_check(shots[1] - shots[0] >= 8 and fastest == 5, "support bot spins up %s" % [shots])
	enemies.clear()
	brain.decide(gunner, enemies, allies, delta, cmd)
	_check(not cmd.aim and not cmd.shoot, "pooled command released aim when target disappeared")
	arena._die(fighter, null)
	_check(gunner.weapon == Runner.Ballistics.PISTOL and gunner.spin == 0 and not gunner.has_weapon(Runner.Ballistics.RIVET),
		"covering bot pays again next life")

func _physics_process(delta: float) -> bool:
	if arena.get_physics_process_delta_time() <= 0:
		return false
	arena._rng.seed = 1314
	for slot in Wire.TEAM_SLOTS:
		bodies.append(arena._create_fighter(-slot - 1, slot).body)
		arena._brains[slot]._pilot._rng.seed = 2357 + slot
	_formation(delta)
	_attention()
	_obstructions(delta)
	_weapons(delta)
	_reload(delta, false)
	_reload(delta, true)
	_support(delta)
	if failures == 0:
		print("PASS squads: waves, hearing, sight, muzzle safety, flanking, weapon choice, RIVET support, bursts and reloads")
	quit(1 if failures else 0)
	return false
