extends RefCounted
## A room shares one read-only walking graph. Spawn exits and centre lanes
## come from the same route tables the arena traversal tests exercise.
const Board = preload("res://logic/arena_layout.gd")
const Lab = preload("res://logic/arena_lab.gd")
var graph := AStar3D.new()
var approaches: Array[Array] = []
var goals := {}
var arena := Board.FULL
var _nodes: Dictionary[Vector3, int] = {}
var _edges: Dictionary[Vector3, int] = {}
var _ray := PhysicsRayQueryParameters3D.new()

func _node(position: Vector3) -> int:
	# Round only the lookup key. Store the original surveyed coordinates.
	var key := position.snapped(Vector3(0.01, 0.05, 0.01))
	if not _nodes.has(key):
		_nodes[key] = graph.get_point_count()
		graph.add_point(_nodes[key], position)
	return _nodes[key]

func _link(a: int, b: int) -> void:
	if a != b and not graph.are_points_connected(a, b):
		graph.connect_points(a, b)

func _world_path(path: Array) -> void:
	var previous := -1
	for point: Vector3 in path:
		var id := _node(point)
		if previous >= 0:
			_link(previous, id)
		previous = id

func _walk(space: PhysicsDirectSpaceState3D, anchor: int, xy: Vector2) -> int:
	var key := Vector3(anchor, xy.x, xy.y)
	if _edges.has(key):
		return _edges[key]
	var origin := graph.get_point_position(anchor)
	var target := Vector3(xy.x / Board.UNITS, origin.y, -xy.y / Board.UNITS)
	# Follow the surface from the previous point, instead of projecting from
	# the ceiling. At the mall the same XZ can belong to two different floors.
	var length := origin.distance_to(target)
	if length < 0.001:
		return anchor
	var slices := maxi(1, ceili(length / 4.0))
	var samples := ceili(length / 0.45 / slices)
	var position := origin
	var previous := anchor
	for i in range(1, slices * samples + 1):
		var spot := origin.lerp(target, float(i) / (slices * samples))
		spot.y = position.y
		_ray.from = spot + Vector3.UP * 0.64
		_ray.to = spot - Vector3.UP * 1.25
		var floor_hit := space.intersect_ray(_ray)
		if not floor_hit.is_empty():
			spot.y = floor_hit.position.y
		position = spot
		if i % samples == 0:
			var id := _node(spot)
			_link(previous, id)
			previous = id
	_edges[key] = previous
	return previous

func build(board: Board, space: PhysicsDirectSpaceState3D) -> void:
	arena = board.arena
	_ray.collision_mask = Board.mask(arena)
	goals = Board.objectives(arena)
	for branch in ["route", "to_a", "to_b"]:
		_world_path(goals[branch])
	if arena == Board.LAB:
		for i in Lab.WAVES.size():
			_world_path([Lab.WAVES[i][1], Lab.WAVES[i][0], Lab.WAVES[i][2]])
			_world_path([Lab.WAVES[i][0]] + Lab.APPROACHES[i])
		_world_path(Lab.EVACUATION)
	var data: GDScript = Board.DATA[arena]
	for start in data.SPAWNS.size():
		var lanes := []
		for role in data.LANES.size():
			var cursor := _node(board.feet(start))
			var path := PackedVector3Array()
			for point: Vector2 in board.route(start, role):
				var next := _walk(space, cursor, point)
				if next != cursor:
					path.append(graph.get_point_position(next))
				cursor = next
			lanes.append(path)
		approaches.append(lanes)
	_nodes.clear()
	_edges.clear()

func patrol(path: PackedVector3Array, role: int) -> PackedVector3Array:
	# Loop across a lane, stopping short of the other side's protected exits.
	var result := PackedVector3Array()
	var first := maxi(0, path.size() - Board.DATA[arena].LANES[role].size())
	for i in range(path.size() - 2, first - 1, -1):
		result.append(path[i])
	for i in range(first + 1, path.size()):
		result.append(path[i])
	return result
