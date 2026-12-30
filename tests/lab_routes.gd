extends SceneTree
## Exercise the same physical runners the server will move during a wave.
const Geometry = preload("res://models/arenas/geometry.gd")
const Plan = preload("res://models/arenas/lab.gd")
const Data = preload("res://logic/arena_lab.gd")
const Probe = preload("res://tests/arena_traversal.gd")
const Command = preload("res://logic/controls.gd")
const Runner = preload("res://logic/runner.gd")
const MASK := 2048
var probe := Probe.new()
var space: PhysicsDirectSpaceState3D
var dodge_ticks := 0

func _initialize() -> void:
	root.add_child(Geometry.build(Plan.blocks(), MASK))
	probe.setup(root, Data, MASK)

func _clear(site: Vector3) -> void:
	var shape := PhysicsShapeQueryParameters3D.new()
	shape.shape = probe.actor.collider.shape
	shape.collision_mask = MASK
	shape.transform.origin = site + Vector3.UP * (Runner.STANDING * .5 + .005)
	probe.check(space.intersect_shape(shape, 1).is_empty(), "occupied entry %s" % site)
	var ray := PhysicsRayQueryParameters3D.create(site + Vector3.UP * .1, site - Vector3.UP * .1, MASK)
	probe.check(not space.intersect_ray(ray).is_empty(), "entry without ground %s" % site)

func _waves() -> void:
	for team in Data.DEFENDERS:
		_clear(team)
	var candidates := []
	for i in 3:
		for gate: Array in Data.WAVES:
			var p: Vector3 = gate[i]
			_clear(p)
			for other: Vector3 in candidates:
				probe.check(p.distance_to(other) >= 2.0, "crowded wave at %s" % p)
			candidates.append(p)
			for ally: Vector3 in Data.DEFENDERS:
				var ray := PhysicsRayQueryParameters3D.create(ally + Vector3.UP * Runner.EYE,
					p + Vector3.UP * Runner.EYE, MASK)
				probe.check(not space.intersect_ray(ray).is_empty(), "entry visible %s/%s" % [ally, p])
	for n in range(4, 13):
		var occupied := 0
		for gate in Data.WAVES.size():
			var slots := 0
			for i in n:
				if candidates[i] in Data.WAVES[gate]:
					slots += 1
			probe.check(slots > 0 and slots <= 3, "unbalanced pack of %d at gate %d" % [n, gate])
			occupied += slots
		probe.check(occupied == n, "missing wave member")

func _move(start: Vector3, targets: Array, sprint: bool) -> float:
	var actor := probe.actor
	actor.reset(start + Vector3.UP * .005)
	var cmd := Command.new()
	cmd.sprint = sprint
	var ticks := 0
	for target: Vector3 in targets:
		var reached := false
		for j in 540:
			var delta := Vector2(target.x - actor.position.x, target.z - actor.position.z)
			if delta.length() < .16:
				reached = true
				break
			actor.yaw = delta.angle()
			cmd.move.x = clampf(delta.length() * 1.2, .25, 1)
			actor.run_tick(cmd, Probe.DT, probe.sound)
			ticks += 1
		probe.check(reached, "cannot travel from %s to %s at %s" % [start, target, actor.position])
	return ticks * Probe.DT

func _dodge(start: Vector3) -> void:
	# Leave a 4 m frag radius by at least the runner's radius with at least
	# half a second remaining. Avoid accepting an exit that requires jumping.
	var actor := probe.actor
	var escapes := 0
	var cmd := Command.new()
	cmd.sprint = true
	cmd.move.x = 1
	for dir: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		actor.reset(start + Vector3.UP * .005)
		actor.yaw = dir.angle()
		for tick in 140:
			actor.run_tick(cmd, Probe.DT, probe.sound)
			var moved := Vector2(actor.position.x - start.x, actor.position.z - start.z)
			if moved.length() >= 4.0 + Runner.RADIUS:
				escapes += 1
				dodge_ticks = maxi(dodge_ticks, tick + 1)
				break
	probe.check(escapes >= 2, "fewer than two routes away from a frag at %s" % start)

func _physics_process(_dt: float) -> bool:
	if probe.actor.get_physics_process_delta_time() <= 0:
		return false
	space = probe.actor.get_world_3d().direct_space_state
	probe.measure()
	_waves()
	var inspected := []
	var approach := PackedFloat32Array()
	for gate in Data.WAVES.size():
		var route: Array = Data.APPROACHES[gate]
		for start: Vector3 in Data.WAVES[gate]:
			inspected.append(start)
			approach.append(_move(start, route, false))
		for p: Vector3 in route:
			if p not in inspected:
				inspected.append(p)
	for i in 2:
		var site: Vector3 = Data.SUPPLIES[i]
		var side := signf(site.x)
		_clear(site)
		_move(Vector3.ZERO, [Vector3(6.35 * side, 0, 0), Vector3(6.35 * side, 0, -12.1), site], false)
		_move(site, [Vector3(site.x, 0, -6.35), Vector3(6.35 * side, 0, -6.35),
			Vector3(6.35 * side, 0, 0), Vector3.ZERO], false)
		inspected.append(site)
	for p: Vector3 in Data.EVACUATION:
		_clear(p)
		if p not in inspected:
			inspected.append(p)
	for p: Vector3 in inspected:
		_dodge(p)
	approach.sort()
	var evac := _move(Vector3.ZERO, Data.EVACUATION, true)
	print("Wave approach %.3f-%.3f s, extraction %.3f s, %d dodge probes up to %.3f s" %
		[approach[0], approach[-1], evac, inspected.size(), dodge_ticks * Probe.DT])
	print("FAIL " if probe.errors else "PASS ", "lab routes=", probe.paths, " failures=", probe.errors)
	quit(1 if probe.errors else 0)
	return true
