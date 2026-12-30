extends MeshInstance3D
## A short-lived placement hint. It owns no collision and sees only geometry
## already replicated to this player. The server still validates the request.
const Devices = preload("res://logic/field_devices.gd")
const Gear = Devices.Gear
const Runner = Devices.Runner
const READY := Color("71f3c3")
const BLOCKED := Color("ff6d54")
const PERIOD := 50
var valid := false
var _kind := 0
var _next := 0
var _test_at := Vector3.INF
var _floor := 0.0
var _meshes: Dictionary[int, ArrayMesh] = {}

func _init() -> void:
	name = "PlacementHint"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()

func show_at(field: Devices, actor: Runner, kind: int, dir: Vector3) -> void:
	var facing := Vector3(dir.x,0,dir.z).normalized()
	if not facing.is_finite() or facing.is_zero_approx():
		hide()
		return
	var feet := actor.global_position
	var center := feet + facing * Devices.OFFSET
	var now := Time.get_ticks_msec()
	if not visible or kind != _kind or now >= _next or center.distance_squared_to(_test_at) > .09:
		_kind = kind
		_test_at = center
		_next = now + PERIOD
		var b := Vector4(feet.x,feet.y,feet.z,Runner.CROUCHED if actor.crouched else Runner.STANDING)
		var place := field.candidate(kind,b,dir,{})
		valid = place.is_finite()
		_floor = place.y if valid else feet.y
		var key := kind*2 + int(valid)
		if not _meshes.has(key):
			_meshes[key] = _model(kind,valid)
		mesh = _meshes[key]
	center.y = _floor
	global_transform = Transform3D(Basis.looking_at(facing),center)
	show()

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ink: Color) -> void:
	st.set_color(ink)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)

func _stroke(st: SurfaceTool, a: Vector3, b: Vector3, width: float, ink: Color, normal := Vector3.BACK) -> void:
	var edge := normal.cross(a.direction_to(b)) * width*.5
	_quad(st,a-edge,a+edge,b+edge,b-edge,ink)

func _symbol(st: SurfaceTool, p: Vector3, ok: bool, ink: Color) -> void:
	var w := .096
	if ok:
		_stroke(st,p + Vector3(-w,.006,0),p + Vector3(-.017,-.064,0),.035,ink)
		_stroke(st,p + Vector3(-.036,-.064,0),p + Vector3(w,.076,0),.035,ink)
	else:
		for side: int in [-1,1]:
			_stroke(st,p+Vector3(-.076,side*.076,0),p+Vector3(.076,-side*.076,0),.034,ink)

func _model(kind: int, ok: bool) -> ArrayMesh:
	var ink := READY if ok else BLOCKED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.vertex_color_use_as_albedo = true
	st.set_material(paint)
	if kind == Gear.BARRIER:
		var w := Devices.BARRIER_SIZE.x*.5
		var h := Devices.BARRIER_SIZE.y
		var z := Devices.BARRIER_SIZE.z*.5
		_quad(st,Vector3(-w,.02,z),Vector3(w,.02,z),Vector3(w,h,z),Vector3(-w,h,z),Color(ink,.12))
		for y: float in [.03,h]:
			_stroke(st,Vector3(-w,y,z),Vector3(w,y,z),.015,ink)
			for side: int in [-1,1]:
				_stroke(st,Vector3(side*w,y,z),Vector3(side*w,y,-z),.014,ink,Vector3.UP)
		for side: int in [-1,1]:
			for depth: float in [-z,z]:
				_stroke(st,Vector3(side*w,.03,depth),Vector3(side*w,h,depth),.015,ink)
			_stroke(st,Vector3(side*w/3,.07,z),Vector3(side*w/3,h-.04,z),.007,Color(ink,.5))
		_symbol(st,Vector3(0,h-.19,z+.01),ok,ink)
	else:
		for i in 28:
			var a := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/28)
			var b := Vector3.RIGHT.rotated(Vector3.UP,TAU*(i+1)/28)
			var bottom := Vector3.UP*.021
			var top := Vector3.UP*Devices.MINE_HEIGHT
			_quad(st,bottom+a*Devices.MINE_RADIUS,bottom+b*Devices.MINE_RADIUS,top+b*Devices.MINE_RADIUS,top+a*Devices.MINE_RADIUS,Color(ink,.27))
			_quad(st,top+a*.21,top+b*.21,top+b*Devices.MINE_RADIUS,top+a*Devices.MINE_RADIUS,ink)
			if i % 2:
				_quad(st,bottom+a*.37,bottom+b*.37,bottom+b*.40,bottom+a*.40,ink)
		_stroke(st,Vector3(0,.15,0),Vector3(0,.40,0),.01,ink)
		_symbol(st,Vector3(0,.50,0),ok,ink)
	st.index()
	return st.commit()
