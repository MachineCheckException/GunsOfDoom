extends Node3D
## Tiny, world-occluded indicators. Nothing is drawn through cover, on
## the HUD or on another team's map. Only a rendering client loads this.
const Gear = preload("res://logic/ordnance.gd")
const Audio = preload("res://logic/ordnance_audio.gd")
const Trails = preload("res://logic/ordnance_trails.gd")
const DARK := Color("1d252c")
const STEEL := Color("485965")
const EDGE := Color("8596a1")
const PAINT := Color("fdb548")
const BONE := Color("f9efcb")
const ALERT := Color("ff5128")
const SIDES := 16

class Burst extends Node3D:
	var trail := Trails.new()

	func begin(origin: Vector3, id: int, kind: int) -> void:
		add_child(trail)
		trail.impact(kind,origin,id,1)

	func _process(delta: float) -> void:
		var camera := get_viewport().get_camera_3d()
		if not camera or trail.bursts.is_empty():
			queue_free()
			return
		trail.begin(camera)
		trail.finish(delta)

var kind := 0
var armed := false
var _lamp: MeshInstance3D
var _clock := 0.0

func _material() -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	return paint

func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_material())
	return st

func _mesh(st: SurfaceTool) -> MeshInstance3D:
	var prop := MeshInstance3D.new()
	st.index()
	prop.mesh = st.commit()
	prop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(prop)
	return prop

func _band(st: SurfaceTool, r1: float, y1: float, r2: float, y2: float, paint: Color, stripe := false) -> void:
	for i in SIDES:
		var a := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/SIDES)
		var b := Vector3.RIGHT.rotated(Vector3.UP,TAU*(i+1)/SIDES)
		var p := a*r1 + Vector3.UP*y1
		var q := b*r1 + Vector3.UP*y1
		var s := b*r2 + Vector3.UP*y2
		var t := a*r2 + Vector3.UP*y2
		var tint := DARK if stripe and i%2 else paint
		var shade := .21 * (1.0 - a.dot(Vector3(.5,0,.8))) if y1 != y2 else 0.0
		st.set_color(tint.darkened(shade))
		st.add_vertex(p)
		st.add_vertex(q)
		st.add_vertex(s)
		if r2 > 0:
			st.add_vertex(p)
			st.add_vertex(s)
			st.add_vertex(t)

func _mine() -> void:
	var st := _begin()
	_band(st,.245,.003,.245,.046,DARK)
	_band(st,.245,.046,.221,.067,EDGE)
	_band(st,.221,.067,.175,.067,STEEL)
	_band(st,.175,.066,.15,.105,PAINT,true)
	_band(st,.15,.105,.097,.113,DARK)
	_band(st,.097,.113,.083,.125,EDGE)
	_band(st,.083,.125,0,.125,DARK)
	_mesh(st)
	st = _begin()
	_band(st,.126,.112,.117,.134,BONE)
	_band(st,.117,.134,.093,.134,BONE)
	_band(st,.093,.134,.091,.115,BONE)
	_band(st,.061,.126,.055,.14,BONE)
	_band(st,.055,.14,0,.14,BONE)
	_lamp = _mesh(st)
	var lamp := _material()
	lamp.vertex_color_use_as_albedo = false
	_lamp.material_override = lamp

func build(which: int, ticks: int, hp: int, audio: Audio.Sound) -> void:
	kind = which
	_mine()
	update_status(ticks,hp)
	if audio and not audio.muted:
		Audio._emit(audio,Audio.BOUNCE,global_position,12,-10)

func update_status(ticks: int, _hp: int) -> void:
	armed = ticks <= 1
	_lamp.material_override.albedo_color = ALERT if armed else PAINT
	set_process(not armed)

func _process(delta: float) -> void:
	_clock += delta
	_lamp.material_override.albedo_color = PAINT.darkened(.36*(1+sin(_clock*TAU*3)))

func finish(op: int, id: int, pos: Vector3, hp: int, audio: Audio.Sound) -> void:
	if op == Gear.CLEAR and hp > 0:
		return
	var explosion := op == Gear.END
	var point := pos + Vector3.UP * .16
	var burst := Burst.new()
	get_parent().get_parent().add_child(burst)
	burst.begin(point,id,Gear.FRAG if explosion else Gear.KNIFE)
	if audio and not audio.muted:
		if explosion:
			Audio.cue(audio,{"op":Gear.END,"kind":Gear.FRAG,"pos":point})
		else:
			Audio._emit(audio,Audio.BOUNCE,point,20,-7)
