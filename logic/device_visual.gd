extends Node3D
## Tiny, world-occluded indicators. Nothing is drawn through cover, on
## the HUD or on another team's map. Only a rendering client loads this.
const Devices = preload("res://logic/field_devices.gd")
const Gear = Devices.Gear
const Audio = preload("res://logic/ordnance_audio.gd")
const Trails = preload("res://logic/ordnance_trails.gd")
const DARK := Color("1d252c")
const STEEL := Color("485965")
const EDGE := Color("8596a1")
const PAINT := Color("fdb548")
const BONE := Color("f9efcb")
const ALERT := Color("ff5128")
const SIDES := 16
const LOCK = preload(Gear.Items.MINE.effect)
const DEPLOY = preload(Gear.Items.BARRIER.effect)
const COLLAPSE = preload(Gear.Items.BARRIER.collapse)
const COVER := Color("365566")
const PILOT := Color("69f0dc")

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
var _cube: Array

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

func _box(st: SurfaceTool, pos: Vector3, size: Vector3, color: Color, roll := 0.0) -> void:
	var basis := Basis(Vector3.BACK,roll)
	var vertices: PackedVector3Array = _cube[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = _cube[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = _cube[Mesh.ARRAY_INDEX]
	for i in indices:
		var normal := basis * normals[i]
		var shade := .32 - .26*normal.y - .23*absf(normal.z) + .11*normal.x
		st.set_color(color.darkened(shade))
		st.add_vertex(pos + basis * (vertices[i]*size))

func _barrier() -> void:
	# Two feet and three linked plates. The luminous gauge is visible from
	# both sides and moves independently of the single static shell.
	_cube = BoxMesh.new().get_mesh_arrays()
	var st := _begin()
	_box(st,Vector3(0,.495,0),Vector3(1.76,.99,.181),DARK)
	for i: int in [-1,0,1]:
		var origin := Vector3(i*.586,.555,0)
		_box(st,origin,Vector3(.557,.932,.204),COVER)
		_box(st,origin + Vector3.UP*.449,Vector3(.561,.058,.215),EDGE)
		for side: int in [-1,1]:
			var face := origin + Vector3.BACK*side*.108
			_box(st,face + Vector3.DOWN*.054,Vector3(.466,.558,.018),STEEL)
			_box(st,face + Vector3.DOWN*.054,Vector3(.418,.514,.022),DARK)
			for k in range(-2,3):
				_box(st,face + Vector3(0,k*.093-.054,side*.018),Vector3(.401,.079,.016),COVER)
			_box(st,face + Vector3.UP*.337,Vector3(.448,.105,.02),DARK)
			if i != 0:
				for k in range(-2,3):
					_box(st,face + Vector3(k*.08,.337,side*.012),Vector3(.045,.109,.012),PAINT,-.48*i)
				for k: int in [-1,1]:
					_box(st,face + Vector3(.187*k,.154,side*.029),Vector3(.026,.026,.008),EDGE,.785)
			else:
				for k: int in [-1,1]:
					_box(st,face + Vector3(.075*k,-.004,side*.03),Vector3(.167,.045,.009),BONE,-k*.5)
					_box(st,face + Vector3(.075*k,-.099,side*.03),Vector3(.167,.045,.009),PAINT,-k*.5)
	for side: int in [-1,1]:
		_box(st,Vector3(side*.854,.555,0),Vector3(.092,.99,.25),STEEL)
		_box(st,Vector3(side*.854,.939,0),Vector3(.094,.108,.258),PAINT)
		_box(st,Vector3(side*.68,.066,0),Vector3(.43,.132,.28),DARK)
		_box(st,Vector3(side*.68,.126,0),Vector3(.364,.052,.269),EDGE)
		_box(st,Vector3(side*.293,.545,0),Vector3(.035,.86,.216),STEEL)
	_mesh(st)
	st = _begin()
	for side: int in [-1,1]:
		_box(st,Vector3(0,.892,side*.122),Vector3(.402,.056,.008),BONE)
	_lamp = _mesh(st)
	var lamp := _material()
	lamp.vertex_color_use_as_albedo = false
	_lamp.material_override = lamp
	_cube.clear()

# A small contact shadow follows the exact footprint and rotates with the
# collider, including on mobile renderers with world shadows disabled.
func _contact() -> void:
	var st := _begin()
	var paint := _material()
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	st.set_material(paint)
	var shade := Color(.015,.025,.04,.42)
	var fade := Color(shade,0)
	var n := 4 if kind == Gear.BARRIER else SIDES
	var oval := Vector3(.89,0,.145) if kind == Gear.BARRIER else Vector3(.235,0,.235)
	var outer := oval + Vector3(.13,0,.13)
	var floor_at := Vector3.UP*.009
	for i in n:
		var a := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/n)
		var b := Vector3.RIGHT.rotated(Vector3.UP,TAU*(i+1)/n)
		if kind == Gear.BARRIER:
			a = [Vector3(-1,0,-1),Vector3(1,0,-1),Vector3(1,0,1),Vector3(-1,0,1)][i]
			b = Vector3(-a.z,0,a.x)
		var p := floor_at+a*oval
		var q := floor_at+b*oval
		var s := floor_at+b*outer
		var t := floor_at+a*outer
		st.set_color(shade)
		st.add_vertex(floor_at)
		st.add_vertex(p)
		st.add_vertex(q)
		st.add_vertex(p)
		st.add_vertex(q)
		st.set_color(fade)
		st.add_vertex(s)
		st.add_vertex(s)
		st.add_vertex(t)
		st.set_color(shade)
		st.add_vertex(p)
	_mesh(st).name = "Contact"

func build(which: int, ticks: int, hp: int, audio: Audio.Sound) -> void:
	kind = which
	if kind == Gear.BARRIER:
		_barrier()
	else:
		_mine()
	_contact()
	update_status(ticks,hp)
	if audio and not audio.muted:
		if kind == Gear.BARRIER:
			Audio._emit(audio,DEPLOY,global_position,22,-7)
		else:
			Audio._emit(audio,Audio.BOUNCE,global_position,12,-10)

func update_status(ticks: int, hp: int, audio: Audio.Sound = null) -> void:
	if kind == Gear.BARRIER:
		var ratio := clampf(hp / float(Devices.BARRIER_HP),.001,1)
		var expiring := ticks <= Devices.BARRIER_WARNING
		_lamp.scale.x = ratio
		_lamp.material_override.albedo_color = ALERT if ratio <= .25 else (PAINT if ratio <= .5 else PILOT)
		set_process(expiring)
		return
	if not armed and ticks <= 1 and audio and not audio.muted:
		Audio._emit(audio,LOCK,global_position,12,-12)
	armed = ticks <= 1
	_lamp.material_override.albedo_color = ALERT if armed else PAINT
	set_process(not armed)

func _process(delta: float) -> void:
	_clock += delta
	var tint := ALERT if kind == Gear.BARRIER else PAINT
	_lamp.material_override.albedo_color = tint.darkened(.30*(1+sin(_clock*TAU*3)))

func finish(op: int, id: int, pos: Vector3, hp: int, audio: Audio.Sound) -> void:
	if op == Gear.CLEAR and hp > 0:
		return
	var explosion := op == Gear.END
	var point := pos + Vector3.UP * (.64 if kind == Gear.BARRIER else .16)
	var burst := Burst.new()
	get_parent().get_parent().add_child(burst)
	burst.begin(point,id,Gear.FRAG if explosion else Gear.KNIFE)
	if audio and not audio.muted:
		if kind == Gear.BARRIER:
			Audio._emit(audio,COLLAPSE,point,28,-6)
		elif explosion:
			Audio.cue(audio,{"op":Gear.END,"kind":Gear.FRAG,"pos":point})
		else:
			Audio._emit(audio,Audio.BOUNCE,point,20,-7)
