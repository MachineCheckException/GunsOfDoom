extends SceneTree
## No arguments rebakes the original Full plan, as before.
## -- --arena compact --bake             four runtime resources
## -- --arena site_b --out /tmp/plan    one PNG, also accepts "all"
## -- --arena all --out /tmp/qa --routes    spawn and path overlay
const Layout = preload("res://logic/arena_layout.gd")
const Plan = preload("res://logic/arena_plan.gd")
const Spawns = preload("res://logic/net_spawns.gd")
const SIZE := Vector2i(672, 660)
const ORIGIN := Vector2(384, 507)
const SCALE := 5.4
const FLOOR := [5, 6, 10, 15, 22, 25]
const CRATES := [9, 17, 21]
var heights := PackedFloat32Array()
var plan: Image
var bounds := Rect2()
var clip := Rect2i(Vector2i.ZERO,SIZE)
var arena := Layout.FULL

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		_build(Layout.FULL)
		quit(plan.save_png("res://art/dust_ii/overview.png"))
		return
	var choice := ""
	var output := ""
	var bake := false
	var routes := false
	var i := 0
	while i < args.size():
		var key := args[i]
		i += 1
		match key:
			"--arena","--out":
				if i >= args.size():
					_usage()
					return
				if key == "--arena":
					choice = args[i]
				else:
					output = args[i].simplify_path()
				i += 1
			"--bake": bake = true
			"--routes": routes = true
			_:
				_usage()
				return
	var ids: Array = []
	if choice == "all":
		ids = range(Plan.TAGS.size())
	elif choice == "compact":
		ids = range(Layout.LONG,Layout.SITE_B+1)
	elif choice in Plan.TAGS:
		ids = [Plan.TAGS.find(choice)]
	if ids.is_empty() or (bake and (routes or ids.front() < 1 or ids.back() > Layout.SITE_B)) or (not bake and not output):
		_usage()
		return
	if output and DirAccess.make_dir_recursive_absolute(output) != OK:
		printerr("Cannot create ",output)
		quit(1)
		return
	for id: int in ids:
		_build(id)
		var tag: String = Plan.TAGS[id]
		if bake:
			var path := Plan.COMPACT % tag
			var folder := ProjectSettings.globalize_path(path.get_base_dir())
			if DirAccess.make_dir_recursive_absolute(folder) != OK or ResourceSaver.save(
					ImageTexture.create_from_image(plan),path,ResourceSaver.FLAG_COMPRESS) != OK:
				printerr("Cannot write ",path)
				quit(1)
				return
		if routes:
			_routes()
		if output:
			var file := output.path_join(tag+".png")
			if plan.save_png(file) != OK:
				printerr("Cannot write ",file)
				quit(1)
				return
		print("Plan ",tag," ",plan.get_size()," ",plan.get_used_rect())
	quit()

func _usage() -> void:
	printerr("Expected --arena all|compact|%s and --out DIRECTORY [--routes] or --bake" % "|".join(Plan.TAGS))
	quit(2)

func _build(id: int) -> void:
	arena = id
	if Layout.original(id):
		var path := "res://art/%s/overview.res" % Layout.DATA[id].FOLDER
		plan = (load(path) as Texture2D).get_image()
		bounds = Layout.DATA[id].BOUNDS
		return
	bounds = Rect2() if id == Layout.FULL else Layout.DATA[id].BOUNDS
	clip = Rect2i(Vector2i.ZERO,SIZE) if id == Layout.FULL else Plan.rect(bounds,bounds)
	plan = Image.create_empty(SIZE.x,SIZE.y,false,Image.FORMAT_RGBA8)
	heights.resize(SIZE.x * SIZE.y)
	heights.fill(-INF)
	var mesh: ArrayMesh = load("res://art/dust_ii/courtyards.res")
	for surface in mesh.get_surface_count():
		if surface not in FLOOR and surface not in CRATES:
			continue
		var data := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			if normals[indices[i]].y < 0.65:
				continue
			var a := points[indices[i]]
			var b := points[indices[i + 1]]
			var c := points[indices[i + 2]]
			var altitude := (a.y + b.y + c.y) / 3.0
			if surface == 10 and altitude > 4.1: # wall coping and roofs
				continue
			var color := Color("354a59").lerp(Color("879fa3"), clampf((altitude + 4.8) / 8.0, 0, 1))
			if surface in CRATES:
				color = Color("23323e")
			elif surface in [15, 25] and arena == Layout.FULL:
				color = Color("ffc062")
			elif normals[indices[i]].y < 0.995:
				color = Color("417678")
			_triangle(_project(a), _project(b), _project(c), altitude, color)
	if arena != Layout.FULL:
		_trim()
	_edges()
	if arena != Layout.FULL:
		_overlay()

func _project(p: Vector3) -> Vector2:
	if arena != Layout.FULL:
		return Plan.project(bounds,p)
	return ORIGIN + Vector2(p.x, p.z) * SCALE

func _triangle(a: Vector2, b: Vector2, c: Vector2, h: float, color: Color) -> void:
	var winding := signf((b - a).cross(c - a))
	if winding == 0:
		return
	var begin := Vector2i(a.min(b).min(c).floor()).max(clip.position)
	var end := Vector2i(a.max(b).max(c).ceil()).min(clip.end)
	for y in range(begin.y, end.y):
		for x in range(begin.x, end.x):
			var index := y * SIZE.x + x
			if h < heights[index]:
				continue
			var point := Vector2(x + 0.5, y + 0.5)
			if (b - a).cross(point - a) * winding < -0.003:
				continue
			if (c - b).cross(point - b) * winding < -0.003:
				continue
			if (a - c).cross(point - c) * winding < -0.003:
				continue
			heights[index] = h
			plan.set_pixel(x, y, color)

func _trim() -> void:
	# A rectangular crop can include the adjoining tunnel or a separate
	# yard. Retain the floor components containing a real spawn.
	var seen := PackedByteArray()
	seen.resize(heights.size())
	var todo := PackedInt32Array()
	for spawn: Vector4 in Layout.DATA[arena].SPAWNS:
		var at := Vector2i(_project(Vector3(spawn.x,0,-spawn.y)/Layout.UNITS))
		var key := at.x + at.y*SIZE.x
		seen[key] = 1
		todo.append(key)
	const OFFSETS := [-1,1,-SIZE.x,SIZE.x]
	var cursor := 0
	while cursor < todo.size():
		var key := todo[cursor]
		cursor += 1
		for offset: int in OFFSETS:
			# Compact crops always leave a 24 px margin.
			var next := key + offset
			if not seen[next] and is_finite(heights[next]):
				seen[next] = 1
				todo.append(next)
	for i in heights.size():
		if not seen[i] and is_finite(heights[i]):
			heights[i] = -INF
			plan.set_pixel(i%SIZE.x,i/SIZE.x,Color(0,0,0,0))

func _edges() -> void:
	for y in range(1, SIZE.y - 1):
		for x in range(1, SIZE.x - 1):
			var index := y * SIZE.x + x
			var h := heights[index]
			if h == -INF:
				continue
			var adjacent := minf(minf(heights[index - 1], heights[index + 1]),
				minf(heights[index - SIZE.x], heights[index + SIZE.x]))
			if adjacent == -INF or h - adjacent > 1:
				var tint := Color("d5e0d9") if adjacent == -INF else Color("a5bdb8")
				if arena == Layout.FULL:
					plan.set_pixel(x,y,tint)
				else:
					plan.fill_rect(Rect2i(x-1,y-1,3,3),tint)

func _overlay() -> void:
	# Amber perimeter corresponds to the inside face of the room-only
	# collision. Tall screens have a dark interior, stairs retain a tread.
	const WALL := Color("f5b765")
	const EDGE := Color("aec9c9")
	for item: Array in Layout.DATA[arena].COVER:
		var r := Plan.rect(bounds,item[0]).intersection(clip)
		if item.size() > 3 and item[3] == &"step":
			plan.fill_rect(r,Color("98b5b4"))
			plan.fill_rect(Rect2i(r.position,Vector2i(2,r.size.y)),Color("516c76"))
		else:
			plan.fill_rect(r,EDGE)
			plan.fill_rect(r.grow(-3),Color("202e38"))
	for i in range(clip.position.x,clip.end.x):
		for y: int in [clip.position.y,clip.end.y-1]:
			if plan.get_pixel(i,y).a > .5:
				plan.fill_rect(Rect2i(i,y-2,1,5),WALL)
	for i in range(clip.position.y,clip.end.y):
		for x: int in [clip.position.x,clip.end.x-1]:
			if plan.get_pixel(x,i).a > .5:
				plan.fill_rect(Rect2i(x-2,i,5,1),WALL)

func _dot(p: Vector2, width: int, color: Color) -> void:
	var half := Vector2i(width,width)
	var r := Rect2i(Vector2i(p.round()) - half, 2*half+Vector2i.ONE)
	plan.fill_rect(r.intersection(Rect2i(Vector2i.ZERO,SIZE)),color)

func _line(a: Vector2, b: Vector2, size: int, color: Color) -> void:
	var n := maxi(1,ceili(a.distance_to(b)))
	for j in n+1:
		_dot(a.lerp(b,float(j)/n),size,color)

func _routes() -> void:
	var markers: Array[Vector3] = []
	var objectives := Layout.objectives(arena)
	for key in ["route","to_a","to_b"]:
		var way: Array = objectives[key]
		var color := Color("f8e398") if key == "route" else Color("eaad54")
		for i in range(1,way.size()):
			_line(_project(way[i-1]),_project(way[i]),2,color)
	if arena == Layout.FULL:
		for i in Spawns.POINTS.size():
			var p := _project(Spawns.feet(i))
			markers.append(Vector3(p.x,p.y,Spawns.POINTS[i].w))
	else:
		var data: GDScript = Layout.DATA[arena]
		var layout := Layout.new()
		layout.configure(arena,false)
		for i in data.SPAWNS.size():
			var start := _project(layout.feet(i))
			markers.append(Vector3(start.x,start.y,layout.yaw(i)))
			for lane in data.LANES.size():
				var previous := start
				for point: Vector2 in layout.route(i,lane):
					var next := _project(Vector3(point.x,0,-point.y)/Layout.UNITS)
					_line(previous,next,1,Color("65d9c6"))
					previous = next
		layout.free()
	for start in markers:
		var p := Vector2(start.x,start.y)
		_dot(p,6,Color("1b2933"))
		_dot(p,4,Color("eff9fc"))
		_line(p,p+Vector2.from_angle(start.z)*14,1,Color("f7c275"))
