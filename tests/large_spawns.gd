extends SceneTree
## Check the actual collision, simultaneous joins and the worst case when
## every living fighter is camping one base or jumping over its spawn points.
const Match = preload("res://logic/team_match.gd")
const Runner = preload("res://logic/runner.gd")
const Wire = preload("res://logic/net_wire.gd")
const Bases = preload("res://logic/team_spawns.gd")
var arena := Match.new()
var failures := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(arena)

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", why)

func _geometry(actor: Runner, team: int, delta: float) -> void:
	var pilot := arena._brains[0]._pilot
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = 1
	var spacing := INF
	for index in Bases.POINTS[team].size():
		var feet := Bases.feet(team, index)
		for earlier in index:
			spacing = minf(spacing, feet.distance_to(Bases.feet(team, earlier)))
		for offset: Vector3 in [Vector3.ZERO, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			ray.from = feet + offset * Runner.RADIUS + Vector3.UP * 0.1
			ray.to = ray.from - Vector3.UP * 0.2
			var floor_hit := arena._space.intersect_ray(ray)
			_check(not floor_hit.is_empty() and floor_hit.normal.y > 0.99,
				"missing floor under %d/%d" % [team, index])
		# The nearest route may appear clear at eye level yet be blocked by a crate.
		actor.reset(feet)
		actor.yaw = Bases.yaw(team, index)
		pilot.reset()
		var anchor := pilot._lanes.get_point_position(pilot._anchor(arena._space, feet))
		for tick in Wire.HZ * 3:
			if actor.position.distance_to(anchor) < 0.30:
				break
			actor.run_tick(pilot.pursue(actor, null, anchor, delta), delta, arena._sound)
		_check(actor.position.distance_to(anchor) < 0.30, "bot trapped %d/%d" % [team, index])
		for j in Bases.POINTS[1 - team].size():
			var other := Bases.feet(1 - team, j)
			_check(not Match.Spawns.exposed(arena._space, feet + Vector3.UP * Runner.EYE, other),
				"visible %d/%d to %d" % [team, index, j])
	_check(spacing > 2.0 * Bases.CLEARANCE, "one runner could block two spawns")
	print("base ", team, " points=", Bases.POINTS[team].size(), " min separation=", spacing)

func _crowd(team: int) -> void:
	var count: int = Bases.POINTS[team].size()
	_check(count > Wire.TEAM_SLOTS, "not enough spare spawn positions")
	for previous in count:
		var occupied: Array[Vector3] = []
		for i in range(1, Wire.TEAM_SLOTS):
			var point := Bases.feet(team, (previous + i) % count)
			occupied.append(point + Vector3.UP * (1.15 if i % 2 else 0.0))
		var choice := Bases.pick(team, occupied, arena._rng, previous)
		_check(choice >= 0 and choice != previous, "no fresh spawn")
		var chosen := Bases.feet(team, choice)
		for other in occupied:
			var diff := other - chosen
			_check(Vector2(diff.x, diff.z).length() >= Bases.CLEARANCE, "overlap under a jumper")

func _roster() -> void:
	_check(arena.fighters.size() == Wire.TEAM_SLOTS, "missing fighter")
	var occupied: Array[Vector3] = []
	for fighter in arena.fighters.values():
		var pos: Vector3 = fighter.body.position
		_check(pos == Bases.feet(fighter.team, fighter.last_spawn), "spawned off base")
		for other in occupied:
			_check(pos.distance_to(other) >= 2 * Bases.CLEARANCE, "crowded starting line")
		occupied.append(pos)

func _physics_process(delta: float) -> bool:
	if arena.get_physics_process_delta_time() <= 0:
		return false
	arena._rng.seed = 1924
	var player := arena.claim(1, 0)
	_roster()
	for id in range(2, Wire.TEAM_SLOTS + 1):
		_check(arena.claim(id, (id - 1) % 2) != null, "failed to replace bot")
	_roster()
	for id in range(2, Wire.TEAM_SLOTS + 1):
		arena.release(id)
	_roster()
	for team in 2:
		_geometry(player.body, team, delta)
		_crowd(team)
	print("PASS" if failures == 0 else "FAIL", " large spawns, replacements, protected starts and accessible routes")
	quit(1 if failures else 0)
	return false
