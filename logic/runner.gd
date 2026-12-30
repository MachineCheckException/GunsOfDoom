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
# Credits persist for this connection. Purchases belong to just one life.
var credits := 0
var owned_mask := Ballistics.ALL_WEAPONS
var previous := 0
var single_primary := false
var shop_mask := Ballistics.SHOP_MASK
var shields := true
var training := false
var one_round := false
var magazines := PackedInt32Array()
var reload_ticks := 0
var spin := 0
var trigger_locked := false
var salvo := 0
var medkit_until := 0
const SWAP_TICKS := 14
const HIP_FOV := 65.0
const HIP_TAN := 0.6370702608074932 # tan(65 degrees / 2)
const LOWER_TICKS := 7
var aim_blend := 0.0
var _aim_progress := 0.0
# A peer from before the optional aiming extension only knows hip rules.
var aim_rules := true
const Peek = preload("res://logic/cover_peek.gd")
var peek := Peek.new()
const SLIDE_TICKS := 32
const SLIDE_LOCK := 84
const SLIDE_STEER := 0.94 # radians per second
var mantle := preload("res://logic/mantle.gd").new()
var slide_ticks := 0
var slide_wait := 0
var _ran := false
var _duck_down := false
var movement_scale := 1.0
var _entry_speed := 0.0
var stable_view := false
var soft_flash := false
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
	_refill()

func _refill() -> void:
	salvo = 0
	trigger_locked = false
	spin = 0
	for i in magazines.size():
		magazines[i] = Ballistics.capacity(i + 1)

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
	camera.fov = HIP_FOV
	camera.near = 0.028
	camera.far = 198
	light.omni_range = 6.3

func world_mask(mask: int) -> void:
	collision_mask = mask
	_standing_test.collision_mask = mask

func reset(spawn: Vector3) -> void:
	medkit_until = 0
	var equipped := weapon if has_weapon(weapon) else Ballistics.PISTOL
	ballistics.reset()
	clear_aim()
	_refill()
	reload_ticks = 0
	_eye_height = EYE
	_rise_offset = 0
	_jump_buffer = 0
	_ground_grace = 0
	mantle.cancel()
	slide_ticks = 0
	slide_wait = 0
	_ran = false
	_duck_down = false
	_set_low(false)
	super.reset(spawn)
	weapon = equipped
	ballistics.profile = weapon
	shotgun = true
	shells = 12

func reset_inventory(free_roam := false) -> void:
	aim_rules = true
	credits = 0
	lose_loadout()
	if free_roam:
		owned_mask = Ballistics.ALL_WEAPONS
		weapon = 1
		ballistics.profile = weapon

func lose_loadout() -> void:
	medkit_until = 0
	movement_scale = 1.0
	previous = 0
	single_primary = false
	shop_mask = Ballistics.SHOP_MASK
	shields = true
	training = false
	one_round = false
	clear_aim()
	owned_mask = Ballistics.STARTER_MASK
	weapon = Ballistics.PISTOL
	armor = 0
	reload_ticks = 0
	cooldown = 0
	swap = 0.0
	_refill()
	ballistics.reset()
	ballistics.profile = weapon

# Used by modes with a server-issued kit. Reset the old burst, reload and
# magazines together, including when a player changes tiers in one life.
func equip_fixed(which: int, sidearm := true) -> void:
	assert(Ballistics.valid_weapon(which))
	lose_loadout()
	credits = 0
	shop_mask = 0
	shields = false
	owned_mask = (1 << (which - 1)) | (Ballistics.STARTER_MASK if sidearm else 0)
	weapon = which
	ballistics.profile = which

func equip_chamber() -> void:
	equip_fixed(Ballistics.PISTOL, false)
	one_round = true
	owned_mask |= Ballistics.BLADE_MASK
	magazines[Ballistics.PISTOL - 1] = 1

# Five 5-bit magazines and one 7-bit box fill the first word. The next
# 24 bits hold four six-bit fields. NetWire also carries the 22-bit wallet.
const TIMER_SHIFT := 32
const OWNED_SHIFT := 38
const SHIELD_SHIFT := 44
const SPIN_SHIFT := 50
const GEAR_BITS := 56
const BASIC_MASK := 63
const EXTRA_MASK := (1 << (Ballistics.HAMMER - Ballistics.RIVET)) - 1
# Bits 0–8 are the new slots. BLADE has no consumable rounds. For the other
# eight weapons send the missing rounds so a full magazine costs zero.
const ROUNDS_AT := 9
const TRIGGER_BIT := 1 << 49
const SALVO_SHIFT := 50
const SALVO_BITS := 3 << SALVO_SHIFT
const CHAMBER_BIT := 1 << 52

func extra_gear() -> int:
	var packed := (owned_mask >> Ballistics.RIVET) | (TRIGGER_BIT if trigger_locked else 0) | (CHAMBER_BIT if one_round else 0) | (salvo << SALVO_SHIFT)
	for i in range(Ballistics.JUDGE, magazines.size() + 1):
		var spent := Ballistics.capacity(i) - magazines[i - 1]
		packed |= spent << (ROUNDS_AT + (i - Ballistics.JUDGE) * 5)
	return packed | peek.packed()

static func unpack_mask(basic: int, extra: int) -> int:
	return ((basic >> OWNED_SHIFT) & BASIC_MASK) | ((extra & EXTRA_MASK) << Ballistics.RIVET)

static func unpack_ammo(basic: int, extra: int, which: int) -> int:
	if which <= Ballistics.RIVET:
		return (basic >> ((which - 1) * 5)) & (127 if which == Ballistics.RIVET else 31)
	if which == Ballistics.BLADE:
		return Ballistics.capacity(which)
	var spent := (extra >> (ROUNDS_AT + (which - Ballistics.JUDGE) * 5)) & 31
	return Ballistics.capacity(which) - spent

func gear() -> int:
	var packed := (armor << SHIELD_SHIFT) | ((owned_mask & BASIC_MASK) << OWNED_SHIFT) | (cooldown << TIMER_SHIFT)
	packed |= spin << SPIN_SHIFT
	for i in Ballistics.RIVET:
		packed |= magazines[i] << (5 * i)
	return packed

func restore_gear(state: Dictionary) -> void:
	var packed: int = state.gear
	var extra: int = state.get("extra", 0)
	trigger_locked = bool(extra & TRIGGER_BIT)
	one_round = bool(extra & CHAMBER_BIT)
	salvo = (extra >> SALVO_SHIFT) & 3
	for i in Ballistics.WEAPON_COUNT:
		magazines[i] = unpack_ammo(packed, extra, i + 1)
	spin = (packed >> SPIN_SHIFT) & 63
	owned_mask = unpack_mask(packed, extra)
	cooldown = (packed >> TIMER_SHIFT) & 63
	armor = (packed >> SHIELD_SHIFT) & 63
	weapon = state.weapon
	reload_ticks = state.reload_ticks
	credits = state.credits

func has_weapon(which: int) -> bool:
	return Ballistics.valid_weapon(which) and bool(owned_mask & (1 << (which - 1)))

func equip_slots() -> void:
	single_primary = true
	owned_mask |= Ballistics.BLADE_MASK

func in_slot(kind: int) -> int:
	if has_weapon(weapon) and Ballistics.slot(weapon) == kind:
		return weapon
	for id in range(1, Ballistics.WEAPON_COUNT + 1):
		if has_weapon(id) and Ballistics.slot(id) == kind:
			return id
	return 0

func replacement(which: int) -> int:
	if single_primary and Ballistics.valid_weapon(which):
		return in_slot(Ballistics.slot(which))
	return 0

# Install rounds and ownership as one operation. An incoming firearm can
# replace the one being reloaded, but cannot clear its recovery timer.
func take_weapon(which: int, rounds: int) -> void:
	var old := replacement(which)
	if old:
		owned_mask &= ~(1 << (old - 1))
		magazines[old - 1] = Ballistics.capacity(old)
		if previous == old:
			previous = 0
	owned_mask |= 1 << (which - 1)
	magazines[which - 1] = rounds
	if old and old == weapon:
		salvo = 0
		clear_aim()
		reload_ticks = 0
		spin = 0
		weapon = which
		ballistics.profile = which
		cooldown = maxi(cooldown, SWAP_TICKS)

func purchase(which: int, free := false) -> bool:
	if hp <= 0 or not Ballistics.valid_item(which) or has_weapon(which):
		return false
	var shield := Ballistics.shield_capacity(which)
	if (shield and not shields) or (not shield and not (shop_mask & Ballistics.SHOP_MASK & (1 << (which - 1)))):
		return false
	var cost := 0 if free or training else Ballistics.price(which)
	if credits < cost or (shield > 0 and armor >= shield):
		return false
	credits -= cost
	if shield > 0:
		armor = shield
	else:
		take_weapon(which, Ballistics.capacity(which))
	return true

# Shield points absorb damage before health. Return only actual damage,
# including the shield, for the scoreboard and assist tracking.
func take_hit(damage: int) -> int:
	if hp <= 0 or damage <= 0:
		return 0
	medkit_until = 0
	var blocked := mini(armor, damage)
	var injury := mini(hp, damage - blocked)
	armor -= blocked
	hp -= injury
	return blocked + injury

func ammo() -> int:
	return magazines[weapon - 1] if Ballistics.valid_weapon(weapon) and not magazines.is_empty() else 0

func wants_shot(held: bool) -> bool:
	return (salvo > 0 or (held and (not trigger_locked or not Ballistics.needs_release(weapon)))) and can_fire()

func can_fire() -> bool:
	return not medkit_until and not mantle.remaining and hp > 0 and cooldown == 0 and reload_ticks == 0 and ammo() > 0

func previous_weapon() -> int:
	if previous != weapon and has_weapon(previous):
		return previous
	# On the first switch prefer the sidearm, then the main gun. The
	# fallback also covers an item replaced or lost since the last swap.
	for kind in [Ballistics.Slot.SIDEARM, Ballistics.Slot.PRIMARY, Ballistics.Slot.MELEE]:
		for id in range(1, Ballistics.WEAPON_COUNT + 1):
			if id != weapon and has_weapon(id) and Ballistics.slot(id) == kind:
				return id
	return 0

func select(which: int, sound: Sound) -> void:
	if which == -1:
		which = weapon
		for i in Ballistics.WEAPON_COUNT:
			which = which % Ballistics.WEAPON_COUNT + 1
			if has_weapon(which):
				break
	if which == weapon or not has_weapon(which):
		return
	if sound:
		previous = weapon
	weapon = which
	salvo = 0
	spin = 0
	reload_ticks = 0
	cooldown = maxi(cooldown, SWAP_TICKS)
	if sound:
		clear_aim()
		swap = 1.0
		ballistics.profile = weapon
		sound.play("switch")

func can_aim() -> bool:
	return not mantle.remaining and Ballistics.supports_aim(weapon) and hp > 0 and reload_ticks == 0 and swap <= 0.0 and ammo() > 0

func clear_aim() -> void:
	peek.reset()
	_aim_progress = 0.0
	aim_blend = 0.0
	ballistics.steady = 0.0
	if is_instance_valid(camera):
		camera.fov = HIP_FOV

func magnification() -> float:
	return lerpf(1.0, Ballistics.ZOOM[weapon - 1], aim_blend)

func _advance_aim(cmd: Command) -> void:
	var changing := cmd.switch_to == -1 or (cmd.switch_to != weapon and has_weapon(cmd.switch_to))
	var loading := not one_round and cmd.reload and ammo() < Ballistics.capacity(weapon)
	var raising := cmd.aim and can_aim() and not changing and not loading
	if not raising and _aim_progress == 0.0:
		return
	var duration: int = Ballistics.AIM_TICKS[weapon - 1] if raising else LOWER_TICKS
	var target := 1.0 if raising else 0.0
	_aim_progress = move_toward(_aim_progress, target, 1.0 / duration)
	if absf(target - _aim_progress) < 0.000001:
		_aim_progress = target
	aim_blend = smoothstep(0.0, 1.0, _aim_progress)
	ballistics.steady = aim_blend if aim_rules else 0.0

func reload_progress() -> float:
	return 1.0 - float(reload_ticks) / Ballistics.reload_duration(weapon) if reload_ticks > 0 else 0.0

func _start_reload() -> void:
	salvo = 0
	spin = 0
	reload_ticks = Ballistics.reload_duration(weapon)

func tick_reload(requested: bool, sound: Sound = null) -> void:
	if one_round:
		return
	if reload_ticks == 0:
		if ammo() == 0 or (requested and ammo() < Ballistics.capacity(weapon)):
			_start_reload()
		return
	reload_ticks -= 1
	if reload_ticks == 0:
		magazines[weapon - 1] = Ballistics.capacity(weapon)
	elif sound and not sound.muted:
		var total := Ballistics.reload_duration(weapon)
		var elapsed := total - reload_ticks
		if elapsed == roundi(total * 0.18):
			sound.play("release")
		elif elapsed == roundi(total * 0.60):
			sound.play("insert")
		elif elapsed == roundi(total * 0.80) and not ammo():
			sound.play("rack")
		elif elapsed == roundi(total * (0.86 if not ammo() or weapon in [Ballistics.JUDGE, Ballistics.DOUBLE] else 0.66)):
			sound.play("latch")

# Charge only for rounds actually fired. Waiting for the bolt between
# rounds keeps the rate. Past that, releasing the trigger winds it down.
func _tick_trigger(held: bool, synthetic := false) -> void:
	if not held and not synthetic:
		trigger_locked = false
	if spin > 0 and not held and cooldown == 0:
		spin = maxi(0, spin - 2)

func _consume_round() -> void:
	if salvo:
		salvo -= 1
	else:
		trigger_locked = Ballistics.needs_release(weapon)
		if weapon == Ballistics.TRIDENT:
			salvo = mini(Ballistics.SALVO_SIZE - 1, ammo() - 1)
	cooldown = Ballistics.SALVO_GAP if salvo else Ballistics.cooldown_ticks(weapon, spin)
	if weapon == Ballistics.BLADE:
		return
	if weapon == Ballistics.RIVET:
		spin = mini(Ballistics.RAMP_MAX, spin + Ballistics.RAMP_STEP)
	magazines[weapon - 1] -= 1
	if ammo() == 0 and not one_round:
		_start_reload()

# Replay only the deterministic gun timers for commands still in flight.
# Restoring a snapshot must not play another shot or advance the movement.
func replay_equipment(which: int, reload_requested: bool, trigger: bool) -> void:
	cooldown = maxi(0, cooldown - 1)
	select(which, null)
	tick_reload(reload_requested)
	_tick_trigger(trigger)
	if wants_shot(trigger):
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
	var contact := test_move(start, motion, hit, safe_margin)
	# Small sweeps can miss the ramp reported by grounded movement.
	var first := hit.get_normal() if contact else get_floor_normal()
	if not contact and (not is_on_floor() or first.y < cos(floor_max_angle)):
		return 0.0
	var slope_rise := 0.0
	if first.y > 0.66:
		slope_rise = -first.dot(motion) / first.y
		if first.y < cos(floor_max_angle) or slope_rise <= 0.0:
			return 0.0
	if test_move(start, up, null, safe_margin):
		return 0.0
	var down := -up
	if slope_rise > 0.0:
		down.y -= safe_margin
	if not test_move(raised.translated(motion), down, hit, safe_margin):
		return 0.0
	var rise := STEP_HEIGHT + hit.get_travel().y
	# A cylinder can straddle the crest. Accept one physics margin on
	# the same incline or its level landing after both clearance probes.
	if slope_rise > 0.0 and first.y < 0.9999 and absf(rise) <= safe_margin \
			and (hit.get_normal().y >= 0.9999 or first.dot(hit.get_normal()) >= 0.9999):
		return safe_margin
	if not contact or rise <= 0.0 or rise > STEP_HEIGHT or hit.get_normal().y < 0.66:
		return 0.0
	if slope_rise > 0.0:
		if hit.get_normal().y < cos(floor_max_angle) or first.dot(hit.get_normal()) < 0.9999 \
				or absf(rise - slope_rise) > 0.003:
			return 0.0
	elif rise < 0.012:
		return 0.0
	return rise

func _slide(cmd: Command) -> void:
	slide_wait = maxi(0, slide_wait - 1)
	if not is_on_floor() or cmd.jump:
		slide_ticks = 0
	elif _ran and cmd.crouch and not _duck_down and not slide_wait and not cmd.aim:
		var speed := Vector2(velocity.x, velocity.z).length()
		if speed >= RUN * 0.78:
			_entry_speed = minf(speed, RUN)
			slide_ticks = SLIDE_TICKS
			slide_wait = SLIDE_LOCK
	_ran = cmd.sprint and not cmd.crouch and not cmd.aim and is_on_floor()
	if not cmd.synthetic:
		_duck_down = cmd.crouch

func _slide_step(planar: Vector3, goal: Vector3, delta: float) -> Vector3:
	# Braking on contact is permanent. A wall, slope or repeated crouch
	# cannot restore velocity lost earlier in the slide.
	var speed := minf(planar.length(), lerpf(DUCK, _entry_speed, float(slide_ticks - 1) / (SLIDE_TICKS - 1)))
	if not goal.is_zero_approx():
		var turn := planar.signed_angle_to(goal, Vector3.UP)
		planar = planar.rotated(Vector3.UP, clampf(turn, -SLIDE_STEER * delta, SLIDE_STEER * delta))
	slide_ticks -= 1
	return planar.normalized() * speed

func run_tick(cmd: Command, delta: float, sound: Sound) -> void:
	_advance_aim(cmd)
	yaw = wrapf(yaw + cmd.look.x, -PI, PI)
	pitch = clampf(pitch + cmd.look.y, -1.49, 1.49)
	sway = lerpf(sway, clampf(cmd.look.x * 175.0 + cmd.move.y * 3.0, -11.0, 11.0), 0.28)
	if not mantle.remaining and cmd.jump and is_on_floor() and cmd.move.x > 0.45 \
			and not crouched and not cmd.crouch and not slide_ticks and not salvo:
		if mantle.start(self, facing(), RADIUS, STEP_HEIGHT):
			clear_aim()
			_ground_grace = 0
			_jump_buffer = 0
	if mantle.remaining:
		velocity = Vector3.ZERO
		mantle.advance(self)
		_ran = false
		finish_motion(cmd, sound, 0)
		tick_reload(cmd.reload, sound)
		_tick_trigger(cmd.shoot, cmd.synthetic)
		ballistics.profile = weapon
		ballistics.tick(delta, velocity, false, false)
		swap = 0.5
		cooldown = maxi(cooldown, 3)
		return
	_slide(cmd)
	var low := cmd.crouch or slide_ticks > 0
	if low != crouched and (low or _can_stand()):
		_set_low(low)
	_eye_height = move_toward(_eye_height, LOW_EYE if crouched else EYE, delta * 5.1)
	_rise_offset = move_toward(_rise_offset, 0, delta * 4.1)
	_jump_buffer = 0.12 if cmd.jump else maxf(0, _jump_buffer - delta)
	var grounded := is_on_floor()
	_ground_grace = 0.075 if grounded else maxf(0, _ground_grace - delta)
	var jumping := _jump_buffer > 0.0 and _ground_grace > 0.0
	var at_edge := peek.update(self, cmd, grounded and not jumping)
	# Only a foot on the ground can push. Looking around in mid-air is free,
	# but neither turning nor reversing the stick redirects world velocity.
	if grounded:
		var face := facing()
		var wish := Vector2.ZERO if at_edge else cmd.move.limit_length()
		var speed := DUCK if crouched else (RUN if cmd.sprint else WALK)
		if weapon == Ballistics.BLADE and (cmd.switch_to == 0 or cmd.switch_to == weapon):
			speed *= 1.08
		if weapon == Ballistics.RIVET and not crouched:
			speed *= 0.84
			if cmd.shoot:
				speed = minf(speed, 3.3)
		if cmd.aim and aim_rules and can_aim():
			speed = minf(speed, Ballistics.AIM_SPEED[weapon - 1])
		speed *= movement_scale
		var goal := (face * wish.x + Vector3(-face.z, 0, face.x) * wish.y) * speed
		var planar := Vector3.ZERO if at_edge else Vector3(velocity.x, 0, velocity.z)
		var impulse := (50.0 if wish.is_zero_approx() else 46.0) * delta
		# A simultaneous stick and jump press should still push off from rest.
		if jumping and not wish.is_zero_approx() and planar.length() < TAKEOFF_PUSH:
			impulse = maxf(impulse, TAKEOFF_PUSH - planar.length())
		planar = _slide_step(planar, goal, delta) if slide_ticks else planar.move_toward(goal, impulse)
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
		peek.reset()
		velocity.y = maxf(-32.0, velocity.y - half_step)
	_rise_offset = clampf(_rise_offset, -0.5, 0.5)
	var moved := Vector2(position.x - from.x, position.z - from.z).length()
	steps.sample(delta, position, velocity, is_on_floor(), crouched, sound)
	finish_motion(cmd, sound, moved * 0.65 if is_on_floor() else 0.0)
	tick_reload(cmd.reload, sound)
	_tick_trigger(cmd.shoot, cmd.synthetic)
	ballistics.profile = weapon
	ballistics.tick(delta, velocity, is_on_floor(), crouched)

func shot_directions() -> PackedVector3Array:
	return ballistics.directions(yaw, pitch, Ballistics.projectile_count(weapon) > 1)

func kick_weapon() -> void:
	if reload_ticks > 0 or ammo() <= 0:
		return
	_consume_round()
	ballistics.kick(Ballistics.projectile_count(weapon) > 1)

func peek_shift() -> Vector3:
	return Peek.offset(yaw, peek.level)

func eye() -> Vector3:
	return position + Vector3.UP * (_eye_height + _rise_offset) + peek_shift()

func shot_origin() -> Vector3:
	# Presentation settings must not change the line from which a shot starts.
	var bob_y := sin(bob * 2.0) * gait * 0.032 * (1.0 - 0.86 * aim_blend)
	return global_position + Vector3.UP * (_eye_height + _rise_offset + bob_y) + peek_shift()

func update_camera() -> void:
	super.update_camera()
	if soft_flash or weapon in [Ballistics.BLADE, Ballistics.BOLT]:
		light.visible = false
	var offset := ballistics.aim()
	var fov := rad_to_deg(2.0 * atan(HIP_TAN / magnification())) if aim_blend > 0.0 else HIP_FOV
	if not is_equal_approx(camera.fov, fov):
		camera.fov = fov
	camera.rotation = Vector3(clampf(pitch + offset.y, -1.55, 1.55), -PI / 2 - yaw - offset.x, 0.0 if stable_view else -offset.x * 0.35)
	var height := _eye_height + _rise_offset if stable_view else shot_origin().y - global_position.y
	camera.position = Vector3.UP * height + peek_shift()
