extends SceneTree
const Layout = preload("res://logic/arena_layout.gd")
const Plan = Layout.Plan
var layout := Layout.new()
var checks := 0
var failures := 0

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(why)

func _loaded(arena: int) -> void:
	var data: GDScript = Layout.DATA[arena]
	var labels := {}
	var plan := layout.overview.get_image()
	var b: Rect2 = data.BOUNDS
	var center := Vector3(b.get_center().x,0,-b.get_center().y)/Layout.UNITS
	_check(layout.map_uv(center).is_equal_approx(Vector2(.5,.5)),"off-centre")
	_check(layout.title() == Plan.TITLES[arena], "wrong title")
	for i in data.SPAWNS.size():
		var p := layout.feet(i)
		var uv := layout.map_uv(p)
		_check(Rect2(0,0,1,1).has_point(uv), "outside crop")
		_check(plan.get_pixelv(Vector2i(uv*Plan.SIZE)).a > .99, "not drawn")
		labels[layout.zone(p)] = true
		for point: Vector2 in layout.route(i,0):
			labels[layout.zone(Vector3(point.x,0,-point.y)/Layout.UNITS)] = true
	_check(not labels.has("") and labels.size() >= 3, "missing local callouts")
	var sites := layout.sites()
	if arena == Layout.SITE_B:
		_check(sites.size() == 1 and sites.B == Layout.objectives(arena).center,"wrong B marker")
		_check(layout.zone(sites.B) == "Точка B","wrong B label")
	else:
		_check(sites.is_empty(), "markers from unrelated courtyards")

func _initialize() -> void:
	root.add_child(layout)
	for id in range(Layout.LONG,Layout.SITE_B+1):
		var path := Plan.COMPACT % Plan.TAGS[id]
		layout.configure(id,false)
		_check(not layout.overview and not ResourceLoader.has_cached(path),"loaded client plan on server")
		layout.configure(id,true)
		_check(ResourceLoader.has_cached(path),"did not load active plan")
		_loaded(id)
		layout.configure(Layout.FULL,true)
		await process_frame
		await process_frame
		_check(not layout.overview and not ResourceLoader.has_cached(path),"plan leak in Full")
		_check(layout.title() == "Dust II" and layout.zone(Vector3.ZERO).is_empty(),"changed Full")
	print("FAIL " if failures else "PASS ", "compact plan lifecycle, labels, position checks=",checks," errors=",failures)
	quit(1 if failures else 0)
