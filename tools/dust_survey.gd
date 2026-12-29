extends SceneTree
## Bake the overhead view from the same world-space triangles used in play.
## godot --headless --path . --script res://tools/dust_survey.gd
const SIZE := Vector2i(672, 660)
const ORIGIN := Vector2(384, 507)
const SCALE := 5.4
const FLOOR := [5, 6, 10, 15, 22, 25]
const CRATES := [9, 17, 21]
var heights := PackedFloat32Array()
var plan := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)

func _initialize() -> void:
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
			elif surface in [15, 25]:
				color = Color("ffc062")
			elif normals[indices[i]].y < 0.995:
				color = Color("417678")
			_triangle(_project(a), _project(b), _project(c), altitude, color)
	_edges()
	var result := plan.save_png("res://art/dust_ii/overview.png")
	quit(result)

func _project(p: Vector3) -> Vector2:
	return ORIGIN + Vector2(p.x, p.z) * SCALE

func _triangle(a: Vector2, b: Vector2, c: Vector2, h: float, color: Color) -> void:
	var winding := signf((b - a).cross(c - a))
	if winding == 0:
		return
	var begin := Vector2i(a.min(b).min(c).floor()).max(Vector2i.ZERO)
	var end := Vector2i(a.max(b).max(c).ceil()).min(SIZE)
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

func _edges() -> void:
	for y in range(1, SIZE.y - 1):
		for x in range(1, SIZE.x - 1):
			var index := y * SIZE.x + x
			var h := heights[index]
			if h == -INF:
				continue
			var adjacent := minf(minf(heights[index - 1], heights[index + 1]),
				minf(heights[index - SIZE.x], heights[index + SIZE.x]))
			if adjacent == -INF:
				plan.set_pixel(x, y, Color("d5e0d9"))
			elif h - adjacent > 1.0:
				plan.set_pixel(x, y, Color("a5bdb8"))
