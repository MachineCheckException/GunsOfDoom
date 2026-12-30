extends RefCounted
## A small graph built only from the surveyed objective walks. No AI state
## or actor positions are involved. Floor checks apply to both connectors.
const Layout = preload("res://logic/arena_layout.gd")
const GAP := 2.0
const JOIN := 14.0
var _arena := -1
var _graph := AStar3D.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _begin := Vector3.INF
var _end := Vector3.INF
var _last := PackedVector3Array()

func _build(arena: int) -> void:
	_arena = arena
	_graph.clear()
	_ray.collision_mask = Layout.mask(arena)
	var plan := Layout.objectives(arena)
	var ids := {}
	for name in ["route", "to_a", "to_b"]:
		var branch: Array = plan[name]
		var previous := -1
		var point: Vector3 = branch[0]
		for tail: Vector3 in branch:
			var steps := maxi(1, ceili(point.distance_to(tail) / GAP))
			for j in range(1, steps + 1):
				var at := point.lerp(tail, float(j) / steps)
				var key := at.snapped(Vector3.ONE * 0.01)
				if not ids.has(key):
					ids[key] = ids.size()
					_graph.add_point(ids[key], at)
				var id: int = ids[key]
				if previous >= 0 and previous != id and not _graph.are_points_connected(previous, id):
					_graph.connect_points(previous, id)
				previous = id
			point = tail

func _walk(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	var edge := b - a
	var length := edge.length()
	if length < 0.04:
		return true
	if length > JOIN or absf(edge.y) > 2.0:
		return false
	var side := Vector3(edge.z, 0, -edge.x).normalized() * Layout.Runner.RADIUS
	for offset: Vector3 in [Vector3.ZERO, side, -side]:
		_ray.from = a + Vector3.UP * 0.58 + offset
		_ray.to = b + Vector3.UP * 0.58 + offset
		if not space.intersect_ray(_ray).is_empty():
			return false
	var count := ceili(length / 0.45)
	for i in range(count + 1):
		var spot := a.lerp(b, float(i) / count)
		_ray.from = spot + Vector3.UP * 0.48
		_ray.to = spot - Vector3.UP * 0.48
		if space.intersect_ray(_ray).is_empty():
			return false
	return true

func _anchor(space: PhysicsDirectSpaceState3D, point: Vector3) -> int:
	# Bounded retries let a wall separate the nearest sample from the
	# nearest reachable one, without scanning every hallway with rays.
	var candidates: Array[Vector2] = []
	for id in _graph.get_point_count():
		var d := point.distance_squared_to(_graph.get_point_position(id))
		if d <= JOIN * JOIN:
			candidates.append(Vector2(d, id))
	candidates.sort()
	for i in mini(9, candidates.size()):
		var id := int(candidates[i].y)
		if _walk(space, point, _graph.get_point_position(id)):
			return id
	return -1

func find(space: PhysicsDirectSpaceState3D, arena: int, from: Vector3, to: Vector3) -> PackedVector3Array:
	if not from.is_finite() or not to.is_finite() or from.distance_squared_to(to) < 0.25:
		return PackedVector3Array()
	if arena != _arena:
		_build(arena)
	elif _begin.distance_squared_to(from) < 0.36 and _end.distance_squared_to(to) < 0.16:
		return _last
	_begin = from
	_end = to
	_last = PackedVector3Array()
	if _walk(space, from, to):
		_last = PackedVector3Array([from, to])
		return _last
	var a := _anchor(space, from)
	var b := _anchor(space, to)
	if a < 0 or b < 0:
		return _last
	var via := _graph.get_point_path(a, b)
	if via.is_empty():
		return _last
	_last.append(from)
	for point in via:
		if _last[-1].distance_squared_to(point) > 0.0025:
			_last.append(point)
	if _last[-1].distance_squared_to(to) > 0.0025:
		_last.append(to)
	return _last
