extends SceneTree
const Yard = preload("res://tools/forge/yard.gd")
const Doc = Yard.Doc
var doc := Doc.new()
var layout := Yard.new()
var route := Yard.Routes.new()
var failed := 0
var photos := ""

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		if failed < 8:
			printerr("FAIL forge yard ", label)

func _initialize() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var args := OS.get_cmdline_user_args()
	var i := args.find("--photos")
	if i >= 0 and i + 1 < args.size():
		photos = args[i + 1]
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _run() -> void:
	root.add_child(layout)
	var initial := get_node_count()
	var total := 0
	for name in Doc.SAMPLES:
		doc.example(name)
		route.assess(doc)
		layout.build(doc)
		layout.route(route.path())
		await physics_frame
		_check(layout.guide.multimesh.instance_count * 2 == route.meters(), "guide")
		_check(layout.blocks.multimesh.instance_count > 500, "empty field")
		_check(layout.horizon.multimesh.instance_count > 30, "empty docks")
		var n := get_node_count()
		for turn in 4:
			layout.overview(float(root.size.x) / root.size.y, turn)
			for x in [-1, 1]:
				for z in [-1, 1]:
					_check(layout.view.is_position_in_frustum(Vector3(x * 25, 4.8, z * 17)), "crop")
		layout.overview(float(root.size.x) / root.size.y)
		if not photos.is_empty():
			await process_frame
			RenderingServer.force_draw(false)
			var filename := photos.path_join("yard-%d.png" % total)
			_check(root.get_texture().get_image().save_png(filename) == OK, "photo")
		layout.build(doc)
		await physics_frame
		_check(get_node_count() == n and n > initial, "stale geometry")
		print("FORGE yard=", name, " pieces=", layout.blocks.multimesh.instance_count, " nodes=", n)
		total += 1
	layout.route([])
	_check(total == 2 and layout.guide.multimesh.instance_count == 0, "empty guide")
	print("FAIL " if failed else "PASS ", "forge yard plans=", total, " errors=", failed)
	quit(1 if failed else 0)
