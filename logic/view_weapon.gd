extends Node3D
## Rigid, camera-relative assemblies from the Blender generators in models/.
## All movement is driven by the gameplay tick so a local pause also freezes the rig.
const Flash = preload("res://logic/muzzle.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Extra = preload("res://logic/extra_models.gd")
const Blade = preload("res://logic/blade_stroke.gd")
const Motion = preload("res://logic/weapon_motion.gd")
const Finishes = preload("res://logic/personal_finishes.gd")
const PULSE := preload("res://art/arsenal/pulse.glb")
const SCATTER := preload("res://art/arsenal/scatter.glb")
const VIPER := preload("res://art/arsenal/viper.glb")
const PIKE := preload("res://art/arsenal/pike.glb")
const DART := preload("res://art/arsenal/dart.glb")
const RIVET := preload("res://art/arsenal/rivet.glb")
static var GUNS := ([PULSE, SCATTER, VIPER, PIKE, DART, RIVET] + Extra.GUNS).slice(0, Ballistics.WEAPON_COUNT)
const MUZZLES := [Vector3(0, 0.002, -0.665), Vector3(0, 0.009, -0.665),
	Vector3(0, 0.002, -0.448), Vector3(0, 0.005, -0.955), Vector3(0, 0.014, -0.191),
	Vector3(0, 0.006, -0.809)] + Extra.MUZZLES
# Camera-space rests for each sight. Viper's eye line passes through the
# hood, while Pike's eyepiece is centred just before the scope takes over.
const SIGHT_RESTS := [Vector3(0, -0.101, -0.390), Vector3(0, -0.101, -0.371),
	Vector3(0, -0.077, -0.322), Vector3(0, -0.099, -0.235), Vector3(0, -0.075, -0.315),
	Vector3(0, -0.117, -0.423)] + Extra.SIGHT_RESTS
const SIGHT_PITCH := [0.014, 0.010, -0.044, 0.0, 0.025, 0.005] + Extra.SIGHT_PITCH
const SCOPE_IN := Ballistics.SCOPE_IN
const MAG_GRIPS := [Vector3(0, -0.119, -0.143), Vector3(0, -0.085, -0.115),
	Vector3(0, -0.127, -0.142), Vector3(0, -0.103, -0.147), Vector3(0, -0.168, 0.046),
	Vector3(-0.049, -0.175, -0.151)] + Extra.MAG_GRIPS
const HAND_STOP := Motion.HAND_STOP
const ELBOW := Vector3(-0.365, -0.262, 0.108) # Left sleeve end in models/arsenal.py.
const PISTOL_GRIP := Motion.PISTOL_GRIP
const PISTOL_WRIST := Motion.PISTOL_WRIST
const BOLT_GRIPS := [Vector3(-0.083, 0.010, 0.079), HAND_STOP,
	Vector3(-0.097, 0.010, -0.102), Vector3(-0.122, -0.015, -0.050), Vector3(-0.034, 0.018, 0.034),
	Vector3(-0.108, 0.009, -0.044)] + Extra.BOLT_GRIPS
const BOLT_TRAVEL := [0.072, 0.097, 0.081, 0.111, 0.052, 0.095] + Extra.BOLT_TRAVEL
const GRIP := preload("res://art/arsenal/grip.glb")
const PAINT := preload("res://shaders/view_weapon.gdshader")

static var _pulse_parts: Array[ArrayMesh] = []
var _steel := ShaderMaterial.new()
var _collection: RefCounted
var _finish := -1
var _fabric := ShaderMaterial.new()
var _fire := ShaderMaterial.new()
var _light := 0.0
var _flash_frame := -1
var _flash_tick := -1
var _operator := -1
var _team := -1
var _shown := 0
var _rig: Node3D
var _weapons: Array[Node3D] = []
var _pump: Node3D
var _support: MeshInstance3D
var _trigger: MeshInstance3D
var _forearm: Mesh
var _grip_mesh: Mesh
var _sleeve: MeshInstance3D
var _cut := Blade.new()
var _motion := Motion.new()
var _last_power := 0.0
var _stance := 0.0
var _pose_at := -1.0
var _magazine: MeshInstance3D
var _bolt: Node3D
var _spare: MeshInstance3D
var _loading: Array[MeshInstance3D] = []
var _reloading := false
var _bursts: Array[MeshInstance3D] = []
var _cases: Array[MeshInstance3D] = []
var _eject_at := -1.0
var _port := Transform3D.IDENTITY
var _carry := Vector3.ZERO
var _ejecting := false
var _shot_at := -1.0
var _brass: Array[Brass] = []
var _round := 0

class Brass extends MeshInstance3D:
	var born := -1.0
	var port: Transform3D
	var flight: Vector3
	var size := Vector3.ONE

func _ready() -> void:
	_rig = Node3D.new()
	add_child(_rig)
	for mat in [_steel, _fabric, _fire]:
		mat.shader = PAINT
	_fabric.set_shader_parameter("gloves", true)
	_fire.set_shader_parameter("ignition", true)
	for scene: PackedScene in GUNS:
		var gun := _asset(scene, _steel)
		gun.hide()
		_weapons.append(gun)
	split_pulse(_weapons[0])
	_pump = _weapons[1].find_child("Pump", true, false)
	var gloves := _asset(GRIP, _fabric)
	_support = gloves.find_child("SupportHand", true, false)
	_trigger = gloves.find_child("TriggerHand", true, false)
	_forearm = _support.mesh
	_grip_mesh = _trigger.mesh
	_spare = _prop(null)
	var flash := Flash.crown()
	for offset in [MUZZLES[0], MUZZLES[1] - Vector3.RIGHT * 0.027, MUZZLES[1] + Vector3.RIGHT * 0.027]:
		var emitter := MeshInstance3D.new()
		emitter.mesh = flash
		emitter.material_override = _fire
		emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		emitter.position = offset
		emitter.visible = false
		_rig.add_child(emitter)
		_bursts.append(emitter)
	var shell := _casing_mesh()
	for i in 2:
		var spent := _prop(shell)
		spent.top_level = true
		_cases.append(spent)
		_loading.append(_prop(shell))
	# One shared mesh. At full rate the pistol has up to two cases
	# airborne at once, the Rivet up to six.
	var brass := _casing_mesh(true)
	for i in 6:
		var spent := Brass.new()
		spent.mesh = brass
		spent.material_override = _steel
		spent.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spent.top_level = true
		spent.hide()
		_rig.add_child(spent)
		_brass.append(spent)

func bind_collection(profile: RefCounted) -> void:
	if _collection:
		_collection.changed.disconnect(_paint)
	_collection = profile
	_collection.changed.connect(_paint)
	_paint()

func _paint() -> void:
	if _finish != _collection.finish:
		_finish = _collection.finish
		_steel.set_shader_parameter("finish_color", Finishes.tint(_finish))

func _prop(geometry: Mesh) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = geometry
	part.material_override = _steel
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.hide()
	_rig.add_child(part)
	return part

static func split_pulse(gun: Node3D) -> void:
	# Pulse predates the articulated assets. Its left locking lug and cell
	# pack are separate solids in a single baked surface. Partition the
	# indices once in model space without modifying the imported resource.
	var frame := gun.find_child("PulseFrame", true, false) as MeshInstance3D
	if _pulse_parts.is_empty():
		var arrays := frame.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var regions := PackedByteArray()
		regions.resize(vertices.size())
		for i in vertices.size():
			var p := vertices[i] * 1000.0 # Blender authoring units.
			if absf(p.x) < 31 and p.y < -47 and p.z > -196 and p.z < -94 \
					and (p.y <= -65 or p.z >= -170):
				regions[i] = 1
			elif p.x > -49.6 and p.x < -30 and p.y > -8.5 and p.y < 34.5 \
					and p.z > 33.5 and p.z < 97.5 and (p.x < -46 or absf(p.z - 64) > 23.5):
				regions[i] = 2
		var parts: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
		for i in range(0, indices.size(), 3):
			var piece := regions[indices[i]]
			if piece != regions[indices[i + 1]] or piece != regions[indices[i + 2]]:
				piece = 0
			for j in 3:
				parts[piece].append(indices[i + j])
		var receiver := ArrayMesh.new()
		arrays[Mesh.ARRAY_INDEX] = parts[0]
		receiver.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_pulse_parts.append(receiver)
		# Do not duplicate the whole receiver vertex buffer for moving parts.
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for i in [1, 2]:
			var moving := SurfaceTool.new()
			moving.begin(Mesh.PRIMITIVE_TRIANGLES)
			for index in parts[i]:
				moving.set_normal(normals[index])
				moving.set_color(colours[index])
				moving.add_vertex(vertices[index])
			moving.index()
			_pulse_parts.append(moving.commit())
	frame.mesh = _pulse_parts[0]
	for i in [1, 2]:
		var moving := MeshInstance3D.new()
		moving.name = "PulseMagazine" if i == 1 else "PulseBolt"
		moving.mesh = _pulse_parts[i]
		moving.material_override = frame.material_override
		moving.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		frame.add_sibling(moving)

func _asset(scene: PackedScene, mat: ShaderMaterial) -> Node3D:
	var asset := scene.instantiate() as Node3D
	for child: MeshInstance3D in asset.find_children("*", "MeshInstance3D", true, false):
		child.material_override = mat
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(asset)
	return asset

func muzzle_position(rounds_before := -1) -> Vector3:
	# Projection leaves X and Y untouched, so this is also the on-screen
	# origin for a world-space tracer. The shotgun uses the center of the pair.
	if _shown == 2:
		return (_bursts[1].global_position + _bursts[2].global_position) * 0.5
	if rounds_before >= 0 and _shown in [Motion.TWIN, Motion.DOUBLE]:
		return _rig.to_global(_motion.muzzle(rounds_before))
	return _bursts[0].global_position

func _select(id: int) -> void:
	_flash_frame = -1
	_reset_action()
	_shot_at = -1.0
	_last_power = 0.0
	_shown = id
	for i in _weapons.size():
		_weapons[i].visible = i + 1 == id
	var gun := _weapons[id - 1]
	_motion.mount(id, gun)
	_cut.clear()
	_trigger.mesh = Blade.part("Fist") if id == Motion.BLADE else _grip_mesh
	if id == Motion.BLADE and not _sleeve:
		_sleeve = MeshInstance3D.new()
		_sleeve.name = "KnifeSleeve"
		_sleeve.mesh = Blade.part("Cuff")
		_sleeve.material_override = _fabric
		_sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rig.add_child(_sleeve)
	if _sleeve:
		_sleeve.visible = id == Motion.BLADE
	_support.visible = id != Motion.BLADE
	_support.mesh = _trigger.mesh if id == Motion.TWIN else _forearm
	_trigger.transform = Transform3D.IDENTITY
	if id >= Extra.FIRST:
		_magazine = _motion.magazine
		_bolt = _motion.bolt
	else:
		_magazine = gun.find_child("*Magazine", true, false)
		_bolt = _pump if id == 2 else gun.find_child("*Bolt", true, false)
	_spare.mesh = _magazine.mesh if _magazine else null
	_bursts[0].position = MUZZLES[id - 1]

func _reset_action() -> void:
	if _shown >= Extra.FIRST:
		_motion.seat()
	if _magazine:
		_magazine.show()
		_magazine.transform = Transform3D.IDENTITY
	if _bolt:
		_bolt.transform = Transform3D.IDENTITY
	_support.transform = Transform3D.IDENTITY
	_spare.hide()
	_spare.transform = Transform3D.IDENTITY
	for shell in _loading:
		shell.hide()
	_reloading = false

func pose(runner, seconds: float, local_slot: int, local_team: int = -1) -> void:
	if not is_node_ready():
		return
	if local_slot != _operator:
		_operator = local_slot
		_fabric.set_shader_parameter("ember", _operator == 1)
	if local_team != _team:
		_team = local_team
		_fabric.set_shader_parameter("team", _team)
	var swap: float = clampf(runner.swap, 0.0, 1.0)
	if _shown != runner.weapon and (_shown == 0 or swap < 0.5):
		_select(runner.weapon)
	var twin := _shown == 2
	var pistol := _shown == Ballistics.PISTOL
	var extended := _shown >= Extra.FIRST
	var heavy := _shown == Ballistics.RIVET
	var progress := 0.0
	if _shown == runner.weapon and _shown != Motion.BLADE and runner.get("reload_ticks"):
		progress = runner.reload_progress()
	if _reloading and progress <= 0.0:
		_reset_action()
	var lower := sin(swap * PI)
	var lift := sin(seconds * 2.65)
	var bob: float = runner.bob
	var gait: float = runner.gait
	var lean: float = clampf(runner.sway / 10.0, -1.0, 1.0)
	var kick: float = runner.recoil
	var rise: float = clampf(runner.velocity.y / 8.0, -1.0, 1.0)
	var stroke := 0.0
	if twin and runner.cooldown > 12 and runner.cooldown < 36 and swap <= 0.0 and progress <= 0.0:
		stroke = pow(sin((36.0 - runner.cooldown) * PI / 24.0), 1.55)
	_pump.position.z = stroke * 0.097
	if pistol or _shown == Motion.JUDGE:
		_support.transform = _pivot(HAND_STOP, PISTOL_GRIP, PISTOL_WRIST)
	else:
		_support.position.z = _pump.position.z
		_support.position.x = -0.008 if twin else 0.0
	position = Vector3(0.211, -0.197, -0.444)
	position.x += sin(bob) * gait * 0.017 - lean * 0.018 + lower * 0.035
	position.y += lift * 0.0026 - (1.0 - cos(bob * 2.0)) * gait * 0.0065
	position.y += -lower * 0.263 - rise * 0.02 + kick * 0.009 + stroke * 0.013
	position.z += kick * 0.043 + lower * 0.04 - stroke * 0.019
	rotation = Vector3(0.055, 0.070, -0.047)
	rotation.x += kick * 0.029 - lower * 0.6 - stroke * 0.058 - rise * 0.034
	rotation.y += lean * 0.033 + sin(bob) * gait * 0.012 - lower * 0.32
	rotation.z += -lean * 0.049 + sin(bob) * gait * 0.018 + stroke * 0.14 + lower * 0.38
	if _shown == 3:
		position += Vector3(-0.014, -0.010, 0.040)
	elif _shown == 4:
		position += Vector3(0.016, -0.022, -0.027)
	elif pistol:
		position += Vector3(-0.066, 0.087, 0.064)
		rotation += Vector3(0.019 + 0.088 * kick, 0.064, -0.044)
	elif heavy:
		position += Vector3(-0.028, 0.016, -0.106)
		rotation += Vector3(-0.008, -0.034, -0.031)
	var power: float = runner.muzzle
	if extended:
		_extra_pose(runner, seconds, power, kick, progress)
	var prior := _last_power
	_last_power = power
	var blend = runner.get("aim_blend")
	var aim := clampf(float(blend), 0.0, 1.0) if blend != null else 0.0
	if not Motion.has_sights(_shown):
		aim = 0.0
	# The owner controls visibility on death. Hide only the meshes so the
	# muzzle and its world-space tracer origin keep following the camera.
	_rig.visible = _shown != 4 or aim < SCOPE_IN
	if aim > 0.0:
		_sight(aim, kick, stroke)
	if (pistol or heavy) and runner.muzzle >= 0.99 and prior < 0.99:
		_shot_at = seconds
		_eject_brass(seconds, runner.velocity)
	if progress > 0.0:
		var cells = runner.get("magazines")
		var rounds: int = cells[_shown - 1] if cells != null and cells.size() >= _shown else -1
		_reload(progress, rounds)
	if pistol or heavy:
		var age := seconds - _shot_at
		if age < 0.0 or age > 0.103:
			_shot_at = -1.0
		# The final shot starts an automatic reload on the very next tick.
		# Finish its opening stroke even while the support hand is moving.
		var rack := _bolt.position.z if progress > 0.0 else 0.0
		_bolt.position.z = maxf(rack, rivet_travel(age) if heavy else slide_travel(age))
	elif not extended and _shown >= 3 and progress <= 0.0:
		# The slide rides back with the shot and springs home before the
		# next round. The long receiver has a heavier, slower return.
		_bolt.position.z = kick * (0.028 if _shown == 3 else 0.049)
	if twin and runner.muzzle >= 0.99 and prior < 0.99:
		_eject_at = seconds + 0.174
		_ejecting = false
	if _eject_at >= 0.0:
		_eject_cases(seconds, runner.velocity)
	for spent in _brass:
		if spent.born >= 0.0:
			_fly_brass(spent, seconds)
	# Catch-up may consume an entire muzzle flash before the next draw.
	# Hold only the visual for that frame, never the light, shot or recoil.
	var shown_power := power
	if runner.get("soft_flash"):
		_flash_frame = -1
		shown_power = 0.0
	elif power >= .99 and prior < .99:
		_flash_frame = Engine.get_process_frames()
		_flash_tick = Engine.get_physics_frames()
	elif _flash_frame >= 0:
		if Engine.get_process_frames() != _flash_frame:
			_flash_frame = -1
		elif Engine.get_physics_frames() > _flash_tick:
			shown_power = 1.0
	_flash(shown_power, twin, seconds, aim)

func _extra_pose(runner, seconds: float, power: float, kick: float, progress: float) -> void:
	var index := _shown - Extra.FIRST
	var cells = runner.get("magazines")
	var rounds: int = cells[_shown - 1] if cells != null and cells.size() >= _shown else -1
	# The local shot has already consumed its cartridge. A positive edge also
	# survives a skipped render frame at the start of a burst.
	if power > 0.30 and power > _last_power and _shown == runner.weapon:
		if _shown == Motion.BLADE:
			_cut.strike(seconds - _shot_at)
		_shot_at = seconds
		_motion.fire(rounds + 1 if rounds >= 0 else -1)
		if _shown in [Motion.TRIDENT, Motion.FANG, Motion.WHISPER, Motion.TWIN]:
			_eject_brass(seconds, runner.velocity)
	else:
		_motion.supply(rounds)
	var age := seconds - _shot_at if _shot_at >= 0.0 and seconds >= _shot_at else 1.0
	if progress <= 0.0:
		_motion.shoot(age)
	_bursts[0].position = _motion.muzzle()
	var low := 1.0 if runner.get("crouched") else 0.0
	var dt := seconds - _pose_at
	_stance = move_toward(_stance, low, dt * 8.0) if dt >= 0 and dt < 0.25 else low
	_pose_at = seconds
	position += Extra.HIP_OFFSETS[index] + Vector3(-0.011, 0.009, -0.014) * _stance
	rotation += Extra.HIP_ANGLES[index] + Vector3(-0.006, 0.0, 0.026) * _stance
	match _shown:
		Motion.BLADE:
			transform = Blade.grip(transform, _cut.offset(age))
			_sleeve.transform = transform.affine_inverse() * Blade.sleeve(transform)
		Motion.JUDGE:
			rotation.x += 0.115 * kick
		Motion.DOUBLE:
			rotation.z -= _motion.side * 0.041 * kick
		Motion.TWIN:
			_trigger.transform = _motion.hand(true)
			_support.transform = _motion.hand(false)
			position.z -= kick * 0.034
		Motion.HAMMER:
			position.z += 0.038 * kick
			rotation.x += 0.026 * kick

static func slide_travel(age: float) -> float:
	# The slide clears the chamber in two 70 Hz ticks and returns under spring force.
	var stroke := smoothstep(-0.012, 0.026, age) * (1.0 - smoothstep(0.032, 0.103, age))
	return BOLT_TRAVEL[Ballistics.PISTOL - 1] * stroke

static func rivet_travel(age: float) -> float:
	# Short reciprocating stroke while firing. The manual pull uses the
	# full handle travel and must still finish after a last-round ejection.
	return 0.042 * smoothstep(0.0, 0.023, age) * (1.0 - smoothstep(0.026, 0.068, age))

func _sight(aim: float, kick: float, stroke: float) -> void:
	var t := aim
	if _shown == 3:
		# Seat the hood slightly early so the top bar clears the dot on
		# both the last tick of raising and the first tick of lowering.
		t = lerpf(aim, 1.0, smoothstep(0.88, 0.98, aim))
	elif _shown == Ballistics.RIVET:
		# Slide the wider rail past the dot between consecutive sight
		# samples. Keep the final settle continuous on a direction change.
		t = lerpf(aim, 1.0, smoothstep(0.64, 0.833, aim))
	elif _shown == Motion.FANG:
		# Carry the rim below the dot until the open aperture is aligned.
		t = lerpf(aim, 1.0, 0.70 * smoothstep(0.898, 0.905, aim))
	elif _shown == 4:
		# Centre the eyepiece one tick before the scope replaces the lens.
		t = smoothstep(0.0, 0.74, aim)
	var arc := 4.0 * t * (1.0 - t)
	var dip := -0.032 if _shown == 3 else -0.012
	if _shown == Motion.FANG:
		dip = -0.046
	var rest: Vector3 = SIGHT_RESTS[_shown - 1]
	rest.z += 0.018 * kick - 0.010 * stroke
	var pitch: float = SIGHT_PITCH[_shown - 1] + kick * 0.004 - stroke * 0.014
	var origin := position
	position = position.lerp(rest, t) + Vector3(0.0, dip, -0.021) * arc
	if _shown == Ballistics.RIVET:
		# Draw the stock back steadily as the hands align the aperture.
		var draw := origin.lerp(rest, aim)
		position.x += 0.021 * arc
		position.y = lerpf(draw.y, position.y, 0.74)
		position.z = draw.z
	rotation = rotation.lerp(Vector3(pitch, 0.0, 0.0), t) + Vector3(0.0, 0.0, -0.074) * arc

static func reload_lift(t: float, retained := false) -> float:
	if retained:
		return 0.86 * smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.69, 1.0, t))
	return smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.79, 1.0, t))

static func pull(t: float, retained := false) -> float:
	if retained:
		return 0.0
	return smoothstep(0.725, 0.80, t) * (1.0 - smoothstep(0.806, 0.86, t))

static func _pivot(anchor: Vector3, destination: Vector3, angles: Vector3) -> Transform3D:
	var turn := Basis.from_euler(angles)
	return Transform3D(turn, destination - turn * anchor)

static func departing_cell(id: int, t: float, retained := false) -> Transform3D:
	# Keep hold of the partly filled magazine all the way down to the belt.
	# An empty magazine tumbles out of the support hand instead.
	if retained and t > 0.285:
		return departing_cell(id, 0.285).interpolate_with(arriving_cell(id, 0.35), smoothstep(0.285, 0.35, t))
	var anchor: Vector3 = MAG_GRIPS[id - 1]
	var released := smoothstep(0.18, 0.285, t)
	var drop := clampf((t - 0.285) / 0.17, 0, 1)
	var shift := Vector3(-0.027, -0.164, -0.033 if id != 4 else -0.006) * released
	if id == Ballistics.PISTOL:
		shift = Vector3(0, -0.164, 0.041) * released
	elif id == Ballistics.RIVET:
		shift = Vector3(-0.063, -0.182, 0.005) * released
	elif id == Motion.FANG:
		shift = Vector3(-0.036, -0.117, 0.028) * released
	elif id == Motion.WHISPER:
		shift = Vector3(-0.014, -0.159, -0.049) * released
	elif id == Motion.TRIDENT:
		shift = Vector3(-0.023, -0.169, -0.020) * released
	shift += Vector3(-0.148 * drop, -0.18 * drop - 0.42 * drop * drop, 0.07 * drop)
	return _pivot(anchor, anchor + shift, Vector3(1.7, -0.63, -1.32) * drop)

static func arriving_cell(id: int, t: float) -> Transform3D:
	var anchor: Vector3 = MAG_GRIPS[id - 1]
	var reach := 1.0 - smoothstep(0.35, 0.54, t)
	var seat := 1.0 - smoothstep(0.54, 0.60, t)
	var shift := Vector3(-0.15, -0.33, 0.079) * reach
	shift += Vector3(0, -0.115, -0.022 if id != 4 else -0.005) * seat
	if id == Ballistics.PISTOL:
		shift = Vector3(-0.180, -0.211, 0.017) * reach + Vector3(0, -0.137, 0.034) * seat
	elif id == Ballistics.RIVET:
		shift = Vector3(-0.19, -0.27, 0.021) * reach + Vector3(-0.041, -0.136, 0.0) * seat
	elif id == Motion.FANG:
		shift = Vector3(-0.184, -0.196, 0.065) * reach + Vector3(-0.011, -0.087, 0.014) * seat
	elif id == Motion.WHISPER:
		shift = Vector3(-0.13, -0.231, -0.024) * reach + Vector3(0, -0.125, -0.048) * seat
	elif id == Motion.TRIDENT:
		shift = Vector3(-0.176, -0.236, 0.080) * reach + Vector3(0, -0.127, -0.018) * seat
	return _pivot(anchor, anchor + shift, Vector3(0.23, -0.14, 0.17) * reach)

func _reload(t: float, rounds: int) -> void:
	# All parts sample the same authoritative reload phase. Reconciliation,
	# cancellation, respawn or a skipped frame never leave a loose prop.
	_reloading = true
	if Motion.CONTACTS.has(_shown) or _shown == Motion.TWIN:
		_motion.load_pose(t)
		position += _motion.offset
		rotation += _motion.rotation
		if _shown == Motion.TWIN:
			_trigger.transform = _motion.hand(true)
			_support.transform = _motion.hand(false)
		else:
			_load_hand(_motion.grip, _motion.wrist, reload_lift(t))
		return
	var index := _shown - 1
	var retained := rounds > 0
	var lift := reload_lift(t, retained)
	var seat := smoothstep(0.54, 0.60, t) * (1.0 - smoothstep(0.60, 0.68, t))
	var rack := pull(t, retained)
	var twirl := sin(PI * smoothstep(0.18, 0.63, t))
	position += Vector3(0.042, 0.107, -0.091) * lift
	if _shown == Ballistics.PISTOL:
		# Expose the magazine well, then lower the slide under the sight
		# line so the support arm doesn't sweep across the target.
		var level := 0.0 if retained else smoothstep(0.60, 0.725, t) * (1.0 - smoothstep(0.816, 0.978, t))
		position += Vector3(-0.004, 0.051, -0.080) * lift + Vector3(0.017, -0.107, -0.020) * level
		rotation += Vector3(0.045, 0.125, -0.135) * lift
		rotation.z += 0.25 * level
	elif _shown == Ballistics.RIVET:
		# Tilt the receiver outwards, exposing the brass feed and both
		# lower latches while the much wider box clears the support glove.
		position += Vector3(0.034, -0.046, -0.030) * lift
		rotation += Vector3(-0.029, 0.051, -0.104) * lift
	elif _shown == Motion.TRIDENT:
		# Seat the long magazine with a second upward tap.
		var tap := smoothstep(0.60, 0.635, t) * (1.0 - smoothstep(0.635, 0.67, t))
		position += Vector3(0.011, -0.027, -0.026) * lift + Vector3.UP * 0.017 * tap
		rotation.z += 0.15 * lift
	elif _shown == Motion.FANG:
		# Roll the tall peep sight clear of the support hand.
		position += Vector3(0.027, -0.009, -0.076) * lift
		rotation += Vector3(-0.07, 0.12, -0.27) * lift + Vector3(0.08, 0, 0.21) * rack
	elif _shown == Motion.WHISPER:
		position += Vector3(-0.022, -0.018, -0.014) * lift
		rotation += Vector3(0.035, -0.14, 0.25) * lift - Vector3(0.0, 0.0, 0.19) * seat
	position += Vector3(0.009, 0.015, -0.009) * seat + Vector3(0.012, -0.012, 0.031) * rack
	rotation += Vector3(0.063, 0.345, -0.62) * lift
	rotation += Vector3(-0.072, -0.091, -0.115) * twirl + Vector3(0.042, 0, 0.063) * seat
	rotation += Vector3(-0.039, 0.062, 0.092) * rack
	var anchor: Vector3 = MAG_GRIPS[index]
	var home := HAND_STOP + Vector3.LEFT * (0.008 if _shown == 2 else 0.0)
	if _shown == Ballistics.PISTOL:
		home = PISTOL_GRIP
	var target := anchor
	var tilt := Vector3(0.93, 0.025, 0.08)
	if _shown == Ballistics.RIVET:
		tilt = Vector3(0.47, 0.10, -0.15)
	if _shown == 2:
		# Raise a paired charge under the twin feed, then close the pump.
		var gather := smoothstep(0.18, 0.31, t)
		var present := smoothstep(0.32, 0.53, t)
		var feed := smoothstep(0.53, 0.60, t)
		var batch := Vector3(-0.13, -0.37, 0.095) * gather * (1.0 - present)
		batch += Vector3(0, -0.05, 0.061) * (1.0 - feed)
		var single := rounds == Ballistics.capacity(_shown) - 1
		for i in 2:
			var shell := _loading[i]
			shell.visible = (i == 0 or not single) and t >= 0.30 and t < 0.60
			shell.rotation.x = PI * 0.5
			shell.position = anchor + batch + Vector3(0.0 if single else (i - 0.5) * 0.029, 0.041, 0)
		target += batch
		tilt = Vector3(0.52, -0.08, 0.075)
	elif t >= 0.18 and t < 0.60:
		var spent := departing_cell(_shown, t, retained)
		var fresh := arriving_cell(_shown, t)
		_magazine.visible = t < (0.35 if retained else 0.455)
		_magazine.transform = spent
		_spare.visible = t >= 0.35
		_spare.transform = fresh
		if t < 0.285 or (retained and t < 0.35):
			target = spent * anchor
		elif t < 0.35:
			target = (spent * anchor).lerp(fresh * anchor, smoothstep(0.285, 0.35, t))
		else:
			target = fresh * anchor
	else:
		_magazine.show()
		_magazine.transform = Transform3D.IDENTITY
		_spare.hide()
	var reach := smoothstep(0.035, 0.18, t)
	# With a chambered round the hand seats the fresh magazine and returns
	# directly to the fore-end. Only the empty path visits the handle.
	var latch := 0.0 if retained else smoothstep(0.61, 0.725, t)
	var back := smoothstep(0.65, 0.92, t) if retained else smoothstep(0.85, 0.978, t)
	_bolt.position.z = BOLT_TRAVEL[index] * rack
	var handle: Vector3 = (home if _shown == 2 else BOLT_GRIPS[index]) + Vector3.BACK * _bolt.position.z
	if _shown == Motion.FANG:
		_bolt.rotation.z = -0.26 * rack
		handle = _bolt.transform * BOLT_GRIPS[index]
	var grip := home.lerp(target, reach).lerp(handle, latch).lerp(home, back)
	# The wrist arcs clear of the receiver between points of contact.
	grip += Vector3(-0.052, -0.042, 0) * sin(PI * reach)
	grip += Vector3(-0.079, -0.013, 0) * (sin(PI * latch) + sin(PI * back))
	var action := Vector3.ZERO if _shown == 2 else Vector3(0.82, -0.04, 0.16)
	if _shown == Ballistics.PISTOL:
		action = Vector3(0.96, -0.05, 0.68)
	var rest := PISTOL_WRIST if _shown == Ballistics.PISTOL else Vector3.ZERO
	var angles := rest.lerp(tilt, reach).lerp(action, latch).lerp(rest, back)
	if _shown >= Extra.FIRST:
		_load_hand(grip, angles, lift)
	else:
		_support.transform = _pivot(HAND_STOP, grip, angles)

func _load_hand(grip: Vector3, angles: Vector3, lift: float) -> void:
	# Swing the forearm about the contact, independently of the weapon roll.
	# Otherwise the sleeve crosses the camera when breaking open the barrels.
	var wrist := Basis.from_euler(angles)
	var current := (basis * wrist * (ELBOW - HAND_STOP)).normalized()
	var target := (Vector3(-0.255, -0.52, 0.145) - transform * grip).normalized()
	var swing := Quaternion.IDENTITY.slerp(Quaternion(current, target), smoothstep(0.0, 0.37, lift))
	var facing := basis.transposed() * Basis(swing) * basis * wrist
	_support.transform = Transform3D(facing, grip - facing * HAND_STOP)

func _eject_brass(seconds: float, velocity: Vector3) -> void:
	var spent := _brass[_round]
	_round = (_round + 1) % _brass.size()
	spent.born = seconds + 0.019
	var heavy := _shown == Ballistics.RIVET
	spent.size = Vector3(1.23, 1.23, 2.0) if heavy else Vector3.ONE
	var port := Vector3(0.062, 0.005, -0.145) if heavy else Vector3(0.028, 0.025, -0.042)
	var direction := 1.0
	if _shown == Motion.TWIN:
		direction = _motion.side
		port = Vector3(direction * (Extra.TWIN_SPREAD + 0.031), 0.022, -0.025)
	elif _shown in [Motion.FANG, Motion.TRIDENT, Motion.WHISPER]:
		port = Vector3(0.040, 0.018, -0.014)
	spent.port = global_transform.translated_local(port)
	var variation := _round % (3 if heavy else 2)
	spent.flight = velocity + global_basis * Vector3(1.41 * direction, 1.08 + 0.16 * variation, -0.27)

func _fly_brass(spent: Brass, seconds: float) -> void:
	var t := seconds - spent.born
	if t < 0.0:
		if t < -0.020:
			spent.born = -1.0 # New match clock.
		spent.hide()
		return
	var point := spent.port.origin + spent.flight * t + Vector3.DOWN * (4.905 * t * t)
	if t > 0.39 or get_parent_node_3d().to_local(point).z > -0.20:
		spent.hide()
		spent.born = -1.0
		return
	var spin := Basis.from_euler(Vector3(32.0 * t, -28.0 * t, 14.0 * t))
	spent.global_transform = Transform3D((spent.port.basis * spin).scaled_local(spent.size), point)
	spent.show()

func _eject_cases(seconds: float, velocity: Vector3) -> void:
	# Two pooled meshes fly independently of the camera as the fore-end cycles.
	var age := seconds - _eject_at
	if age < -0.18 or age > 0.48:
		_eject_at = -1.0
		for spent in _cases:
			spent.visible = false
		return
	if age < 0:
		return
	if not _ejecting:
		_port = global_transform
		_carry = velocity
		_ejecting = true
	for i in _cases.size():
		var spent := _cases[i]
		var t := age - 0.025 * i
		spent.visible = t >= 0.0
		if not spent.visible:
			continue
		var eject := Vector3(1.34 + 0.24 * i, 1.53 + 0.54 * i, -0.22 + 0.41 * i)
		var point := _port * (Vector3(0.06, 0.024, -0.074) + t * eject)
		point += _carry * t
		point.y -= 4.905 * t * t
		# Discard a case overtaken by the player before it can fill the lens.
		if get_parent_node_3d().to_local(point).z > -0.21:
			spent.visible = false
			continue
		var spin := Basis.from_euler(Vector3(t * (36.0 - i * 19.0), -t * 21.0 + i, 1.2 + t * 11.0))
		spent.global_transform = Transform3D(_port.basis * spin, point)

func _flash(power: float, twin: bool, seconds: float, aim: float) -> void:
	var flare := power * Motion.flash(_shown)
	if flare == 0.0 and _light == 0.0:
		return
	_light = flare
	_steel.set_shader_parameter("flare", flare)
	_fabric.set_shader_parameter("flare", flare)
	for i in _bursts.size():
		var jet := _bursts[i]
		jet.visible = flare > 0.0 and power > 0.60 and (i != 0) == twin
		if jet.visible:
			jet.rotation.z = seconds * 27.1 + i * 0.7
			var size := (0.21 + power * 0.64) * (0.83 if twin else 1.0)
			if _shown == Ballistics.PISTOL:
				size *= 0.56
			elif _shown == Ballistics.RIVET:
				size *= 1.22
			else:
				size *= Motion.flame_size(_shown)
			jet.scale = Vector3.ONE * size * lerpf(1.0, 0.65, aim)

func _casing_mesh(pistol := false) -> ArrayMesh:
	# Hollow lacquered case, brass rim and darkened primer.
	var rings := [Vector2(0, -0.033), Vector2(0.011, -0.033), Vector2(0.012, -0.031),
		Vector2(0.012, 0.019), Vector2(0.013, 0.020), Vector2(0.013, 0.031),
		Vector2(0.014, 0.031), Vector2(0.014, 0.034), Vector2(0.005, 0.034), Vector2(0, 0.034)]
	var paint := ["311919", "bc4720", "db4717", "a24f14", "edab50", "fbd88c", "be7c2d", "d59839", "5a4122"]
	if pistol:
		for i in rings.size():
			rings[i] *= Vector2(0.51, 0.41)
		paint = ["503623", "e8ac4c", "e7ad4a", "bf7e35", "ffd780", "ebae60", "bd7938", "ffd780", "815536"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in range(rings.size() - 1):
		st.set_color(Color(paint[r]).srgb_to_linear())
		for j in 10:
			var a := Vector2.from_angle(j * TAU / 10.0)
			var b := Vector2.from_angle((j + 1) * TAU / 10.0)
			var near: Vector2 = rings[r]
			var far: Vector2 = rings[r + 1]
			var v0 := Vector3(a.x * near.x, a.y * near.x, near.y)
			var v1 := Vector3(a.x * far.x, a.y * far.x, far.y)
			var v2 := Vector3(b.x * near.x, b.y * near.x, near.y)
			var v3 := Vector3(b.x * far.x, b.y * far.x, far.y)
			if near.x > 0.0:
				st.add_vertex(v0)
				st.add_vertex(v1)
				st.add_vertex(v2)
			if far.x > 0.0:
				st.add_vertex(v2)
				st.add_vertex(v1)
				st.add_vertex(v3)
	st.generate_normals()
	return st.commit()
