extends Node3D
## One two-sided rack, one batch of entry/exit marks, one batch of chips.
## This script and its assets are only loaded when drawing a marked board.
const PLANKS = preload("res://art/wood/planks.gdshader")
const SPLINTER = preload("res://art/effects/wood/splinter.wav")
const DENT = preload("res://art/effects/wood/dent.wav")
const Sound = preload("res://logic/sound.gd")
const CHIP_LIMIT := 72
const MARK_LIMIT := 128
const TONES := ["bc7f4a", "bd8c53", "ae7444", "cc9461", "c88e54", "bd8151", "b67e54", "d59862", "c58e52", "b27c4c"]
const INK := Color("3c2821")
const PAINT := Color("ffe28a")
const IRON := Color("354454")
const LIGHT := Color("8ba1ac")
const WIDTH := .94
var marks: MultiMesh
var chips: MultiMesh
var _head := 0
var _start := PackedVector3Array()
var _velocity := PackedVector3Array()
var _time := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _cube: Array

func _ready() -> void:
	_rng.seed = 112357
	_cube = BoxMesh.new().get_mesh_arrays()
	var model := MeshInstance3D.new()
	model.name = "Planks"
	model.mesh = _boards()
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(model)
	_cube.clear()
	marks = _batch("Holes", MARK_LIMIT, _puncture())
	chips = _batch("Splinters", CHIP_LIMIT, _chip())
	_time.resize(CHIP_LIMIT)
	_start.resize(CHIP_LIMIT)
	_velocity.resize(CHIP_LIMIT)
	set_process(false)

func _batch(label: String, count: int, shape: ArrayMesh) -> MultiMesh:
	var node := MultiMeshInstance3D.new()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.name = label
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.mesh = shape
	mesh.instance_count = count
	mesh.visible_instance_count = 0
	mesh.custom_aabb = AABB(Vector3(-3,-1.5,-3),Vector3(6,5,6))
	node.multimesh = mesh
	add_child(node)
	return mesh

func _box(st: SurfaceTool, pos: Vector3, size: Vector3, color: Color, roll := 0.0) -> void:
	var basis := Basis(Vector3.BACK, roll)
	var vertices: PackedVector3Array = _cube[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = _cube[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = _cube[Mesh.ARRAY_INDEX]
	for i in indices:
		st.set_color(color)
		st.set_normal(basis * normals[i])
		st.add_vertex(pos + basis * (vertices[i] * size))

func _boards() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := ShaderMaterial.new()
	material.shader = PLANKS
	st.set_material(material)
	_box(st,Vector3.ZERO,Vector3(1.88,2.2,.106),INK)
	for i in 10:
		var y := (i - 4.5) * .22
		var tint := Color(TONES[i], 0)
		_box(st, Vector3(0,y,0), Vector3(1.88,.212,.12),tint)
		for edge: int in [-1,1]:
			for side: int in [-1,1]:
				_box(st,Vector3(edge * .864,y,side * .061),Vector3(.026,.026,.004),INK,.785)
	for side: int in [-1,1]:
		_box(st, Vector3(side,0,0),Vector3(.12,2.2,.16),IRON)
		for face: int in [-1,1]:
			_box(st,Vector3(side,0,face * .081),Vector3(.065,2.2,.003),LIGHT)
			for y: float in [-.94, .94]:
				_box(st,Vector3(side,y,face * .084),Vector3(.12,.22,.004),INK)
				for k in [-1,0,1]:
					_box(st,Vector3(side,y + k * .068,face * .087),Vector3(.114,.032,.003),PAINT,-.38)
		_stamp(st,side)
	st.index()
	return st.commit()

func _stamp(st: SurfaceTool, side: int) -> void:
	# Two arrows and a half-damage stencil are legible from either side.
	var origin := Vector3(-.495 * side, .77, .061 * side)
	_box(st, origin, Vector3(.595,.207,.002), INK)
	for i in 2:
		for j in [-1,1]:
			var p := origin + Vector3((-.231 + i * .081)*side, j * .034, .002 * side)
			_box(st,p,Vector3(.09,.029,.002),PAINT,-side * j * .94)
	for column in range(13):
		const MASK := ["0100000010111","1100000100001","0100001000111","0100010000100","1110100000111"]
		for row in 5:
			if MASK[row][column] == "1":
				var p := origin + Vector3((-.075 + column * .027)*side,(2-row)*.027,.002 * side)
				_box(st,p,Vector3(.027,.027,.002),Color("ffefca"))

func _unlit() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(material)
	return st

func _puncture() -> ArrayMesh:
	var st := _unlit()
	for i in 10:
		var a := Vector3.UP.rotated(Vector3.BACK, i * TAU / 10)
		var b := Vector3.UP.rotated(Vector3.BACK, (i+1) * TAU / 10)
		st.set_color(Color("231716"))
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(a * .018)
		st.add_vertex(b * .018)
		st.set_color(Color("e5bd85") if i % 2 else Color("8f5135"))
		st.add_vertex(a * .018)
		st.add_vertex(b * .018)
		st.add_vertex((a+b)*(.025 if i in [2,7] else .014))
	return st.commit()

func _chip() -> ArrayMesh:
	var st := _unlit()
	var tips := [Vector3(.042,0,0),Vector3(-.023,.01,0),Vector3(-.03,-.01,0),Vector3(-.03,0,.013)]
	var paint := [Color("c27838"),Color("ffe5a7"),Color("f9ce87"),Color("8b5431")]
	for i in 4:
		st.set_color(paint[i])
		for j in 3:
			st.add_vertex(tips[(i+j) % 4])
	return st.commit()

func _hit(pos: Vector3, sign_z: float, exit: bool) -> void:
	var size := 1.35 if exit else 1.0
	var basis := Basis(Vector3.BACK,_rng.randf_range(-.37,.37)).scaled(Vector3(size,size,1))
	# Keep torn edges inside the upright. The chips can travel past it.
	var fade := clampf((WIDTH-absf(pos.x))/.05,.12,1)
	basis = basis.scaled(Vector3(fade,1,1))
	marks.set_instance_transform(_head,Transform3D(basis,pos + Vector3.BACK * sign_z * .006))
	_head = (_head + 1) % MARK_LIMIT
	marks.visible_instance_count = mini(MARK_LIMIT, marks.visible_instance_count + 1)
	for i in (7 if exit else 4):
		var id := chips.visible_instance_count
		if id == CHIP_LIMIT:
			break
		_start[id] = pos
		_velocity[id] = Vector3(_rng.randf_range(-2.1,2.1),_rng.randf_range(.15,3.8),sign_z*_rng.randf_range(.94,4.0))
		_time[id] = 0.0
		chips.set_instance_transform(id,Transform3D(Basis.IDENTITY,pos))
		chips.visible_instance_count = id + 1
	set_process(true)

func strike(p: Vector3, side: float, through: bool, dir: Vector3, audio: Sound) -> void:
	_hit(p, side, false)
	if through:
		_hit(p + dir * (.12 / absf(dir.z)), -side, true)
	if audio and not audio.muted and audio.effect_level > 0:
		audio._spatial_clip(SPLINTER if through else DENT, to_global(p),
				-8 + linear_to_db(audio.effect_level),audio._sound_rng.randf_range(.93,1.08),true,25)

func clear() -> void:
	marks.visible_instance_count = 0
	chips.visible_instance_count = 0
	_head = 0
	set_process(false)

func _process(delta: float) -> void:
	var n := 0
	for i in chips.visible_instance_count:
		var t := _time[i] + delta
		var p := _start[i] + _velocity[i] * t + Vector3.DOWN * (8.0 * t * t)
		if t > .53 or p.y < -1.1:
			continue
		var basis := Basis(Vector3(.5345225,.2672612,.8017837), _velocity[i].x + t * 24)
		basis = basis.scaled(Vector3.ONE * clampf((.53 - t) * 8, .001, 1))
		chips.set_instance_transform(n, Transform3D(basis,p))
		_start[n] = _start[i]
		_velocity[n] = _velocity[i]
		_time[n] = t
		n += 1
	chips.visible_instance_count = n
	set_process(n > 0)
