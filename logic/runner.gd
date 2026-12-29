extends "res://logic/player.gd"
## Grounded movement for a mesh with real overpasses, stairs and drops.
## Coordinates use metres. Source dimensions were converted at 40 units/metre.
const Ballistics = preload("res://logic/ballistics.gd")
const RADIUS := 0.365
const STANDING := 1.78
const CROUCHED := 1.10
const EYE := 1.60
const LOW_EYE := 0.94
const STEP_HEIGHT := 0.455
# Keep the 1.22 m clearance over boxes with less time near the apex.
const GRAVITY := 32.0
const JUMP_SPEED := 8.84
const TAKEOFF_PUSH := 2.5
const WALK := 5.2
const RUN := 7.6
const DUCK := 2.45
var ballistics := Ballistics.new()
# Match inventory survives a respawn. A replacement controller always starts
# with a fresh wallet. Free roam uses the same guns with the whole rack open.
var credits := 0
var owned_mask := Ballistics.ALL_WEAPONS
var magazines := PackedInt32Array()
var reload_ticks := 0
const SWAP_TICKS := 14
var crouched := false
var _eye_height := EYE
var _rise_offset := 0.0
var _jump_buffer := 0.0
var _ground_grace := 0.0
var _standing_test := PhysicsShapeQueryParameters3D.new()
var _step_hit := KinematicCollision3D.new()
@onready var collider: CollisionShape3D = $Collider

func _init() -> void:
	magazines.resize(Ballistics.WEAPON_COUNT)
	magazines.fill(Ballistics.MAG_SIZE)

func _ready() -> void:
	motion_mode = MOTION_MODE_GROUNDED
	floor_snap_length = STEP_HEIGHT
	floor_max_angle = deg_to_rad(48)
	# Preserve tangential motion on narrow door frames, even at shallow input angles.
	wall_min_slide_angle = 0.0
	floor_constant_speed = true
	floor_stop_on_slope = true
	max_slides = 8
	var hull := CylinderShape3D.new()
	hull.radius = RADIUS
	collider.shape = hull
	var full := CylinderShape3D.new()
	full.radius = RADIUS
	full.height = STANDING - CROUCHED
	_standing_test.shape = full
	_standing_test.collision_mask = 1
	_set_low(false)
	camera.fov = 65
	camera.near = 0.028
	camera.far = 198
	light.omni_range = 6.3

func reset(spawn: Vector3) -> void:
	var equipped := weapon if has_weapon(weapon) else 1
	ballistics.reset()
	magazines.fill(Ballistics.MAG_SIZE)
	reload_ticks = 0
	_eye_height = EYE
	_rise_offset = 0
	_jump_buffer = 0
	_ground_grace = 0
	_set_low(false)
	super.reset(spawn)
	weapon = equipped
	ballistics.profile = weapon
	shotgun = true
	shells = 12

func reset_inventory(free_roam := false) -> void:
	credits = 0
	owned_mask = Ballistics.ALL_WEAPONS if free_roam else Ballistics.STARTER_MASK
	weapon = 1
	reload_ticks = 0

# Four 5-bit magazines, 6-bit trigger cooldown and a 4-bit ownership mask.
func gear() -> int:
	var packed := (owned_mask << 26) | (cooldown << 20)
	for i in Ballistics.WEAPON_COUNT:
		packed |= magazines[i] << (5 * i)
	return packed

func restore_gear(state: Dictionary) -> void:
	var packed: int = state.gear
	for i in Ballistics.WEAPON_COUNT:
		magazines[i] = (packed >> (5 * i)) & 31
	owned_mask = (packed >> 26) & 15
	cooldown = (packed >> 20) & 63
	weapon = state.weapon
	reload_ticks = state.reload_ticks
	credits = state.credits

func has_weapon(which: int) -> bool:
	return Ballistics.valid_weapon(which) and bool(owned_mask & (1 << (which - 1)))

func purchase(which: int) -> bool:
	if hp <= 0 or not Ballistics.valid_weapon(which) or has_weapon(which):
		return false
	var cost := Ballistics.price(which)
	if credits < cost:
		return false
	credits -= cost
	owned_mask |= 1 << (which - 1)
	return true

func ammo() -> int:
	return magazines[weapon - 1] if Ballistics.valid_weapon(weapon) and not magazines.is_empty() else 0

func can_fire() -> bool:
	return hp > 0 and cooldown == 0 and reload_ticks == 0 and ammo() > 0

func select(which: int, sound: Sound) -> void:
	if which == -1:
		which = weapon
		for i in Ballistics.WEAPON_COUNT:
			which = which % Ballistics.WEAPON_COUNT + 1
			if has_weapon(which):
				break
	if which == weapon or not has_weapon(which):
		return
	weapon = which
	reload_ticks = 0
	cooldown = maxi(cooldown, SWAP_TICKS)
	if sound:
		swap = 1.0
		ballistics.end_burst()
		ballistics.profile = weapon
		sound.play("switch")

func reload_progress() -> float:
	return 1.0 - float(reload_ticks) / Ballistics.reload_duration(weapon) if reload_ticks > 0 else 0.0

func _start_reload() -> void:
	reload_ticks = Ballistics.reload_duration(weapon)

func tick_reload(requested: bool, sound: Sound = null) -> void:
	if reload_ticks == 0:
		if ammo() == 0 or (requested and ammo() < Ballistics.MAG_SIZE):
			_start_reload()
		return
	reload_ticks -= 1
	if reload_ticks == 0:
		magazines[weapon - 1] = Ballistics.MAG_SIZE
	elif sound and not sound.muted:
		var total := Ballistics.reload_duration(weapon)
		var elapsed := total - reload_ticks
		if elapsed == roundi(total * 0.18):
			sound.play("release")
		elif elapsed == roundi(total * 0.60):
			sound.play("insert")
		elif elapsed == roundi(total * 0.80):
			sound.play("rack")
		elif elapsed == roundi(total * 0.86):
			sound.play("latch")

func _consume_round() -> void:
	magazines[weapon - 1] -= 1
	if ammo() == 0:
		_start_reload()

# Replay only the deterministic gun timers for commands still in flight.
# Restoring a snapshot must not play another shot or advance the movement.
func replay_equipment(which: int, reload_requested: bool, trigger: bool) -> void:
	cooldown = maxi(0, cooldown - 1)
	select(which, null)
	tick_reload(reload_requested)
	if trigger and can_fire():
		cooldown = Ballistics.cooldown_ticks(weapon)
		_consume_round()

func _set_low(low: bool) -> void:
	crouched = low
	var height := CROUCHED if low else STANDING
	collider.shape.height = height
	collider.position.y = height * 0.5

func _can_stand() -> bool:
	var middle := (STANDING + CROUCHED) * 0.5
	_standing_test.transform = global_transform.translated(Vector3.UP * middle)
	return get_world_3d().direct_space_state.intersect_shape(_standing_test, 1).is_empty()

func _step_rise(start: Transform3D, motion: Vector3) -> float:
	# A wall can be a step only if there's clearance overhead and a walkable
	# landing at the far end of this exact tick's horizontal movement.
	var up := Vector3.UP * STEP_HEIGHT
	var raised := start.translated(up)
	# Full-height walls are still blocked one step up. Reject them first.
	if test_move(raised, motion, null, safe_margin):
		return 0.0
	var hit := _step_hit
	if not test_move(start, motion, hit, safe_margin) or hit.get_normal().y > 0.66:
		return 0.0
	if test_move(start, up, null, safe_margin):
		return 0.0
	if not test_move(raised.translated(motion), -up, hit, safe_margin):
		return 0.0
	var rise := STEP_HEIGHT + hit.get_travel().y
	if rise < 0.012 or rise > STEP_HEIGHT or hit.get_normal().y < 0.66:
		return 0.0
	return rise

func run_tick(cmd: Command, delta: float, sound: Sound) -> void:
	yaw = wrapf(yaw + cmd.look.x, -PI, PI)
	pitch = clampf(pitch + cmd.look.y, -1.49, 1.49)
	sway = lerpf(sway, clampf(cmd.look.x * 175.0 + cmd.move.y * 3.0, -11.0, 11.0), 0.28)
	if cmd.crouch != crouched and (cmd.crouch or _can_stand()):
		_set_low(cmd.crouch)
	_eye_height = move_toward(_eye_height, LOW_EYE if crouched else EYE, delta * 5.1)
	_rise_offset = move_toward(_rise_offset, 0, delta * 4.1)
	_jump_buffer = 0.12 if cmd.jump else maxf(0, _jump_buffer - delta)
	var grounded := is_on_floor()
	_ground_grace = 0.075 if grounded else maxf(0, _ground_grace - delta)
	var jumping := _jump_buffer > 0.0 and _ground_grace > 0.0
	# Only a foot on the ground can push. Looking around in mid-air is free,
	# but neither turning nor reversing the stick redirects world velocity.
	if grounded:
		var face := facing()
		var wish := cmd.move.limit_length()
		var speed := DUCK if crouched else (RUN if cmd.sprint else WALK)
		var goal := (face * wish.x + Vector3(-face.z, 0, face.x) * wish.y) * speed
		var planar := Vector3(velocity.x, 0, velocity.z)
		var impulse := (50.0 if wish.is_zero_approx() else 46.0) * delta
		# A simultaneous stick and jump press should still push off from rest.
		if jumping and not wish.is_zero_approx() and planar.length() < TAKEOFF_PUSH:
			impulse = maxf(impulse, TAKEOFF_PUSH - planar.length())
		planar = planar.move_toward(goal, impulse)
		velocity.x = planar.x
		velocity.z = planar.z
	var from := position
	if jumping:
		_jump_buffer = 0
		_ground_grace = 0
		velocity.y = JUMP_SPEED
	elif grounded:
		velocity.y = 0
	# Midpoint integration gives the same arc when jumping or falling off a ledge.
	var half_step := 0.5 * GRAVITY * delta if jumping or not grounded else 0.0
	velocity.y -= half_step
	var start := global_transform
	var desired := velocity
	move_and_slide()
	if grounded and not jumping and is_on_wall() and not desired.is_zero_approx():
		# The normal sweep already tests every movement. Only a wall contact
		# warrants probing the original segment for headroom and a stair tread.
		# Retry from the raised start so a diagonal slide never moves twice.
		var rise := _step_rise(start, desired * delta)
		if rise > 0:
			var stepped := from
			stepped.y += rise
			position = stepped
			_rise_offset -= rise
			velocity = desired
			move_and_slide()
	if is_on_floor():
		if grounded and from.y - position.y > 0.08:
			_rise_offset += from.y - position.y
		velocity.y = 0
	else:
		velocity.y = maxf(-32.0, velocity.y - half_step)
	_rise_offset = clampf(_rise_offset, -0.5, 0.5)
	var moved := Vector2(position.x - from.x, position.z - from.z).length()
	steps.sample(delta, position, velocity, is_on_floor(), crouched, sound)
	finish_motion(cmd, sound, moved * 0.65 if is_on_floor() else 0.0)
	tick_reload(cmd.reload, sound)
	ballistics.profile = weapon
	ballistics.tick(delta, velocity, is_on_floor(), crouched)

func shot_directions() -> PackedVector3Array:
	return ballistics.directions(yaw, pitch, weapon == 2)

func kick_weapon() -> void:
	if reload_ticks > 0 or ammo() <= 0:
		return
	_consume_round()
	ballistics.kick(weapon == 2)

func eye() -> Vector3:
	return position + Vector3.UP * (_eye_height + _rise_offset)

func update_camera() -> void:
	super.update_camera()
	var offset := ballistics.aim()
	camera.rotation = Vector3(clampf(pitch + offset.y, -1.55, 1.55), -PI / 2 - yaw - offset.x, -offset.x * 0.35)
	camera.position.y = _eye_height + _rise_offset + sin(bob * 2.0) * gait * 0.032
