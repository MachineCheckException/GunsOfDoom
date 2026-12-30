extends "res://tests/team_objectives.gd"
## Walk the pickup, then direct an ordinary bot through every possible
## transition. The movement test uses the same full map hull as the server.
const Zone = preload("res://logic/royale_zone.gd")
const Gear = Match.FloorGear
var samples := 0

func _timeline() -> void:
	var start := 810043
	for route in Zone.ROUTES.size():
		var ring := Zone.new()
		_check(not ring.sample({}, start), "missing state")
		var cursor := start
		for i in Zone.ROUNDS:
			var view := Zone.plan(route, i, start)
			var at := ring.center
			_check(view.marks[0] == at, "transition skips a centre")
			_check(Zone.flat(at).distance_to(Zone.flat(view.marks[1])) + Zone.RADIUS[i + 1] <= Zone.RADIUS[i],
					"next circle exceeds original")
			var closing: int = cursor + Zone.PAUSE[i] * Zone.HZ
			_check(closing + Zone.MOVE[i] * Zone.HZ == view.until, "timing")
			while cursor <= view.until:
				var previous := ring.radius
				_check(ring.sample(view, cursor), "empty sample")
				_check(ring.stage == i + 1 and ring.closing == (cursor >= closing), "wrong phase")
				_check(ring.radius <= previous and ring.radius >= Zone.RADIUS[i + 1], "growing circle")
				_check(not ring.outside(ring.target + Vector3.UP * 8) or ring.finished, "unsafe target")
				_check(ring.outside(Vector3(200, 0, 0)), "distant point")
				if not ring.closing:
					_check(ring.center == at, "moving too soon")
				samples += 1
				cursor += 1
			_check(ring.center.is_equal_approx(ring.target), "off course")
			cursor -= 1
		_check(ring.finished and ring.outside(ring.center), "cannot wait forever")
		_check(cursor - start + Zone.HZ * 5 == Zone.DURATION, "time limit")

func _ground() -> void:
	var gear := Gear.new()
	gear.enabled = true
	var shape := PhysicsShapeQueryParameters3D.new()
	shape.collision_mask = 1
	var ring := Zone.new()
	for i in Zone.LANDINGS.size():
		var start: Vector3 = Zone.LANDINGS[i][0]
		var cache: Vector3 = Zone.LANDINGS[i][1]
		_check(not ring.outside(start) and not ring.outside(cache), "outside start")
		for j in Zone.LANDINGS.size():
			if i == j:
				continue
			var other: Vector3 = Zone.LANDINGS[j][0]
			_check(Zone.flat(start).distance_to(Zone.flat(other)) >= 22, "close starts")
			_check(not Match.Spawns.exposed(room._space, start + Vector3.UP * 1.62, other), "exposed start")
			_check(not Match.Spawns.exposed(room._space, cache + Vector3.UP * 1.62, Zone.LANDINGS[j][1]),
					"exposed supply")
		for pos: Vector3 in [start, cache]:
			actor.body.reset(pos)
			shape.shape = actor.body.collider.shape
			shape.transform = actor.body.collider.global_transform
			_check(room._space.intersect_shape(shape, 1).is_empty(), "in wall %d" % i)
			var foot := room._space.intersect_ray(PhysicsRayQueryParameters3D.create(
					pos + Vector3.UP * .1, pos + Vector3.DOWN * .02, 1))
			_check(not foot.is_empty(), "no floor %d" % i)
		actor.body.reset(start)
		actor.body.equip_fixed(5)
		var serial := gear.place(1, 25, cache + Vector3.UP * .13, room.tick)
		_check(not Gear.can_reach(actor.body, gear.items[serial], room._space), "free pickup")
		_walk(start, cache, &"use")
		_check(Gear.can_reach(actor.body, gear.items[serial], room._space), "blocked supply %d" % i)
		for route: Array in Zone.ROUTES:
			_walk(cache, route[0], &"move")
			if all:
				for destination: Vector3 in route.slice(1):
					_walk(cache, destination, &"move")
	for route: Array in Zone.ROUTES:
		for i in range(1, route.size()):
			_walk(route[i - 1], route[i], &"move")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	if arena == -1:
		arena = Board.FULL
		room.load_map(arena)
		return false
	if arena > 0:
		quit(1)
		return false
	arena += 1
	actor = room._create_fighter(-1, 0)
	_timeline()
	_ground()
	if not failures:
		print("PASS ROYALE ZONE landings=", Zone.LANDINGS.size(), " paths=", checks,
				" samples=", samples, " longest=", slowest)
	quit(1 if failures else 0)
	return false
