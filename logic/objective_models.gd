extends Node3D
## Only public objective marks feed these props. Never sample the position
## of a carrier, including from the last snapshot on the opposing team.
const Rules = preload("res://logic/party_rules.gd")
const Layout = preload("res://logic/arena_layout.gd")
const FLAGS := [preload("res://art/objectives/flag_red.glb"), preload("res://art/objectives/flag_gold.glb")]
const CLOTH = preload("res://shaders/pennant.gdshader")
var _mode := -1
var _ray := PhysicsRayQueryParameters3D.new()
var _paint := StandardMaterial3D.new()
var _cloth := ShaderMaterial.new()
var _docks: Array[MeshInstance3D] = []
var _poles: Array[MeshInstance3D] = []
var _flags: Array[MeshInstance3D] = []

func _init() -> void:
	_paint.vertex_color_use_as_albedo = true
	_paint.roughness = 0.78
	_cloth.shader = CLOTH

func clear() -> void:
	hide()
	for prop: Node3D in get_children():
		prop.hide()
		prop.queue_free()
	_docks.clear()
	_poles.clear()
	_flags.clear()
	_mode = -1

func _instance(scene: PackedScene) -> Node3D:
	var prop := scene.instantiate() as Node3D
	for part: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.material_override = _paint
	add_child(prop)
	return prop

func _prepare(scenario: int) -> void:
	if _mode == scenario:
		return
	if _mode != -1:
		clear()
	_mode = scenario
	for i in 2:
		var flag := _instance(FLAGS[i])
		flag.rotation.y = PI / 2 if i == 0 else -PI / 2
		_docks.append(flag.find_child("Dock", true, false))
		_poles.append(flag.find_child("Mast", true, false))
		_flags.append(flag.find_child("Pennant", true, false))
		_flags[i].material_override = _cloth

func _sighted(run, eye: Vector3, at: Vector3) -> bool:
	if run.equipment.obscured(eye, at):
		return false
	_ray.from = eye
	_ray.to = at
	return get_world_3d().direct_space_state.intersect_ray(_ray).is_empty()

func _present_flags(run, eye: Vector3, marks: Array, stage: int) -> void:
	for i in 2:
		var base: Vector3 = marks[i + 2]
		_docks[i].global_position = base
		_docks[i].visible = _sighted(run, eye, base + Vector3.UP * 0.16)
		# A stolen flag leaves its socket empty. Ignore the marker entirely
		# while carried, even when it contains a previously seen position.
		var taken := (stage & (1 << i)) != 0
		var dropped := (stage & (4 << i)) != 0
		var spot: Vector3 = marks[i] if dropped and not taken else base
		var seen := not taken and _sighted(run, eye, spot + Vector3.UP * 1.65)
		if dropped:
			spot.y -= 0.17
		_poles[i].global_position = spot
		_flags[i].global_position = spot
		_poles[i].visible = seen
		_flags[i].visible = seen

func sync(run) -> void:
	if not run.online or not run.friends:
		if _mode != -1:
			clear()
		return
	var state: Dictionary = run.arena.room_state
	var rules: Dictionary = state.get("rules", {})
	var scenario := Rules.scenario(rules)
	if state.get("phase") != Rules.LIVE or scenario != Rules.FLAGS:
		if _mode != -1:
			clear()
		return
	var objective: Dictionary = state.get("objective", {})
	var marks: Array = objective.get("marks", [])
	if marks.size() != 4:
		hide()
		return
	for p: Vector3 in marks:
		if not p.is_finite() or p.length_squared() > 250.0 * 250.0:
			hide()
			return
	var camera: Camera3D = run.spectator.camera if run.spectator.active else run.runner.camera
	if not camera or not camera.is_inside_tree():
		hide()
		return
	_prepare(scenario)
	_ray.collision_mask = Layout.mask(Rules.arena(rules))
	_present_flags(run, camera.global_position, marks, objective.get("stage", 0))
	show()
