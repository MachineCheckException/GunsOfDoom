extends Node3D
## Only public objective marks feed these props. Never sample the position
## of a carrier, including from the last snapshot on the opposing team.
const Rules = preload("res://logic/party_rules.gd")
const Layout = preload("res://logic/arena_layout.gd")
const FLAGS := [preload("res://art/objectives/flag_red.glb"), preload("res://art/objectives/flag_gold.glb")]
const CLOTH = preload("res://shaders/pennant.gdshader")
const Escape = preload("res://logic/escape_visual.gd")
const CARGO = preload("res://art/objectives/cargo.glb")
const CAPSULE = preload("res://art/objectives/capsule.glb")
const Zone = preload("res://logic/royale_zone.gd")
const BOUNDARY = preload("res://shaders/royale_wall.gdshader")
const DROPPED := Color("71ffdd")
const ACTIVE := Color("ffac3a")
const REMOVING := Color("77dfff")
const DRIVE := 1.8 / 70.0
const WHEEL := 0.22
var _mode := -1
var _ray := PhysicsRayQueryParameters3D.new()
var _paint := StandardMaterial3D.new()
var _cloth := ShaderMaterial.new()
var _docks: Array[MeshInstance3D] = []
var _poles: Array[MeshInstance3D] = []
var _flags: Array[MeshInstance3D] = []
var _escape: Escape
var _cargo: Node3D
var _axles: Array[MeshInstance3D] = []
var _track: Array[Vector3] = []
var _leg := -1
var _heading := Basis.IDENTITY
var _destination := Vector3.INF
var _corner := Vector3.INF
var _stage := 0
var _arena := -1
var _capsule: Node3D
var _lamps: StandardMaterial3D
var _ring: MeshInstance3D
var _zone := Zone.new()

func _init() -> void:
	_ray.hit_from_inside = true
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
	_escape = null
	_cargo = null
	_axles.clear()
	_track.clear()
	_stage = 0
	_arena = -1
	_capsule = null
	_ring = null
	_lamps = null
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
	if scenario == Rules.ESCAPE:
		_escape = Escape.new()
		add_child(_escape)
		return
	if scenario == Rules.ROYALE:
		var cylinder := CylinderMesh.new()
		cylinder.cap_top = false
		cylinder.cap_bottom = false
		cylinder.height = 24.0
		cylinder.top_radius = 1.0
		cylinder.bottom_radius = 1.0
		cylinder.radial_segments = 128
		cylinder.rings = 0
		var glow := ShaderMaterial.new()
		glow.shader = BOUNDARY
		cylinder.material = glow
		_ring = MeshInstance3D.new()
		_ring.mesh = cylinder
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ring)
		return
	if scenario == Rules.PAYLOAD:
		_cargo = _instance(CARGO)
		_axles.append(_cargo.find_child("FrontAxle", true, false))
		_axles.append(_cargo.find_child("RearAxle", true, false))
		var lights := _cargo.find_child("RunningLights", true, false) as MeshInstance3D
		var material := _paint.duplicate() as StandardMaterial3D
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lights.material_override = material
		return
	if scenario != Rules.FLAGS:
		_capsule = _instance(CAPSULE)
		_lamps = StandardMaterial3D.new()
		_lamps.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var pilot := _capsule.find_child("PilotLights", true, false) as MeshInstance3D
		pilot.material_override = _lamps
		return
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

func _steer(at: Vector3, snap: bool) -> void:
	# Snapshot positions are authoritative. Use the surveyed path only
	# to face the next bend and keep the wheels on the ramp at corners.
	var best := INF
	var index := 1
	for i in range(1, _track.size()):
		var p := Geometry3D.get_closest_point_to_segment(at, _track[i - 1], _track[i])
		var dist := p.distance_squared_to(at)
		if dist < best:
			best = dist
			index = i
	var forward := _track[index] - _track[index - 1]
	if best > 0.01 and not snap:
		forward = at - _destination
	if forward.length_squared() > 0.000001 and absf(forward.normalized().y) < 0.999:
		_heading = Basis.looking_at(forward, Vector3.UP)
	if snap:
		_cargo.global_position = at
		_cargo.basis = _heading
		_corner = Vector3.INF
		for axle in _axles:
			axle.rotation.x = 0.0
	elif index == _leg + 1 and _track[index - 1].distance_to(at) < 1.0:
		_corner = _track[index - 1]
	_leg = index
	_destination = at

func _drive(run, eye: Vector3, at: Vector3, stage: int, arena: int) -> void:
	var reset := stage != _stage or arena != _arena
	if reset:
		_stage = stage
		_arena = arena
		_track = Layout.objectives(arena).route
		if stage == 2:
			_track.reverse()
	if reset or at != _destination:
		_steer(at, reset or _cargo.global_position.distance_squared_to(at) > 4.0)
	var old := _cargo.global_position
	var next := old
	if _corner.is_finite():
		next = next.move_toward(_corner, DRIVE)
		if next == _corner:
			_corner = Vector3.INF
	if not _corner.is_finite():
		next = next.move_toward(_destination, maxf(0.0, DRIVE - old.distance_to(next)))
	_cargo.global_position = next
	if not _cargo.basis.is_equal_approx(_heading):
		_cargo.basis = _cargo.basis.slerp(_heading, 0.20).orthonormalized()
	if old != next:
		var spin := -old.distance_to(next) / WHEEL
		for axle in _axles:
			axle.rotate_x(spin)
	_cargo.visible = _sighted(run, eye, next + Vector3.UP * 0.65)

func _placed(state: Dictionary, team: int, stage: int) -> bool:
	# A missing third mark is normal for defenders until activation.
	# Also reject a stale mark during a pickup or a change of sides.
	if state.objective.get("carrier", -1) != -1:
		return false
	if stage == 3 or stage == 4:
		return true
	return stage in [0, 1] and state.has_all(["red", "yellow"]) and team == Rules.attack(state)

func _present_capsule(run, eye: Vector3, at: Vector3, stage: int) -> void:
	_capsule.global_position = at
	_capsule.visible = _sighted(run, eye, at + Vector3.UP * 0.26)
	if not _capsule.visible:
		return
	# A steady light for pickup, one warm pulse per second when armed
	# and two cooler pulses while someone holds the interaction.
	var tint := DROPPED
	if stage >= 3:
		var wave := TAU * float(run.ticks % 70) / 70.0
		if stage == 3:
			tint = ACTIVE.lerp(Color("da3a1c"), 0.50 - 0.50 * cos(wave))
		else:
			tint = REMOVING.lerp(Color("d4f7ff"), 0.50 - 0.50 * cos(2.0 * wave))
	if _lamps.albedo_color != tint:
		_lamps.albedo_color = tint

func sync(run) -> void:
	if not run.online or not run.friends:
		if _mode != -1:
			clear()
		return
	var state: Dictionary = run.arena.room_state
	var rules: Dictionary = state.get("rules", {})
	var scenario := Rules.scenario(rules)
	var charge := Rules.charge(rules)
	if state.get("phase") != Rules.LIVE or (not charge and scenario not in [Rules.FLAGS, Rules.PAYLOAD, Rules.ROYALE, Rules.ESCAPE]):
		if _mode != -1:
			clear()
		return
	var objective: Dictionary = state.get("objective", {})
	var marks: Array = objective.get("marks", [])
	var stage: int = objective.get("stage", 0)
	if (scenario == Rules.ESCAPE and (marks.size() != 3 or not objective.has("stage") or stage < 0 or stage >= Escape.Plan.OUT)) \
			or (scenario == Rules.FLAGS and marks.size() != 4) \
			or (scenario == Rules.PAYLOAD and (marks.is_empty() or stage not in [1, 2])) \
			or (charge and (marks.size() != 3 or not _placed(state, run.local_team, stage))):
		hide()
		return
	for p: Vector3 in marks:
		if not p.is_finite() or p.length_squared() > 250.0 * 250.0:
			hide()
			return
	if scenario == Rules.ROYALE:
		if not _zone.sample(objective, run.arena._server_tick) or _zone.radius < 0.05:
			hide()
			return
		_prepare(scenario)
		_ring.position = Vector3(_zone.center.x, 0, _zone.center.z)
		_ring.scale = Vector3(_zone.radius, 1, _zone.radius)
		show()
		return
	var camera: Camera3D = run.spectator.camera if run.spectator.active else run.runner.camera
	if not camera or not camera.is_inside_tree():
		hide()
		return
	_prepare(scenario)
	var arena := Rules.arena(rules)
	_ray.collision_mask = Layout.mask(arena)
	if scenario == Rules.ESCAPE:
		_escape.sync(run, camera.global_position, objective, _sighted)
	elif scenario == Rules.FLAGS:
		_present_flags(run, camera.global_position, marks, stage)
	elif charge:
		_present_capsule(run, camera.global_position, marks[2], stage)
	else:
		_drive(run, camera.global_position, marks[0], stage, arena)
	show()
