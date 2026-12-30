extends Node3D
## Presentation of a remote player. Collision, damage and spawn state stay on
## the server. RemoteMotion handles the three-tick interpolation delay.
const Flash = preload("res://logic/muzzle.gd")
const Distant = preload("res://logic/operator_lod.gd")
const LowOperator = preload("res://logic/low_operator.gd")
const Grip = Distant.Grip
const RemoteMotion = preload("res://logic/remote_motion.gd")
const Equipment = preload("res://logic/view_weapon.gd")
const Extra = Equipment.Extra
const Motion = Equipment.Motion
const BladeRig = preload("res://logic/blade_rig.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
const Options = preload("res://logic/arena_options.gd")
const Falling = preload("res://logic/fall_physics.gd")
# Distance in metres. Only the rendered rig, its contact patch and extra
# muzzle lighting change. Team markers and flash preferences apply to both rigs.
const COMPACT_AT := [12.0, 18.5, 21.0]
const FULL_AT := [8.0, 14.5, 16.0]
const SHADOW_RANGE := [7.0, 14.0, 21.0]
const LIGHT_RANGE := [0.0, 6.0, 12.0]
const FALL_TIME := 0.48
const BODY_LIFETIME := [0.0, 1.0, 1.45]
const ACTORS := [preload("res://art/units/tide.glb"), preload("res://art/units/ember.glb")]
static var GUNS := Equipment.GUNS
const ARMOUR := preload("res://shaders/operator.gdshader")
const CONTACT := preload("res://shaders/contact.gdshader")
const COLOURS := [Color("ff474b"), Color("ffdb39")]
static var _badges: Dictionary = {}
static var _flare: Mesh
static var _contact_plane: PlaneMesh

class Leg:
	var thigh: Node3D
	var shin: Node3D
	var boot: MeshInstance3D
	var side: float
	var upper_dir: Vector3
	var lower_dir: Vector3
	var upper_length: float
	var lower_length: float
	var articulated := false

	func _init(unit: Node3D, s: float) -> void:
		side = s
		thigh = unit.find_child("*_L_Thigh" if side < 0 else "*_R_Thigh", true, false)
		shin = thigh.get_child(0)
		boot = shin.get_child(0)
		upper_length = shin.position.length()
		lower_length = boot.position.length()
		upper_dir = shin.position.normalized()
		lower_dir = boot.position.normalized()

	func solve(target: Vector3, toe: float) -> void:
		# Two-bone leg IK. All vectors are in the pelvis' reference space.
		var reach := target - thigh.position
		var forward := reach.normalized()
		var pole := Vector3(side * 0.22, 0, -1).slide(forward).normalized()
		var a := upper_length
		var b := lower_length
		var d := clampf(reach.length(), 0.035, a + b - 0.001)
		var along := (a*a - b*b + d*d) / (2.0*d)
		var knee := forward * along + pole * sqrt(maxf(0, a*a - along*along))
		var top := Basis(Quaternion(upper_dir, knee.normalized()))
		var bottom := Basis(Quaternion(lower_dir, (forward*d - knee).normalized()))
		thigh.basis = top
		shin.basis = top.transposed() * bottom
		if articulated:
			boot.basis = bottom.transposed() * Basis(Vector3.UP, -side * 0.09) * Basis(Vector3.RIGHT, toe)

var slot := -1
var team := -1
var life := -1
var weapon := Ballistics.PISTOL
var alive := false
var heavy := false
var wounded := false
var plates: MeshInstance3D
var _unit: Node3D
var _hips: Node3D
var _spine_home: Vector3
var _spine: Node3D
var _arm: MeshInstance3D
var _blade_rig: BladeRig
var _cut := Equipment.Blade.new()
var _rifle_arms: Mesh
var _loader: ArrayMesh
var _rack_home: Vector3
var _head: Node3D
var _rack: Node3D
var _guns: Array[Node3D] = []
var _legs: Array[Leg] = []
var _pump: Node3D
var _magazine: Node3D
var _bolt: Node3D
var _pulse_frame: MeshInstance3D
var _pulse_original: Mesh
var _reload_ticks := 0.0
var _retained := false
var _shadow: MeshInstance3D
var _marker: Sprite3D
var _badge := -1
var _flash: MeshInstance3D
var _light: OmniLight3D
var _paint := ShaderMaterial.new()
var _steel := ShaderMaterial.new()
var _shade := ShaderMaterial.new()
var _probe := PhysicsRayQueryParameters3D.new()
var _remote := RemoteMotion.new()
var _action_pose := Motion.new()
var _time := 0.0
var _phase := 0.0
var _motion := 0.0
var _duck := 0.0
var _air := 0.0
var _stance := Vector3.FORWARD
var _shot := 0.0
var _wound := 0.0
var _swap := 0.0
var _fall := 0.0
var _dead_time := 0.0
var _retired := false
var _dynamics: Falling
var _since_fire := 1.0
var _shadow_age := 1.0
var _distance := 0.0
var _optical_scale := 1.0
var _compact := false
var _pose_rig: Array[Transform3D] = []
var _held: MeshInstance3D
var _low := false
var _in_view := true
var _pose_age := 0.0
var _pose_offset := 0.0
var _last_wound := 0.0
var _last_flash := 0.0
var soft_flash := false:
	set(value):
		soft_flash = value
		if value and _flash:
			_show_flash(0.0)
var _quality_changed := false
var quality := Options.Quality.HIGH:
	set(value):
		if value != quality:
			quality = value
			_quality_changed = true
			_shadow_age = 1.0
			if _light:
				_light.visible = _flash.visible and _distance < LIGHT_RANGE[quality]
			if life >= 0 and not alive and _dead_time >= BODY_LIFETIME[quality]:
				_retire()

static func prepare_teams() -> void:
	# Do this before the connection timer starts, outside the packet loop.
	for suit: PackedScene in ACTORS:
		Distant.rig(suit, GUNS)

func _ready() -> void:
	_paint.shader = ARMOUR
	_steel.shader = ARMOUR
	_shade.shader = CONTACT
	_probe.collision_mask = 1
	_shadow = MeshInstance3D.new()
	_shadow.name = "GroundContact"
	if not _contact_plane:
		_contact_plane = PlaneMesh.new()
		_contact_plane.size = Vector2(1.25, 0.92)
	_shadow.mesh = _contact_plane
	_shadow.material_override = _shade
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow)
	clear()

func _skin(node: Node3D, material: ShaderMaterial) -> void:
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if not mesh.mesh:
			continue
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.material_override = material
		# Keep visors legible after weapon and body details are sub-pixel.
		if team >= 0:
			mesh.lod_bias = LowOperator.ARMOUR_BIAS if material == _paint else 0.15
			if mesh.name.ends_with("_Head") or mesh.name in [&"DartBolt", &"RivetFrame"]:
				mesh.lod_bias = LowOperator.VISOR_BIAS

func _update_detail(force := false) -> bool:
	var camera := get_viewport().get_camera_3d()
	_distance = 0.0
	_optical_scale = 1.0
	_in_view = true
	if camera:
		var offset := camera.global_position - global_position - Vector3.UP * 0.9
		_distance = offset.length()
		# Keep the current rig through the zoom. Only prioritise animation in
		# the lens and offset the apparent growth of friendly nameplates.
		if camera.fov < Runner.HIP_FOV:
			_optical_scale = tan(deg_to_rad(camera.fov * 0.5)) / Runner.HIP_TAN
		var cone := 0.96 if _optical_scale < 0.38 else 0.39
		_in_view = offset.dot(camera.global_basis.z) + 1.5 >= cone * _distance
	# Separate thresholds keep a firefight near the boundary from rebuilding
	# both rigs on every step. Each player owns exactly one at a time.
	var far: bool = _distance >= (FULL_AT[quality] if _compact and not _quality_changed else COMPACT_AT[quality])
	_quality_changed = false
	var packed := quality == Options.Quality.LOW
	if not force and far == _compact and packed == _low:
		return false
	var suit := 1 - team if team >= 0 else slot % 2
	var prefab := Distant.rig(ACTORS[suit], GUNS) if far else null
	if not force and not prefab and not _compact and packed == _low:
		return false
	_equip(suit, prefab)
	return true

func _equip(suit: int, prefab: PackedScene) -> void:
	if _unit:
		remove_child(_unit)
		_unit.queue_free()
		_guns.clear()
		_legs.clear()
	# Ember's split goggles for red, Tide's broad visor for yellow.
	_blade_rig = null
	_compact = prefab != null
	_low = quality == Options.Quality.LOW
	var source: PackedScene = prefab if _compact else ACTORS[suit]
	var mobile := LowOperator.rig(source) if _low else null
	_unit = (mobile if mobile else source).instantiate()
	_unit.name = "Tide" if suit == 0 else "Ember"
	_paint.shader = LowOperator.PAINT if mobile else ARMOUR
	_pose_rig.resize(LowOperator.JOINT_COUNT if mobile else 0)
	if mobile:
		_pose_rig[5] = Transform3D.IDENTITY
	_last_wound = -1.0
	_paint.set_shader_parameter("team", team)
	_skin(_unit, _paint)
	add_child(_unit)
	_hips = _unit.find_child("*_Hips", true, false)
	_spine = _unit.find_child("*_Spine", true, false)
	_spine_home = _spine.position
	plates = null
	if heavy:
		plates = preload("res://logic/heavy_plates.gd").mount(_spine)
	_head = _unit.find_child("*_Head", true, false)
	_arm = _unit.find_child("*_Aim", true, false)
	_rack = _unit.find_child("*_Rack", true, false)
	_held = _rack.get_node(^"Held") if mobile and _compact else null
	_rifle_arms = _arm.mesh
	_loader = Distant.rivet_arms(_rifle_arms) if not _compact else null
	_rack_home = _rack.position
	for leg_side in [-1.0, 1.0]:
		var leg := Leg.new(_unit, leg_side)
		leg.articulated = not _compact
		_legs.append(leg)
	_magazine = null
	_bolt = null
	_pulse_frame = null
	_pulse_original = null
	_guns.resize(GUNS.size())
	_pump = null
	if _compact and not _held:
		for i in GUNS.size():
			_guns[i] = _rack.get_node("Weapon%d" % (i + 1))
	_flash = MeshInstance3D.new()
	_flash.name = "Flash"
	if not _flare:
		_flare = Flash.crown()
		var bright := StandardMaterial3D.new()
		bright.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bright.vertex_color_use_as_albedo = true
		bright.cull_mode = BaseMaterial3D.CULL_DISABLED
		_flare.surface_set_material(0, bright)
	_flash.mesh = _flare
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rack.add_child(_flash)
	_flash.hide()
	_last_flash = -1.0
	_light = null
	if not _compact:
		_light = OmniLight3D.new()
		_light.light_color = Color("ffa037")
		_light.omni_range = 4.0
		_rack.add_child(_light)
		_light.hide()
	_show_weapon(weapon, false)

func _mount(index: int) -> void:
	var gun: Node3D = GUNS[index].instantiate()
	_skin(gun, _steel)
	_rack.add_child(gun)
	_guns[index] = gun
	if index == 1:
		_pump = gun.find_child("Pump", true, false)

func _show_weapon(id: int, reset := true) -> void:
	weapon = id
	if reset:
		_cut.clear()
	_rack.basis = Basis.IDENTITY
	var index := weapon - 1
	if _held:
		_guns.fill(null)
		_guns[index] = _held
		_held.mesh = _held.get_meta(&"weapons")[index]
	elif not _guns[index]:
		_mount(index)
	var pistol := id == Ballistics.PISTOL or Motion.pistol_grip(id)
	_rack.position = _rack_home + (Distant.PISTOL_OFFSET if pistol else Vector3.ZERO)
	if id == Motion.TWIN:
		_rack.position += Extra.TWIN_RACK
	if reset and id >= Extra.FIRST:
		_since_fire = 1.0
		_shot = 0.0
	_action_pose.mount(id, null if _compact else _guns[index], reset)
	for i in _guns.size():
		if _guns[i]:
			_guns[i].visible = i == index
	_flash.position = Equipment.MUZZLES[index]
	if _light:
		_light.position = _flash.position + Vector3.FORWARD * 0.055
	if not _compact:
		_arm.mesh = Distant.pistol_arms(_rifle_arms) if pistol else _rifle_arms
		if id == Motion.BLADE:
			if not _blade_rig:
				_blade_rig = BladeRig.new(_arm, _rack, _unit.name)
			_arm.mesh = null
			_blade_rig.pose(_rack, _cut.offset(_since_fire))
		if _blade_rig:
			_blade_rig.show_parts(id == Motion.BLADE)
		if id == Motion.TWIN:
			_arm.mesh = Extra.twin_arms(_rifle_arms)
		if id >= Extra.FIRST:
			_magazine = _action_pose.magazine
			_bolt = _action_pose.bolt
		else:
			_magazine = _guns[index].find_child("*Magazine", true, false)
			_bolt = _guns[index].find_child("*Bolt", true, false)

static func _badge_texture(side: int, bot: bool) -> Texture2D:
	# One small texture per badge. Both use a downward chevron, with an
	# additional white diamond on human teammates. The outline survives sand.
	var key := side * 2 + int(bot)
	if _badges.has(key):
		return _badges[key]
	var icon := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var outline := Color("121827")
	for row in 64:
		for col in 64:
			var x := absf(col - 31.5)
			var y := row + x * 0.71
			var diamond := x + absf(row - 15.5)
			if not bot and diamond <= 14.0:
				icon.set_pixel(col, row, Color.WHITE if diamond <= 9.0 else outline)
			elif x < 30 and y >= 35 and y < 61:
				var inner := x < 25 and y >= 40 and y < 55
				icon.set_pixel(col, row, COLOURS[side] if inner else outline)
	icon.generate_mipmaps()
	_badges[key] = ImageTexture.create_from_image(icon)
	return _badges[key]

func _identify(local_team: int, bot: bool) -> void:
	if not alive or team < 0 or team != local_team:
		if _marker:
			_marker.hide()
		return
	if not _marker:
		_marker = Sprite3D.new()
		_marker.name = "Ally"
		_marker.pixel_size = 1.0 / 64.0
		_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_marker.no_depth_test = false
		_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_marker)
	if _badge != team * 2 + int(bot):
		_badge = team * 2 + int(bot)
		_marker.texture = _badge_texture(team, bot)
	_marker.show()

# A replay rig has no remote peer, physics body or live interpolation.
# Never reuse the eliminated actor, which still belongs to the match.
func begin_recording(who: int, side: int, gun: int) -> void:
	set_process(false)
	var rebuild := not _unit or team != side or slot != who
	slot = who
	team = side
	alive = true
	_retired = false
	soft_flash = true
	_fall = 0.0
	_motion = 0.0
	_phase = 0.0
	_shot = 0.0
	_cut.clear()
	_since_fire = 1.0
	if rebuild:
		weapon = gun
		_equip(1 - team if team >= 0 else slot % 2, null)
	elif weapon != gun:
		_show_weapon(gun)
	_unit.show()
	show()

func clear() -> void:
	_remote.clear()
	life = -1
	alive = false
	_retire()

func _retire() -> void:
	# Keep the last life and server tick until a real respawn. Eliminated
	# players can remain in the roster for the rest of the round.
	_retired = true
	_release_fall()
	_fall = 1.0
	hide()
	set_process(false)
	# A spectator can release a hidden target after its death and show the
	# parent node again. Never let the model or any of its effects reappear.
	if _unit:
		_unit.hide()
		_flash.hide()
	if _light:
		_light.hide()
	if _shadow:
		_shadow.hide()
	if _marker:
		_marker.hide()

func sync(state: Dictionary, local_team: int = -1, collision_mask := 1) -> void:
	var side := int(state.get("team", -1))
	var changed: bool = slot != state.slot or team != side
	var fresh: bool = changed or life != state.life
	if not _remote.push(state, fresh):
		return
	if not fresh and _retired and state.hp <= 0:
		return
	_probe.collision_mask = collision_mask
	if not alive and state.hp > 0:
		fresh = true
	if _remote.snapped:
		slot = state.slot
		team = side
		position = state.position
		if fresh:
			weapon = state.weapon
		_update_detail(changed)
		_pose_age = 0.0
		_pose_offset = slot * 0.0113
	if fresh:
		_release_fall()
		life = state.life
		_shot = 0.0
		_swap = 0.0
		_fall = 0.0
		_dead_time = 0.0
		_retired = false
		_wound = 0.0
		_since_fire = 1
		visible = true
		_unit.visible = true
		set_process(true)
	if fresh or weapon != state.weapon:
		_show_weapon(state.weapon)
		_swap = 0.0 if fresh else 1.0
	alive = state.hp > 0
	if not alive and (fresh or quality == Options.Quality.LOW):
		# Do not replay old deaths when joining or reconnecting.
		_retire()
		return
	if weapon >= Extra.FIRST:
		_action_pose.supply(state.get("ammo", -1))
	_reload_ticks = state.get("reload_ticks", 0) if alive else 0
	# Compact bot frames omit the remaining ammo. Keep the full animation
	# for them without adding another field to the network snapshot.
	_retained = _reload_ticks > 0 and state.get("ammo", -1) > 0
	wounded = alive and state.get("wounded", false)
	if heavy != state.get("heavy", false):
		heavy = not heavy
		if heavy and not plates:
			plates = preload("res://logic/heavy_plates.gd").mount(_spine)
		if plates:
			plates.visible = heavy
	_identify(local_team, state.get("bot", false))
	if _remote.snapped:
		_duck = float(state.crouched)
		_air = 0.0 if state.grounded else 1.0
		_motion = 0.0
		_shadow_age = 1
		_pose(state.velocity, state.yaw, state.pitch, 0.0)

func peek_shift() -> Vector3:
	return Runner.Peek.offset(_remote.yaw, _remote.peek)

func is_crouched() -> bool:
	return _duck >= 0.5

func fire(rounds_before := -1) -> void:
	if alive:
		if weapon == Motion.BLADE:
			_cut.strike(_since_fire)
		_since_fire = 0
		_shot = 1.0
		if weapon >= Extra.FIRST:
			_action_pose.fire(rounds_before)
			_flash.position = _action_pose.muzzle()
			if _light:
				_light.position = _flash.position + Vector3.FORWARD * 0.055

func hit() -> void:
	_wound = 1.0

func _release_fall() -> void:
	if _dynamics:
		_dynamics = null
		if is_in_group(Falling.GROUP):
			remove_from_group(Falling.GROUP)

func _body_motion(delta: float) -> void:
	if _dead_time == 0.0 and quality == Options.Quality.HIGH and delta <= 0.2:
		var floor_y := Falling.claim(self, _unit, _probe.collision_mask)
		if is_finite(floor_y):
			_dynamics = Falling.new(_hips.position, _unit.global_basis.inverse() * _remote.velocity, floor_y)
	if not _dynamics:
		return
	if quality == Options.Quality.HIGH and is_in_group(Falling.GROUP):
		_dynamics.advance(delta)
	else:
		# A closer fall replaced us or the user lowered the quality.
		_dynamics.weight = maxf(0, _dynamics.weight - 8.0 * delta)
		if _dynamics.weight <= 0:
			_release_fall()

func _process(delta: float) -> void:
	if life < 0 or _retired or delta <= 0.0:
		return
	if not alive:
		if _dead_time + delta >= BODY_LIFETIME[quality]:
			_retire()
			return
		_body_motion(delta)
		_dead_time += delta
		_fall = minf(1.0, _dead_time / FALL_TIME)
	# A resumed render loop may report the whole suspension in one frame.
	# The next server sample handles any real discontinuity in the match.
	if delta > 0.2:
		return
	_time += delta
	_remote.advance(delta)
	position = _remote.position
	_duck = move_toward(_duck, float(_remote.crouched), 6.0 * delta)
	_air = move_toward(_air, 0.0 if _remote.grounded else 1.0, 6.8 * delta)
	_shadow_age += delta
	_since_fire += delta
	_reload_ticks = maxf(0.0, _reload_ticks - delta * RemoteMotion.HZ)
	_shot = maxf(0, _shot - delta * 6.3)
	_wound = maxf(0, _wound - delta * 6.6)
	_swap = maxf(0, _swap - delta * 5.3)
	# Interpolation above runs every frame even off-camera. Pose work is
	# staggered by slot, and a camera turn or shot wakes the rig immediately.
	var was_in_view := _in_view
	var rebuilt := _update_detail()
	_pose_age += delta
	var interval := 0.0
	if not _in_view:
		interval = 0.12
	elif _optical_scale < 0.38:
		interval = 0.028 if _distance >= 32.0 else 0.0
	elif _compact:
		interval = 0.065 if _distance >= 45 else 0.045
	elif _distance >= 10.0:
		interval = 0.028
	if interval > delta and not rebuilt and was_in_view == _in_view and _shot < 0.62 \
			and _last_flash <= 0 and fmod(_time + _pose_offset, interval) >= delta:
		_update_marker()
		return
	_pose(_remote.velocity, _remote.yaw, _remote.pitch, _pose_age)
	_pose_age = 0.0
	_floor()

func _update_marker() -> void:
	# Crouch and zoom must move badges at the same rate on all profiles,
	# including frames where the lower-detail rig skips its animation.
	if _marker and _marker.visible:
		var size := clampf(0.030 * _distance, 0.13, 0.84) * _optical_scale
		_marker.scale = Vector3.ONE * size
		_marker.position.y = 1.91 + size * 0.5 - 0.63 * _duck

func _pose(velocity: Vector3, yaw: float, pitch: float, dt: float) -> void:
	_update_marker()
	_unit.rotation = Vector3(0, -PI / 2 - yaw, 0)
	var planar := Vector3(velocity.x, 0, velocity.z)
	var speed := planar.length()
	var weight := clampf(speed / 5.6, 0.0, 1.0) * (1.0 - _air) if alive else 0.0
	_motion = move_toward(_motion, weight, 8.0 * dt)
	if speed > 0.2:
		var move := _unit.basis.transposed() * planar.normalized()
		_stance = _stance.lerp(move, minf(dt * 16.0, 1.0))
	_phase = fmod(_phase + dt * minf(23.0, 6.6 + speed * 1.84) * _motion, TAU)
	var cycle := sin(_phase)
	var step := cos(_phase)
	var lift := absf(step)
	var collapse := smoothstep(0.0, 1.0, _fall)
	if _dynamics:
		collapse = lerpf(collapse, _dynamics.collapse, _dynamics.weight)
	var breath := sin(_time*2.35) * 0.005 * (1.0 - _motion)
	var crouch := _duck * (1.0 - collapse)
	var lean := -0.45 * crouch - 0.14 * _motion
	if wounded:
		lean -= 0.2
		pitch = -0.95
	var recoil := 0.105 * _shot * smoothstep(0.012, 0.061, _since_fire) * Ballistics.recoil_strength(weapon)
	var reload := 0.0
	if _reload_ticks > 0 and weapon != Motion.BLADE:
		reload = 1.0 - _reload_ticks / Ballistics.reload_duration(weapon)
	var lift_weapon := Equipment.reload_lift(reload, _retained)
	var height := 0.889 + breath - 0.596*crouch - _motion*(0.012+0.062*lift)
	var hips := Vector3(0.018*_motion*cycle, lerpf(height, 0.172, collapse), 0.092*crouch)
	_hips.rotation = Vector3(collapse * PI * 0.5, 0, 0)
	if _dynamics:
		hips = hips.lerp(_dynamics.pelvis, _dynamics.weight)
		_hips.quaternion = _hips.quaternion.slerp(_dynamics.orientation, _dynamics.weight)
	_hips.position = hips
	# The camera and hit volumes extend from planted feet toward this shoulder.
	var distance := Runner.Peek.STEP * _remote.peek * (1.0 - collapse)
	var roll := -0.103 * _remote.peek * (1.0 - collapse)
	_spine.position = _spine_home + Vector3(distance * 0.31, (1.0 - cos(roll)) * 0.516, 0)
	_spine.rotation = Vector3(lean, 0.059*cycle*_motion, roll - 0.04*_motion*cycle)
	if not _compact:
		_head.rotation = Vector3(clampf(pitch*0.80 - lean - 0.23 * lift_weapon, -0.72, 0.81) * (1.0 - collapse), 0, -roll * 0.72)
	var aim := clampf(pitch, -1.08, 1.15) - lean + recoil - 0.40 * _swap
	aim *= 1.0 - collapse
	_arm.rotation = Vector3(aim - collapse * 1.09 - 0.32 * lift_weapon, -0.26 * collapse + 0.14 * lift_weapon,
			0.38 * collapse - 0.38 * lift_weapon)
	_arm.position.z = -0.026 + (0.021 if weapon == Ballistics.PISTOL else 0.047) * _shot + 0.063 * lift_weapon - 0.065 * collapse
	if weapon == Motion.BLADE:
		var change := _cut.offset(_since_fire)
		# The torso follows the shoulder a little. Keep the free fist up
		# and the eyes on target throughout the cut.
		var turn := -change.origin.x * 0.72
		_spine.rotation.y += turn
		if _compact:
			_arm.rotation.y += turn * 2.9
			_arm.rotation.z += change.basis.get_euler().z * 0.54
			_arm.position.z += change.origin.z * 0.57
		else:
			_head.rotation.y = -turn
			_blade_rig.pose(_rack, change)
	elif weapon == Motion.TWIN:
		_arm.rotation.z -= _action_pose.side * 0.049 * _shot
	elif weapon == Motion.HAMMER:
		_arm.position.z += 0.040 * _shot
	if lift_weapon > 0.0:
		match weapon:
			Motion.JUDGE:
				_arm.rotation.x += 0.66 * smoothstep(0.18, 0.28, reload) * (1.0 - smoothstep(0.30, 0.40, reload))
			Motion.DOUBLE:
				_arm.rotation.x += 0.40 * lift_weapon
			Motion.TWIN:
				_arm.rotation.z += (0.38 + sin(reload * TAU) * 0.38) * lift_weapon
			Motion.FANG, Motion.BOLT:
				_arm.rotation.z -= 0.19 * lift_weapon
			Motion.HAMMER:
				_arm.rotation.y += 0.28 * lift_weapon
	for leg in _legs:
		var q := cycle * leg.side
		var stride := q * (0.296 - 0.139*crouch) * _motion
		var swing := maxf(0, step * leg.side) * _motion
		var target := Vector3(leg.side*(0.139 + crouch*0.055), 0.102 + swing*0.193, leg.side*0.071)
		target += _stance * stride
		target.y += (0.16 + leg.side*0.07) * _air
		target.z += (leg.side*0.20 + 0.06) * _air
		var landing := target - hips
		landing = landing.lerp(Vector3(0.22*leg.side,-0.79,0.07),collapse)
		if _dynamics:
			var boot := _hips.basis * landing
			boot.y = maxf(boot.y, _dynamics.floor_height + 0.102 - hips.y)
			landing = _hips.basis.transposed() * boot
		leg.solve(landing, -swing*0.42 - 0.2*_air)
	if not _pose_rig.is_empty():
		_upload_pose()
	if _last_wound != _wound:
		_last_wound = _wound
		_paint.set_shader_parameter("impact", _wound)
		_steel.set_shader_parameter("impact", _wound)
	_show_flash(0.0 if soft_flash else smoothstep(0.63, 1.0, _shot) * Motion.flash(weapon))
	if not _compact:
		_action(reload)

func _upload_pose() -> void:
	# Joint order in LowOperator._assemble. Slot 5 is the pelvis itself
	# (identity). Unused entries are ignored by the compact rig.
	_pose_rig[0] = _spine.transform
	_pose_rig[1] = _legs[0].thigh.transform
	_pose_rig[2] = _pose_rig[1] * _legs[0].shin.transform
	_pose_rig[3] = _legs[1].thigh.transform
	_pose_rig[4] = _pose_rig[3] * _legs[1].shin.transform
	if not _compact:
		_pose_rig[6] = _pose_rig[0] * _head.transform
		_pose_rig[7] = _pose_rig[2] * _legs[0].boot.transform
		_pose_rig[8] = _pose_rig[4] * _legs[1].boot.transform
	_paint.set_shader_parameter(&"joints", _pose_rig)

func _show_flash(flash: float) -> void:
	if _last_flash != flash:
		_last_flash = flash
		_paint.set_shader_parameter("muzzle", flash)
		_steel.set_shader_parameter("muzzle", flash)
		_flash.visible = flash > 0.01
		if _light:
			_light.visible = _flash.visible and _distance < LIGHT_RANGE[quality]
	if flash > 0.01:
		_flash.rotation.z = _time * 26.0
		var size := 1.55 if weapon == 2 else 1.08
		if weapon == Ballistics.RIVET:
			size = 1.32
		elif weapon >= Extra.FIRST:
			size *= Motion.flame_size(weapon)
		_flash.scale = Vector3.ONE * (0.66 if weapon == Ballistics.PISTOL else size) * flash
		if _light:
			_light.light_energy = flash * 3.4

func _action(t: float) -> void:
	if weapon == Motion.BLADE:
		return
	if weapon >= Extra.FIRST and t <= 0.0:
		if _arm.mesh == _loader:
			_arm.mesh = Distant.pistol_arms(_rifle_arms) if weapon == Motion.JUDGE else _rifle_arms
		if _bolt and weapon == Motion.FANG:
			_bolt.rotation.z = 0.0
		if _magazine:
			_magazine.show()
			_magazine.transform = Transform3D.IDENTITY
		_action_pose.shoot(_since_fire)
		return
	if weapon == Motion.TWIN or Motion.CONTACTS.has(weapon):
		_action_pose.load_pose(t, true)
		if weapon != Motion.TWIN:
			_follow_load(t)
		return
	if weapon == 2:
		_pump.position.z = Equipment.BOLT_TRAVEL[1] * Equipment.pull(t, _retained) if t > 0 \
				else 0.122 * maxf(0.0, 1.0 - absf(_since_fire - 0.34) * 6.8)
		return
	if weapon == 1:
		if not _magazine and t > 0:
			_pulse_frame = _guns[0].find_child("PulseFrame", true, false)
			_pulse_original = _pulse_frame.mesh
			Equipment.split_pulse(_guns[0])
			_show_weapon(1)
		if t <= 0:
			# Restore the single imported surface and automatic LOD between reloads.
			if _pulse_frame and _pulse_frame.mesh != _pulse_original:
				_pulse_frame.mesh = _pulse_original
				_magazine.hide()
				_bolt.hide()
			return
		if _pulse_frame.mesh == _pulse_original:
			_pulse_frame.mesh = Equipment._pulse_parts[0]
			_bolt.show()
	if not _magazine:
		return
	_bolt.position.z = Equipment.BOLT_TRAVEL[weapon - 1] * Equipment.pull(t, _retained)
	if weapon == Ballistics.PISTOL:
		_bolt.position.z = maxf(_bolt.position.z, Equipment.slide_travel(_since_fire))
	elif weapon == Ballistics.RIVET:
		_bolt.position.z = maxf(_bolt.position.z, Equipment.rivet_travel(_since_fire))
		_load_box(t)
	elif weapon in [Motion.TRIDENT, Motion.FANG, Motion.WHISPER]:
		if weapon == Motion.FANG:
			_bolt.rotation.z = -0.26 * Equipment.pull(t, _retained)
		_load_box(t)
	_magazine.visible = t < 0.32 or t > 0.41
	if t >= 0.18 and t < 0.35:
		_magazine.transform = Equipment.departing_cell(weapon, t, _retained)
	elif t >= 0.35 and t < 0.60:
		_magazine.transform = Equipment.arriving_cell(weapon, t)
	else:
		_magazine.transform = Transform3D.IDENTITY

func _follow_load(t: float) -> void:
	var keys: Array = Motion.CONTACTS[weapon]
	var b := 0
	while b < keys.size() and t > keys[b]:
		b += 1
	var start := 0.0 if b == 0 else float(keys[b - 1])
	var stop := 1.0 if b == keys.size() else float(keys[b])
	_blend_contacts(b - 1, b, smoothstep(start, stop, t))

func _load_box(t: float) -> void:
	if t <= 0.0 or t >= 0.978:
		if _arm.mesh != _rifle_arms:
			_arm.mesh = _rifle_arms
		return
	# Same contact timing as the first-person hand and the replicated box.
	# A negative index is the neutral fore-end grip.
	var a := -1
	var b := Grip.SEATED
	var mix := smoothstep(0.035, 0.18, t)
	if _retained and t >= 0.60:
		a = Grip.SEATED
		b = -1
		mix = smoothstep(0.65, 0.92, t)
	elif t >= 0.86:
		a = Grip.HANDLE
		b = -1
		mix = smoothstep(0.86, 0.978, t)
	elif t >= 0.725:
		a = Grip.HANDLE
		b = Grip.PULLED
		mix = Equipment.pull(t)
	elif t >= 0.60:
		a = Grip.SEATED
		b = Grip.HANDLE
		mix = smoothstep(0.61, 0.725, t)
	elif t >= 0.54:
		a = Grip.INSERT
		b = Grip.SEATED
		mix = smoothstep(0.54, 0.60, t)
	elif t >= 0.35:
		a = Grip.FRESH
		b = Grip.INSERT
		mix = smoothstep(0.35, 0.54, t)
	elif t >= 0.285:
		a = Grip.RELEASED
		b = Grip.FRESH
		mix = smoothstep(0.285, 0.35, t)
	elif t >= 0.18:
		a = Grip.SEATED
		b = Grip.RELEASED
		mix = smoothstep(0.18, 0.285, t)
	_blend_contacts(a, b, mix)

func _blend_contacts(a: int, b: int, mix: float) -> void:
	_loader = Distant.loading_arms(_rifle_arms, weapon)
	if _arm.mesh != _loader:
		_arm.mesh = _loader
	for i in _arm.get_blend_shape_count():
		_arm.set_blend_shape_value(i, (1.0 - mix) if i == a else (mix if i == b else 0.0))

func _floor() -> void:
	if not _in_view or _distance >= SHADOW_RANGE[quality]:
		_shadow.hide()
		return
	if _shadow_age < (0.12 if _distance >= 12.0 else 0.034):
		return
	_shadow_age = 0
	var feet := global_position
	if _dynamics:
		feet = _unit.to_global(_dynamics.pelvis - Vector3.UP * Falling.HIP)
	_probe.from = feet + Vector3.UP * 0.48
	_probe.to = _probe.from - Vector3.UP * 2.65
	var hit_point := get_world_3d().direct_space_state.intersect_ray(_probe)
	_shadow.visible = not hit_point.is_empty() and hit_point.normal.y > 0.6
	if _shadow.visible:
		var normal: Vector3 = hit_point.normal
		_shadow.global_position = hit_point.position + normal * 0.013
		_shadow.basis = Basis(Quaternion(Vector3.UP, normal))
		if _dynamics:
			var axis := _unit.global_basis * (_dynamics.chest - _dynamics.pelvis)
			var spread := _dynamics.collapse * _dynamics.weight
			_shadow.basis *= Basis(Vector3.UP, atan2(axis.x, axis.z)) * Basis.from_scale(Vector3(1 - 0.2 * spread, 1, 1 + 1.3 * spread))
		_shade.set_shader_parameter("strength", clampf(1.05 - feet.distance_to(_shadow.global_position)*0.61, 0.13, 1.0))

func muzzle_position(rounds_before := -1) -> Vector3:
	if _rack and weapon in [Motion.TWIN, Motion.DOUBLE]:
		return _rack.to_global(_action_pose.muzzle(rounds_before, _since_fire > 0.055))
	return _flash.global_position if _flash else global_position
