extends Node3D
## Five instanced draws at most, no colliders, lights or private transforms.
## An actual case exists only on a publicly known pickup spot.
const Plan = preload("res://logic/escape_plan.gd")
const STEEL := Color("6a818c")
const SHELL := Color("ffad2d")
const RUBBER := Color("162935")
const LAMP := Color("65fbd0")
const TINTS := [Color("ffc266"), Color("75d9ff")]
const STEPS := 48
var case_mesh: MultiMeshInstance3D
var pads: Array[MultiMeshInstance3D] = []
var arcs: Array[MultiMeshInstance3D] = []
var _blocked := -1
var _last_site := -1
var _carrying := false
var _pieces := []

func _piece(at: Vector3, dimensions: Vector3, color: Color, turn := 0.0) -> void:
	var basis := Basis(Vector3.UP, turn).scaled_local(dimensions)
	_pieces.append([Transform3D(basis, at), color])

func _build(unlit := false) -> MultiMeshInstance3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = .68
	if unlit:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var group := MultiMesh.new()
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.use_colors = true
	group.mesh = BoxMesh.new()
	group.instance_count = _pieces.size()
	for i in _pieces.size():
		group.set_instance_transform(i, _pieces[i][0])
		group.set_instance_color(i, _pieces[i][1])
	_pieces.clear()
	var instance := MultiMeshInstance3D.new()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.multimesh = group
	instance.material_override = material
	add_child(instance)
	return instance

func _case() -> void:
	_piece(Vector3(0,.35,0), Vector3(.55,.62,1.16), SHELL)
	_piece(Vector3(0,.49,0), Vector3(.58,.055,1.18), RUBBER)
	_piece(Vector3(0,.08,0), Vector3(.58,.065,1.18), STEEL)
	_piece(Vector3(0,.81,0), Vector3(.075,.07,.43), RUBBER)
	for side in [-1,1]:
		_piece(Vector3(0,.72,.19*side), Vector3(.074,.16,.06), STEEL)
		_piece(Vector3(0,.36,.37*side), Vector3(.59,.67,.092), RUBBER)
		_piece(Vector3(0,.48,.37*side), Vector3(.62,.18,.076), STEEL)
		_piece(Vector3(.29*side,.305,0), Vector3(.052,.19,.47), RUBBER)
		_piece(Vector3(.32*side,.31,0), Vector3(.018,.052,.33), LAMP)
		_piece(Vector3(0,.33,.591*side), Vector3(.3,.075,.032), RUBBER)
		_piece(Vector3(0,.675,.535*side), Vector3(.6,.042,.12), STEEL)
		for end in [-1,1]:
			_piece(Vector3(.234*end,.36,.548*side), Vector3(.14,.69,.135), RUBBER)
			_piece(Vector3(.235*end,.124,.548*side), Vector3(.15,.088,.146), STEEL)
	case_mesh = _build()

func _ring(tint: Color, progress: bool) -> MultiMeshInstance3D:
	for i in STEPS:
		var turn := TAU * i / STEPS
		var out := Vector3(sin(turn),0,cos(turn))
		var radius := Plan.RADIUS - (.17 if progress else .05)
		var at := out * radius + Vector3.UP * .046
		var length := .214 if progress else .24
		_piece(at, Vector3(length,.037,.1), tint, turn)
		if not progress and i % 6 == 0:
			_piece(at - out * .29, Vector3(.096,.041,.4), tint, turn)
	return _build(true)

func _init() -> void:
	_case()
	for i in 2:
		pads.append(_ring(TINTS[i], false))
		arcs.append(_ring(LAMP, true))

func sync(run, eye: Vector3, status: Dictionary, visible_at: Callable) -> void:
	var marks: Array = status.marks
	var stage: int = status.stage
	var live := Plan.site(stage)
	var mine: bool = run.local_slot >= 0 and status.get("carrier", -1) == run.local_slot
	if live >= 0 and live != _last_site:
		run.sound.play("charge")
	elif mine and not _carrying:
		run.sound.play("item")
	_last_site = live
	_carrying = mine
	case_mesh.visible = stage in [Plan.DEPOT, Plan.DROPPED] and visible_at.call(run, eye, marks[0] + Vector3.UP * .42)
	if case_mesh.visible:
		case_mesh.global_position = marks[0]
	for i in 2:
		var point: Vector3 = marks[i+1]
		pads[i].global_position = point
		pads[i].visible = visible_at.call(run, eye, point + Vector3.UP * .22)
		var active: bool = live == i and status.get("total", 0) > 0
		var blocked := i == live and Plan.blocked(stage)
		var color: Color = Color("f8533d") if blocked else TINTS[i]
		if (_blocked == i) != blocked:
			for n in pads[i].multimesh.instance_count:
				pads[i].multimesh.set_instance_color(n, color)
		arcs[i].visible = active and pads[i].visible
		if arcs[i].visible:
			arcs[i].global_position = point
			var filled: float = float(status.get("progress", 0)) / status.total
			arcs[i].multimesh.visible_instance_count = clampi(roundi(filled * STEPS), 0, STEPS)
	_blocked = live if Plan.blocked(stage) else -1
