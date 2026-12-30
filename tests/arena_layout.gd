extends SceneTree
## Exercise compact arenas against the shipped collision mesh and real runner.
const Layout = preload("res://logic/arena_layout.gd")
const Runner = preload("res://logic/runner.gd")
const Sound = preload("res://logic/sound.gd")
const Command = preload("res://logic/controls.gd")
const PLAYER = preload("res://scenes/player.tscn")
const DT := 1.0 / 70.0
var layout := Layout.new()
var sound := Sound.new()
var space: PhysicsDirectSpaceState3D
var actor: Runner
var enemy: Runner
var failures := 0
var routes := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	root.add_child(layout)
	sound.muted = true
	root.add_child(sound)
	actor = _runner()
	enemy = _runner()
	layout.configure(Layout.LONG, true)

func _runner() -> Runner:
	var node := PLAYER.instantiate()
	node.set_script(Runner)
	root.add_child(node)
	return node

func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", reason)

func _at(p: Vector2, height := 0.005) -> Vector3:
	return Vector3(p.x / 40.0, height, -p.y / 40.0)

func _set_mask(id: int) -> void:
	actor.world_mask(Layout.mask(id))

func _walk(points: Array, mode: int, title: String) -> void:
	var cmd := Command.new()
	cmd.sprint = mode == 1
	cmd.crouch = mode == 2
	var jumped := false
	for p: Vector2 in points:
		var target := _at(p)
		var arrived := false
		for i in 1000:
			var delta := Vector2(target.x - actor.position.x, target.z - actor.position.z)
			if delta.length() < 0.16:
				arrived = true
				break
			actor.yaw = delta.angle()
			cmd.move.x = clampf(delta.length() * 1.2, 0.25, 1)
			cmd.jump = mode == 3 and not jumped and i == 8 and delta.length() > 3.8
			jumped = jumped or cmd.jump
			actor.run_tick(cmd, DT, sound)
			if not layout.contains(actor.position):
				_check(false, "%s escaped at %s" % [title, actor.position])
				return
		if not arrived:
			_check(false, "%s blocked at %s towards %s" % [title, actor.position, p])
			return
	_check(mode != 3 or jumped, "%s no jump" % title)
	routes += 1

func _routes(data: GDScript) -> void:
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = actor.collision_mask
	for i in data.SPAWNS.size():
		var start := layout.feet(i)
		actor.reset(start)
		actor.yaw = layout.yaw(i)
		query.shape = actor.collider.shape
		query.transform = actor.collider.global_transform
		_check(space.intersect_shape(query, 1).is_empty(), "spawn %d in wall" % i)
		var cmd := Command.new()
		cmd.move.x = 1
		for tick in 20:
			actor.run_tick(cmd, DT, sound)
		_check(actor.is_on_floor() and actor.position.distance_to(start) > 0.85, "blocked spawn %d" % i)
		for j in data.LANES.size():
			for mode in 4:
				actor.reset(start)
				_walk(layout.route(i, j), mode, "arena %d spawn %d lane %d move %d" % [layout.arena, i, j, mode])

func _respawns(data: GDScript) -> void:
	var half: int = data.SPAWNS.size() / 2
	var rng := RandomNumberGenerator.new()
	rng.seed = 246
	for i in half:
		for j in range(half, half * 2):
			_check(not layout.exposed(space, layout.feet(i) + Vector3.UP * Runner.EYE,
				layout.feet(j)), "bases can see each other %d/%d" % [i, j])
	for side in 2:
		var f := {"team": side, "body": actor, "last_spawn": -1, "life": 0}
		var rival := {"team": 1 - side, "body": enemy, "life": 1}
		var used := {}
		for death in 21:
			var spot := death % half + (1 - side) * half
			if death % 3 == 2:
				spot = death % half + side * half # an enemy camping the base
			enemy.reset(layout.feet(spot))
			var i := layout.pick(space, f, {1: f, 2: rival}, rng, 350 * (side * 21 + death))
			_check(i >= side * half and i < (side + 1) * half and i != spot, "wrong or occupied spawn %d" % i)
			actor.reset(layout.feet(i))
			for j in range(side * half, (side + 1) * half):
				if j != spot and not layout.exposed(space, enemy.eye(), layout.feet(j)):
					_check(not layout.exposed(space, enemy.eye(), actor.position), "ignored safe spawn %d" % j)
					break
			f.last_spawn = i
			f.life += 1
			used[i] = true
		_check(used.size() >= 3, "too few respawns %s" % used)

func _ffa(count: int) -> void:
	var fighters := {}
	for i in count:
		fighters[i] = {"team": -1, "body": _runner(), "last_spawn": -1, "life": 0}
	var rng := RandomNumberGenerator.new()
	rng.seed = 789
	for round_index in 8:
		for f in fighters.values():
			f.life = 0
			f.last_spawn = -1
		for n in count + 20:
			var f: Dictionary = fighters[n % count]
			var i := layout.pick(space, f, fighters, rng, 350 * (100 + 50 * round_index + n))
			_check(i >= 0, "could not spawn %d players" % count)
			if i < 0:
				break
			if not layout.last_fallback.is_empty():
				printerr("EXPOSED spawn ", i, " round ", round_index, " n ", n, " others ", fighters.values().map(func(p): return p.last_spawn))
			_check(layout.last_fallback.is_empty(), "exposed in free-for-all")
			for other in fighters.values():
				if other == f or other.life == 0:
					continue
				_check(other.body.position.distance_to(layout.feet(i)) > 1.5, "crowded in free-for-all")
			f.body.reset(layout.feet(i))
			f.life += 1
			f.last_spawn = i
	for f in fighters.values():
		f.body.queue_free()

func _blocked_respawn() -> void:
	var occupants := {}
	var rng := RandomNumberGenerator.new()
	var f := {"team": 0, "body": actor, "last_spawn": 1, "life": 9}
	var half: int = Layout.DATA[layout.arena].SPAWNS.size() / 2
	for i in half:
		var camper := _runner()
		camper.reset(layout.feet(i) + Vector3.UP)
		occupants[i] = {"body": camper, "team": 1, "life": 1}
	for retry in 2:
		_check(layout.pick(space, f, occupants, rng, 42000 + retry) == -1, "overlap under jumping enemy")
	occupants[0].body.hp = 0
	_check(layout.pick(space, f, occupants, rng, 42002) == 0, "retry after freed spawn")
	for other in occupants.values():
		other.body.queue_free()

func _isolation(start: Vector3, direction: Vector3) -> void:
	for id in [layout.arena, Layout.FULL, Layout.MID if layout.arena == Layout.LONG else Layout.LONG]:
		_set_mask(id)
		var ray := PhysicsRayQueryParameters3D.create(start + Vector3.UP, start + Vector3.UP + direction * 1.8, Layout.mask(id))
		_check(space.intersect_ray(ray).is_empty() == (id != layout.arena), "shot isolation %d" % id)
		for mode in 4:
			actor.reset(start)
			actor.yaw = Vector2(direction.x, direction.z).angle()
			var cmd := Command.new()
			cmd.move.x = 1
			cmd.sprint = mode == 1
			cmd.crouch = mode == 2
			for i in 64:
				cmd.jump = mode == 3 and i == 6
				actor.run_tick(cmd, DT, sound)
			_check(layout.contains(actor.position) == (id == layout.arena), "boundary %d mode %d at %s" % [id, mode, actor.position])
	_set_mask(layout.arena)

func _physics_process(_dt: float) -> bool:
	if layout.get_physics_process_delta_time() <= 0:
		return false
	if layout.arena == Layout.LONG:
		space = layout.get_world_3d().direct_space_state
		_set_mask(Layout.LONG)
		var data: GDScript = Layout.DATA[Layout.LONG]
		_routes(data)
		_respawns(data)
		for line: Array in data.LANES:
			var ray := PhysicsRayQueryParameters3D.create(_at(line[0], Runner.EYE), _at(line[1], Runner.EYE), actor.collision_mask)
			_check(space.intersect_ray(ray).is_empty(), "blocked firing lane %s" % [line])
		_isolation(_at(Vector2(356, 2130), -3.195), Vector3.LEFT)
		_isolation(_at(Vector2(1120, 856)), Vector3.BACK)
		_isolation(_at(Vector2(1090, 2232)), Vector3.FORWARD)
		_isolation(_at(Vector2(1480, 904)), Vector3.RIGHT)
		layout.configure(Layout.MID, true)
		return false
	if layout.arena == Layout.MID:
		_set_mask(Layout.MID)
		var data: GDScript = Layout.DATA[Layout.MID]
		_routes(data)
		_respawns(data)
		_ffa(6)
		_blocked_respawn()
		_isolation(_at(Vector2(-792, 1420), -2.795), Vector3.LEFT)
		_isolation(_at(Vector2(-486, 312)), Vector3.BACK)
		_isolation(_at(Vector2(232, 1444)), Vector3.RIGHT)
		_isolation(_at(Vector2(-162, 1520)), Vector3.FORWARD)
		_isolation(_at(Vector2(-498, 1520), -3.195), Vector3.FORWARD)
		layout.configure(Layout.TUNNELS, true)
		return false
	if layout.arena == Layout.TUNNELS:
		_set_mask(Layout.TUNNELS)
		var data: GDScript = Layout.DATA[Layout.TUNNELS]
		_routes(data)
		_respawns(data)
		_ffa(4)
		var shooter := _at(Vector2(-1860, 1236), 0.805 + Runner.EYE)
		_check(layout.exposed(space, shooter, _at(Vector2(-1550, 1236), 0.805)), "main corridor obscured")
		_check(not layout.exposed(space, shooter, _at(Vector2(-1600, 1072), 0.805)), "no cover on back route")
		_isolation(_at(Vector2(-1680, 812), 0.805), Vector3.BACK)
		_isolation(_at(Vector2(-1980, 1624), 0.805), Vector3.FORWARD)
		_isolation(_at(Vector2(-1304, 1100), 0.805), Vector3.RIGHT)
		_isolation(_at(Vector2(-2084, 1216), 0.805), Vector3.LEFT)
		layout.configure(Layout.FULL, false)
		return false
	_check(layout.get_child_count() == 0, "barriers still present")
	_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(9, -2, -53), Vector3(6, -2, -53), Layout.BARRIER)).is_empty(), "ghost collision")
	print("FAIL " if failures else "PASS ", "arena_layout routes=", routes, " failures=", failures)
	quit(1 if failures else 0)
	return true
