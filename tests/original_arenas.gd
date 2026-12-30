extends "res://tests/arena_layout.gd"
## Keep a genuine Dust body in the shared world during all checks.
const Frame = preload("res://logic/net_frame.gd")
var desert := Environment.new()
var ids := [Layout.TERMINAL, Layout.FACTORY, Layout.ROOFS, Layout.MALL, Layout.LAB]
var stage := 0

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
	var env := WorldEnvironment.new()
	env.environment = desert
	root.add_child(env)

func _cached(id: int, expected: bool) -> void:
	var folder: String = Layout.DATA[id].FOLDER
	for asset in ["geometry.res", "overview.res", "deck.res", "wear.res", "sky.tres"]:
		var path := "res://art/%s/%s" % [folder, asset]
		_check(ResourceLoader.has_cached(path) == expected, "render asset in wrong phase " + path)

func _edges(data: GDScript) -> void:
	var b: Rect2 = data.BOUNDS
	for i in 41:
		var ratio := (i + 0.5) / 41.0
		for edge in [Vector2(b.position.x, lerpf(b.position.y, b.end.y, ratio)),
				Vector2(b.end.x, lerpf(b.position.y, b.end.y, ratio)),
				Vector2(lerpf(b.position.x, b.end.x, ratio), b.position.y),
				Vector2(lerpf(b.position.x, b.end.x, ratio), b.end.y)]:
			var p := _at(edge)
			var normal := Vector3.RIGHT if edge.x == b.position.x or edge.x == b.end.x else Vector3.FORWARD
			for height in [0.2, 1.6, 2.85]:
				var c: Vector3 = p + Vector3.UP * height
				var ray := PhysicsRayQueryParameters3D.create(c - normal * .8, c + normal * .8, actor.collision_mask)
				_check(not space.intersect_ray(ray).is_empty(), "boundary hole %s" % c)

func _physics_process(_dt: float) -> bool:
	if layout.get_physics_process_delta_time() <= 0:
		return false
	space = layout.get_world_3d().direct_space_state
	var id: int = ids.front()
	var data: GDScript = Layout.DATA[id]
	match stage:
		0:
			_cached(id, false)
			_check(layout.get_world_3d().environment == desert, "initial Full")
			layout.configure(id, false)
			_set_mask(id)
		1:
			_cached(id, false)
			_check(layout.overview == null and layout.get_world_3d().environment == desert, "visual server dependency")
			_check(Layout.mask(id) & 1 == 0, "Dust in original map mask")
			_check(layout.get_child(0).collision_layer == Layout.mask(id), "physical layer")
			for i in data.SPAWNS.size():
				var p := layout.feet(i)
				_check(p.abs()[p.abs().max_axis_index()] * Frame.SCALE < 32767, "packed spawn")
			layout.configure(id, true)
		2:
			_cached(id, true)
			_check(layout.get_world_3d().environment != desert, "missing original environment")
			_check(layout.overview.get_size() == Vector2(672, 660), "map size")
			_check(layout.map_uv(Vector3.ZERO) == Vector2(0.5, 0.5), "map origin")
			_check(not layout.title().is_empty() and not layout.zone(Vector3.ZERO).is_empty(), "no location")
			for p in layout.sites().values():
				_check(layout.contains(p) and Rect2(0, 0, 1, 1).has_point(layout.map_uv(p)), "invalid site")
			layout.configure(Layout.FULL, false)
			_check(layout.get_world_3d().environment == desert and not layout.overview, "lost Full environment")
		3:
			_cached(id, false)
			layout.configure(id, false)
		4:
			_edges(data)
			_routes(data)
			_respawns()
			_ffa(10 if id in [Layout.FACTORY, Layout.MALL] else 6)
			if id == Layout.MALL:
				_asymmetric()
			if id == Layout.ROOFS:
				_check(layout.fell(Vector3(0, -8.1, 5)), "lower fall limit")
				_check(not layout.fell(Vector3(0, 0, 5)), "jump should not count as a fall")
			_blocked_respawn()
			layout.configure(Layout.FULL, false)
		5:
			_check(layout.get_child_count() == 0, "unloaded structure")
			_check(layout.get_world_3d().environment == desert, "wrong final environment")
			ids.pop_front()
			if ids.is_empty():
				print("FAIL " if failures else "PASS ", "original arena paths=", routes, " failures=", failures)
				quit(1 if failures else 0)
				return true
			stage = -1
	stage += 1
	return false
