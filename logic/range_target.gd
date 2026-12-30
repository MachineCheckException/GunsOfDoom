extends Node3D
## A painted practice dummy built to the live standing hit volumes. The
## body is one vertex-coloured mesh, all entry marks share a single draw.
const Drill = preload("res://logic/range_drill.gd")
const Runner = preload("res://logic/runner.gd")
const Zones = preload("res://logic/hit_zones.gd")
const MAX_MARKS := 128
const EARLY := Color("58f3e5")
const LATE := Color("ff9a49")
const INK := Color("1e262b")
const BONE := Color("f4efe3")
const ORANGE := Color("fa7537")
const ZINC := Color("afbfbf")
const BLUE := Color("3ca7dd")
const SEGMENTS := 24

var history: Array[Vector4] = []
var _drill: Drill
var _forms: Dictionary[int, ArrayMesh] = {}
var _dummy: MeshInstance3D
var _spots: MultiMeshInstance3D
var _marks: MultiMesh
var _tier := -1
var _next := 0

static func _surface() -> StandardMaterial3D:
	var finish := StandardMaterial3D.new()
	finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	finish.vertex_color_use_as_albedo = true
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	return finish

static func _point(st: SurfaceTool, p: Vector3, color: Color) -> void:
	st.set_color(color)
	st.add_vertex(p)

static func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	for p: Vector3 in [a, b, c, a, c, d]:
		_point(st, p, tint)

static func _side(index: int) -> Vector3:
	var t := TAU * index / SEGMENTS
	return Vector3(sin(t), 0, cos(t))

static func _band(st: SurfaceTool, low: float, high: float, r: float, rr: float,
		tint: Color, split := false) -> void:
	for i in SEGMENTS:
		var a := _side(i)
		var b := _side(i + 1)
		var factor := .65 + .35 * maxf(0, .35 * a.x + .94 * a.z)
		var c := tint.darkened(1.0 - factor)
		if split and i in [0, SEGMENTS / 2]:
			c = INK
		_face(st, a*r + Vector3.UP*low, b*r + Vector3.UP*low,
			b*rr + Vector3.UP*high, a*rr + Vector3.UP*high, c)

static func _badge(r: float, i: int) -> Vector3:
	var x := r * cos(i * TAU / SEGMENTS)
	return Vector3(x, 1.12 + r * sin(i * TAU / SEGMENTS),
		sqrt(Zones.BODY_RADIUS * Zones.BODY_RADIUS - x*x) + .008)

static func _form(tier: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_surface())
	var r := .26
	var shoulders := Runner.STANDING - Zones.HELMET_HEIGHT
	_band(st, 0, .10, r, r, INK)
	_band(st, .10, .145, r, r, ORANGE)
	_band(st, .145, .51, r, r, ZINC, true)
	_band(st, .51, .557, r, r, INK)
	_band(st, .557, .78, r, r, BONE, true)
	_band(st, .78, .78, r, Zones.BODY_RADIUS, INK)
	r = Zones.BODY_RADIUS
	_band(st, .78, .843, r, r, INK)
	_band(st, .843, 1.33, r, r, BONE)
	_band(st, 1.33, 1.383, r, r, BLUE if tier >= 2 else ZINC)
	_band(st, 1.383, 1.402, r, r, INK)
	_band(st, 1.402, shoulders, r, r, BLUE if tier else ZINC)
	_band(st, shoulders, shoulders, r, .10, INK)
	for ring: Array in [[.23, .185, INK], [.185, .129, ORANGE], [.129, .082, BONE], [.082, 0., INK]]:
		for i in SEGMENTS:
			_face(st, _badge(ring[0], i), _badge(ring[0], i + 1),
				_badge(ring[1], i + 1), _badge(ring[1], i), ring[2])
	var cy := Runner.STANDING - Zones.HEAD_RADIUS
	for j in 12:
		var lo := .5 * PI - PI * j / 12
		var hi := lo - PI / 12
		var tint := INK if j in [5, 6] else ORANGE if j < 8 else BONE
		_band(st, cy + Zones.HEAD_RADIUS * sin(lo), cy + Zones.HEAD_RADIUS * sin(hi),
			Zones.HEAD_RADIUS * cos(lo), Zones.HEAD_RADIUS * cos(hi), tint)
	return st.commit()

static func _decal() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_surface())
	for i in 12:
		var a := Vector2.from_angle(TAU * i / 12)
		var b := Vector2.from_angle(TAU * (i + 1) / 12)
		var u := Vector3(a.x, a.y, 0)
		var v := Vector3(b.x, b.y, 0)
		_face(st, u*.047, v*.047, v*.031, u*.031, Color.WHITE)
		_point(st, u*.031, Color("101313"))
		_point(st, v*.031, Color("101313"))
		_point(st, Vector3.ZERO, Color("101313"))
	return st.commit()

func bind(drill: Drill, render := true) -> void:
	_drill = drill
	if render:
		_dummy = MeshInstance3D.new()
		_spots = MultiMeshInstance3D.new()
		_marks = MultiMesh.new()
		_dummy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_dummy)
		_marks.transform_format = MultiMesh.TRANSFORM_3D
		_marks.use_colors = true
		_marks.mesh = _decal()
		_marks.instance_count = MAX_MARKS
		_marks.visible_instance_count = 0
		_spots.multimesh = _marks
		_spots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_spots)
	drill.puncture.connect(_puncture)
	drill.changed.connect(clear)
	sync()

func sync() -> void:
	position = _drill.target
	if not _marks:
		return
	var current := int(_drill.armor > 0) + int(_drill.armor > 25)
	if _tier == current:
		return
	_tier = current
	if not _forms.has(current):
		_forms[current] = _form(current)
	_dummy.mesh = _forms[current]

func clear() -> void:
	history.clear()
	_next = 0
	if _marks:
		_marks.visible_instance_count = 0
	sync()

func _puncture(local: Vector3, normal: Vector3, opening: bool) -> void:
	var record := Vector4(local.x, local.y, local.z, float(opening))
	if history.size() == MAX_MARKS:
		history[_next] = record
	else:
		history.append(record)
	if _marks:
		var u := Vector3.RIGHT if absf(normal.y) > .999 else Vector3.UP.cross(normal).normalized()
		var v := normal.cross(u).normalized()
		var facing := Basis(u, v, normal)
		var bias := .015 + .000045 * _next
		_marks.set_instance_transform(_next, Transform3D(facing, local + normal * bias))
		_marks.set_instance_color(_next, EARLY if opening else LATE)
		_marks.visible_instance_count = history.size()
	_next = (_next + 1) % MAX_MARKS
