extends SceneTree
## Local physics only. Add "-- --all" for all spawn pairs and individual lanes.
const Bot = preload("res://logic/arena_bot.gd")
const Runner = preload("res://logic/runner.gd")
const Sound = preload("res://logic/sound.gd")
const Spawns = preload("res://logic/net_spawns.gd")
const HitZones = preload("res://logic/hit_zones.gd")
const Ballistics = preload("res://logic/ballistics.gd")

class Scout extends Bot:
	# A long-range kill must not conceal a door the bot cannot walk through.
	func _sight(_space: PhysicsDirectSpaceState3D, _actor: Runner, _target: Runner) -> Vector3:
		return Vector3.INF

var brain := Bot.new()
var actor: Runner
var target: Runner
var sound := Sound.new()
var failures := 0
var runs := 0
var ticks := 0
var lanes := 0

func _body() -> Runner:
	var node: Node = load("res://scenes/player.tscn").instantiate()
	node.set_script(Runner)
	root.add_child(node)
	return node

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = load("res://art/dust_ii/collision.res")
	map.add_child(hull)
	root.add_child(map)
	sound.muted = true
	root.add_child(sound)
	actor = _body()
	target = _body()

func _fire() -> int:
	actor.update_camera()
	var start := actor.camera.global_position
	var space := actor.get_world_3d().direct_space_state
	var pos := target.position
	var hitbox := Vector4(pos.x, pos.y, pos.z, Runner.CROUCHED if target.crouched else Runner.STANDING)
	var damage := 0
	for dir in actor.shot_directions():
		var impact := HitZones.intersect(start, dir, hitbox)
		var length := impact.x
		if length >= 0 and space.intersect_ray(
				PhysicsRayQueryParameters3D.create(start, start + dir * length, 1)).is_empty():
			damage += Ballistics.damage(actor.weapon, length, int(impact.y))
	actor.cooldown = Ballistics.cooldown_ticks(actor.weapon)
	actor.kick_weapon()
	return damage

func _exposed() -> bool:
	var space := actor.get_world_3d().direct_space_state
	var height := Runner.CROUCHED if target.crouched else Runner.STANDING
	for h: float in [height * 0.61, height - 0.17]:
		var aim := target.position + Vector3.UP * h
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(actor.eye(), aim, 1)).is_empty():
			return true
	return false

func _duel(start: int, end: int, delta: float, moving := false) -> void:
	brain.reset()
	brain._rng.seed = 1101 + start * 100 + end
	actor.reset_inventory()
	if start == end:
		# This encounter specifically checks the switch to a purchased
		# shotgun when the opponent crosses the bot's path.
		actor.credits = Ballistics.price(1) + Ballistics.price(2)
		if not actor.purchase(1) or not actor.purchase(2):
			printerr("FAIL bot loadout fixture")
			failures += 1
			return
		actor.select(1, sound)
	actor.reset(Spawns.feet(start))
	actor.yaw = Spawns.POINTS[start].w
	target.reset(Spawns.feet(end))
	runs += 1
	var shots := 0
	for i in 2450:
		ticks += 1
		if moving:
			# Leave top mid, cross the lane, then crouch near the turn to long.
			var input := Runner.Command.new()
			input.move.x = float(target.position.x < 3)
			input.crouch = input.move.x == 0
			target.run_tick(input, delta, sound)
		var cmd := brain.decide(actor, target, delta)
		if cmd.look.length() > 3.25 * delta or (cmd.shoot and (i * delta < 0.4 or not _exposed())):
			printerr("FAIL instant turn, early shot or blocked sight line")
			break
		actor.run_tick(cmd, delta, sound)
		if cmd.shoot and not actor.can_fire():
			printerr("FAIL bot fired during cooldown or reload")
			break
		if cmd.shoot:
			shots += 1
			target.hp -= _fire()
			if target.hp <= 0:
				if start == end and (actor.weapon != 2 or actor.position.distance_to(target.position) < 0.5):
					printerr("FAIL close-range weapon or retreat")
					break
				return
	failures += 1
	printerr("FAIL route ", start, " -> ", end, " at ", actor.position, " shots=", shots, " hp=", target.hp)

func _walk_lanes(delta: float) -> void:
	var scout := Scout.new()
	var graph := scout._lanes
	for start in graph.get_point_ids():
		for end in graph.get_point_connections(start):
			scout.reset()
			actor.reset(graph.get_point_position(start) + Vector3.UP * 0.02)
			target.reset(graph.get_point_position(end) + Vector3.UP * 0.02)
			lanes += 1
			for i in 420:
				ticks += 1
				actor.run_tick(scout.decide(actor, target, delta), delta, sound)
				if actor.position.distance_to(target.position) < 0.42:
					break
			if actor.position.distance_to(target.position) >= 0.42:
				failures += 1
				printerr("FAIL lane ", start, " -> ", end, " at ", actor.position)

func _physics_process(delta: float) -> bool:
	# move_and_slide() needs one completed physics frame before batch simulation.
	if actor.get_physics_process_delta_time() <= 0:
		return false
	var count := Spawns.POINTS.size()
	var all_pairs := "--all" in OS.get_cmdline_user_args()
	for start in count:
		if all_pairs:
			for end in count:
				if start != end:
					_duel(start, end, delta)
		else:
			_duel(start, (start + 8) % count, delta)
	_duel(7, 15, delta, true)
	_duel(12, 12, delta) # Actors can briefly overlap when crossing.
	if all_pairs:
		_walk_lanes(delta)
	print("PASS" if failures == 0 else "FAIL", " bot duels=", runs, " lanes=", lanes,
		" ticks=", ticks, " failures=", failures)
	quit(1 if failures else 0)
	return false
