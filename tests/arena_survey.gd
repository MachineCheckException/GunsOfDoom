extends SceneTree
## Every runtime plan must agree with the walkable points and elevations
## advertised to the room. No spawn or scripted route may be cropped out.
const Layout = preload("res://logic/arena_layout.gd")
const Plan = preload("res://logic/arena_plan.gd")
var layout := Layout.new()
var checks := 0
var errors := 0
var samples := 0

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(label)

func _pixel(plan: Image, bounds: Rect2, point: Vector3, label: String) -> void:
	var pixel := Vector2i(Plan.project(bounds,point))
	_check(plan.get_used_rect().has_point(pixel), "outside plan "+label)
	var color := plan.get_pixelv(pixel)
	_check(color.a > .99 and color.to_html(false) != "202e38", "blocked or missing %s %s" % [label,point])
	samples += 1

func _initialize() -> void:
	root.add_child(layout)
	for id in range(Layout.LONG,Layout.SITE_B+1):
		layout.configure(id,false)
		var data: GDScript = Layout.DATA[id]
		var bounds: Rect2 = data.BOUNDS
		var file := Plan.COMPACT % Plan.TAGS[id]
		_check(not ResourceLoader.has_cached(file), "physics loaded plan")
		var image := (load(file) as Texture2D).get_image()
		_check(image.get_size() == Vector2i(Plan.SIZE), "dimensions")
		var inside := Plan.rect(bounds,bounds)
		_check(inside.grow(2).encloses(image.get_used_rect()), "leak past perimeter")
		for index in data.SPAWNS.size():
			_pixel(image,bounds,layout.feet(index),"spawn %d/%d" % [id,index])
			for lane in data.LANES.size():
				for p: Vector2 in layout.route(index,lane):
					_pixel(image,bounds,Vector3(p.x,0,-p.y)/Layout.UNITS,"route %d/%d/%d" % [id,index,lane])
		for item: Array in data.COVER:
			var r := Plan.rect(bounds,item[0])
			var tint := image.get_pixelv(r.get_center()).to_html(false)
			_check(tint == ("98b5b4" if item.size() > 3 else "202e38"), "missing screen or stair")
		var objectives := Layout.objectives(id)
		for key in ["center","a","b","red","yellow"]:
			_pixel(image,bounds,objectives[key],"objective "+key)
		var directory := OS.get_cmdline_user_args()
		if not directory.is_empty() and not directory[0].begins_with("--"):
			var path: String = directory[0].path_join(Plan.TAGS[id]+".png")
			var source := Image.load_from_file(path) if FileAccess.file_exists(path) else null
			_check(source != null and source.get_data() == image.get_data(), "missing or different bake: " + path)
	print("FAIL " if errors else "PASS ", "compact plans points=",samples," checks=",checks," errors=",errors)
	quit(1 if errors else 0)
