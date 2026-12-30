extends "res://tests/arena_layout.gd"
## Walk the relay branches as well as both through routes in each direction.
const Deck = Layout.Intake
const RangeData = preload("res://logic/arena_range.gd")
var layer := Layout.mask(Layout.SPILLWAY)
var pictures := ""
var collision := PackedVector3Array()
var camera: Camera3D

func _initialize() -> void:
	super()
	var options := OS.get_cmdline_user_args()
	var photos := options.find("--photos")
	if photos >= 0 and photos + 1 < options.size():
		pictures = options[photos + 1]
		DirAccess.make_dir_recursive_absolute(pictures)
		camera = Camera3D.new()
		root.add_child(camera)
		camera.current = true
		camera.fov = 69
		root.content_scale_size = Vector2i.ZERO
		for node in root.get_children():
			if node is StaticBody3D:
				node.hide()
	actor.hide()
	enemy.hide()
	_run.call_deferred()

func _physics_process(_dt: float) -> bool:
	return false

func _photo(label: String, at: Vector3, focus: Vector3) -> void:
	if pictures.is_empty():
		return
	camera.position = at
	camera.look_at(focus)
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var picture := root.get_texture().get_image()
	var colors := {}
	for y in range(0, picture.get_height(), 7):
		for x in range(0, picture.get_width(), 7):
			colors[picture.get_pixel(x, y).to_rgba32()] = true
	_check(colors.size() > 25, "missing geometry " + label)
	_check(picture.save_png(pictures.path_join(label + ".png")) == OK, label)

func _pass(path: Array, label: String) -> void:
	for direction in 2:
		var targets: Array = []
		for p: Vector3 in path.slice(1):
			targets.append(Vector2(p.x, -p.z) * Layout.UNITS)
		for mode in 3:
			actor.reset(path.front() + Vector3.UP * .005)
			_walk(targets, mode, label)
		path.reverse()

func _check_routes() -> void:
	_routes(Deck)
	var goals := Layout.objectives(layout.arena)
	for lane in ["route", "to_a", "to_b"]:
		_pass(goals[lane], lane)
	_pass([Deck.START[1], Vector3(-16, 0, 0), Vector3(-12, 0, 0), Vector3(-12, 0, -4.5),
			Vector3(-9.5, 0, -4.5), Deck.FUSE], "fuse")
	_pass([Deck.FUSE, Vector3(-8.5, 0, -6.5), Vector3(-8.5, 0, 3), Vector3(1.4, 0, 3),
			Deck.SWITCHES[1]], "south")
	for i in 2:
		_pass([Deck.SWITCHES[i], Deck.CHECKPOINT[i], Vector3(6.6, 0, Deck.CHECKPOINT[i].z),
				Vector3(6.6, 0, -2.25), Vector3(11.2, 0, -2.25), Vector3(11.2, 0, 2),
				Vector3(16.5, 0, 2), Deck.PAD], "extract")
	var hull := PhysicsShapeQueryParameters3D.new()
	hull.collision_mask = layer
	for p: Vector3 in Deck.START + Deck.CHECKPOINT + Deck.SWITCHES + Deck.POSTS + [Deck.FUSE, Deck.PAD]:
		actor.reset(p + Vector3.UP * .005)
		hull.shape = actor.collider.shape
		hull.transform = actor.collider.global_transform
		_check(space.intersect_shape(hull, 1).is_empty(), "wall at %s" % p)
		_check(layout.contains(p) and not layout.zone(p).is_empty(), "area %s" % p)
		var floor_ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN, layer)
		_check(not space.intersect_ray(floor_ray).is_empty(), "no floor %s" % p)
	var wall := PhysicsRayQueryParameters3D.create(Vector3(1, 1, 0), Vector3(7, 1, 0), layer)
	_check(not space.intersect_ray(wall).is_empty(), "relay cabinet")
	for mask in [Layout.mask(Layout.LAB), RangeData.MASK, 1 << 16]:
		wall.collision_mask = mask
		_check(space.intersect_ray(wall).is_empty(), "leaked into %d" % mask)

func _run() -> void:
	await physics_frame
	space = layout.get_world_3d().direct_space_state
	var desert := layout.get_world_3d().environment
	_set_mask(Layout.SPILLWAY)
	_check(layer & RangeData.MASK == 0, "shooting range mask")
	for id in range(Layout.SPILLWAY):
		_check(not layer & Layout.mask(id), "aliasing layer %d" % id)
	for draw in [false, true]:
		layout.configure(Layout.SPILLWAY, draw)
		await physics_frame
		var stage := layout.spillway
		var bodies := stage._body.find_children("*", "CollisionShape3D", false, false)
		_check(bodies.size() == 1 and stage._body.collision_layer == layer, "collision")
		var shape := bodies[0].shape as ConcavePolygonShape3D
		if not draw:
			collision = shape.get_faces()
			_check(not collision.is_empty() and stage.paints.is_empty(), "server geometry")
		else:
			_check(collision == shape.get_faces(), "different geometry")
			_check(layout.overview.get_size() == Vector2(672, 660), "map size")
			_check(layout.get_world_3d().environment != desert and stage._cell.visible, "client scene")
			_check(layout.overview.get_image().get_pixelv(Vector2i(layout.map_uv(Deck.FUSE) * Vector2(672, 660)))
					!= Color("132027"), "fuse not on map")
		_check_routes()
		if draw:
			await _photo("intake", Vector3(-19, 1.65, 1.5), Vector3(-9, 1.4, 0))
			await _photo("fuse", Vector3(-11.4, 1.65, -4.4), Vector3(-9.5, 1, -9.5))
			stage.present(1)
			_check(not stage._cell.visible, "cell still present")
			await _photo("relay", Vector3(.3, 1.65, -1.7), Vector3(3, 1.35, -7.9))
			stage.present(2)
			_check(stage.paints["core"].get_shader_parameter("online"), "relay offline")
			await _photo("power", Vector3(3.2, 1.65, 4), Vector3(3, 1, 8))
			await _photo("exit", Vector3(14, 1.65, 2.4), Deck.PAD + Vector3.UP)
		layout.configure(Layout.FULL, false)
		await physics_frame
		_check(layout.get_world_3d().environment == desert and not layout.spillway and not layout.overview,
				"level leaked on return")
	print("FAIL " if failures else "PASS ", "SPILLWAY world routes=", routes, " triangles=", collision.size() / 3,
			" failures=", failures)
	quit(1 if failures else 0)
