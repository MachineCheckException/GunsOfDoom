@tool
extends Node3D
## The level is built from editable brushes in Spillway/Plan.
## The mesh, collision and survey map all use the same edges.
const Zone = preload("res://logic/zone.gd")
const Gate = preload("res://logic/lift_gate.gd")
const PANEL = preload("res://shaders/panel.gdshader")
const SIDES := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const CORNERS := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN]
const ORDER := [0, 1, 2, 0, 2, 3]
const UVS := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]

@export_tool_button("Rebuild geometry") var rebuild_geometry = rebuild
var rooms: Dictionary[Vector2i, Zone] = {}
var gates: Array[Gate] = []
var survey: Array[Vector4] = []
var survey_tags: Array[int] = []
var paints: Dictionary[String, ShaderMaterial] = {}
var _walls: Dictionary[Vector2i, String] = {}
var _surfaces: Dictionary[String, SurfaceTool] = {}
var _shape := PackedVector3Array()
var _body: StaticBody3D

func _ready() -> void:
	rebuild()

func rebuild() -> void:
	if not is_inside_tree():
		return
	if is_instance_valid(_body):
		_body.free()
	_body = StaticBody3D.new()
	_body.name = "Geometry"
	add_child(_body, false, Node.INTERNAL_MODE_BACK)
	rooms.clear()
	gates.clear()
	paints.clear()
	survey.clear()
	survey_tags.clear()
	_walls.clear()
	for brush: Zone in $Plan.get_children():
		var rect := brush.bounds()
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				var tile := Vector2i(x, z)
				if brush.deck == "solid":
					rooms.erase(tile)
					_walls[tile] = brush.side
				else:
					rooms[tile] = brush
					_walls.erase(tile)
		if brush.gate:
			var gate := Gate.new()
			gate.name = brush.name
			_body.add_child(gate)
			gate.build(brush, _material(brush.side).duplicate())
			gates.append(gate)
	for tile: Vector2i in rooms:
		_build_tile(tile, rooms[tile])
	var mesh := ArrayMesh.new()
	for key in _surfaces:
		_surfaces[key].commit(mesh)
	_surfaces.clear()
	var architecture := MeshInstance3D.new()
	architecture.mesh = mesh
	architecture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(architecture)
	var solid := ConcavePolygonShape3D.new()
	solid.backface_collision = true
	solid.set_faces(_shape)
	_shape.clear()
	var collision := CollisionShape3D.new()
	collision.shape = solid
	_body.add_child(collision)

func _material(key: String) -> ShaderMaterial:
	if not paints.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = PANEL
		mat.set_shader_parameter("paint", load("res://art/environment/%s.png" % key))
		mat.set_shader_parameter("water", key == "water")
		mat.set_shader_parameter("core", key == "core")
		paints[key] = mat
	return paints[key]

func _point(tile: Vector2i, y: float) -> Vector3:
	return Vector3(tile.x, y, tile.y)

func _quad(key: String, vertices: Array, normal: Vector3, light: Color) -> void:
	if not _surfaces.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(_material(key))
		_surfaces[key] = st
	var surface := _surfaces[key]
	for i in ORDER:
		surface.set_normal(normal)
		surface.set_uv(UVS[i])
		surface.set_color(light)
		surface.add_vertex(vertices[i])
		_shape.append(vertices[i])

func _build_tile(p: Vector2i, zone: Zone) -> void:
	var sky := zone.ceiling == "sky"
	var lux := zone.brightness
	var floor_light := Color((lux + (35 if zone.ceiling == "lamps" else 2)) / 255.0, float(sky), 0)
	var floor_corners := []
	var roof_corners := []
	for offset in CORNERS:
		floor_corners.append(_point(p + offset, zone.position.y))
		roof_corners.append(_point(p + offset, zone.top()))
	_quad(zone.deck, floor_corners, Vector3.UP, floor_light)
	if not sky:
		_quad(zone.ceiling, roof_corners, Vector3.DOWN, Color((lux - 15) / 255.0, 0, 0))
	for i in 4:
		var step: Vector2i = SIDES[i]
		var q := p + step
		var other: Zone = rooms.get(q)
		if other == zone:
			continue
		var a: Vector2i = p + CORNERS[i]
		var b: Vector2i = p + CORNERS[(i + 1) % 4]
		var normal := -_point(step, 0)
		var light := Color((lux + (4 if step.x else -26)) / 255.0, 0, 1)
		var bottom := zone.position.y
		var top := zone.top()
		if other == null:
			var style: String = _walls.get(q, "rib" if zone.gate else zone.side)
			if style == "cliff":
				top = bottom + 0.69
				# Keep the edge impassable even at the high end of a step.
				var barrier := [_point(a, top+1), _point(b, top+1), _point(b, top), _point(a, top)]
				for n in ORDER:
					_shape.append(barrier[n])
			_wall(style, a, b, top, bottom, normal, light)
			_record(a, b, 0)
		else:
			if other.position.y > bottom:
				_wall("rim", a, b, other.position.y, bottom, normal, light)
				_record(a, b, -1)
			if other.top() < top and other.ceiling != "sky":
				_wall("rim", a, b, top, other.top(), normal, light)
			if zone.gate:
				_record(a, b, zone.gate)

func _wall(key: String, a: Vector2i, b: Vector2i, top: float, bottom: float, normal: Vector3, light: Color) -> void:
	_quad(key, [_point(a, top), _point(b, top), _point(b, bottom), _point(a, bottom)], normal, light)

func _record(a: Vector2i, b: Vector2i, tag: int) -> void:
	survey.append(Vector4(a.x, a.y, b.x, b.y))
	survey_tags.append(tag)

func room_at(p: Vector3) -> Zone:
	return rooms.get(Vector2i(floori(p.x), floori(p.z)))

func ground(p: Vector3) -> float:
	var room := room_at(p)
	return room.position.y if room else p.y

func reset() -> void:
	for gate in gates:
		gate.reset()
	paints["core"].set_shader_parameter("online", false)

func animate(time: float, delta: float) -> void:
	paints["water"].set_shader_parameter("time_s", time)
	for gate in gates:
		gate.tick(delta)
