extends RefCounted
## Sight displacement, bloom and pellet directions shared by server and client.
## Yaw and pitch input stay independent, so pulling down can counter a burst.
const Items = preload("res://logic/item_catalog.gd")
const BURST_DRIFT := [0.09, -0.07, 0.13, 0.17, 0.25, 0.12, -0.19, -0.32, -0.27, -0.14, 0.22, 0.36]
const PULSE_COOLDOWN := Items.PULSE.interval
const SCATTER_COOLDOWN := Items.SCATTER.interval
const PIKE_COOLDOWN := Items.PIKE.interval
const SCATTER_PELLETS := Items.SCATTER.pellets
const PULSE_DAMAGE := Items.PULSE.damage[0]
const SCATTER_DAMAGE := Items.SCATTER.damage[0]
const PULSE_RANGE := Items.PULSE.reach
const SCATTER_RANGE := Items.SCATTER.reach
const FULL_DAMAGE_RANGE := 5.0
const PELLET_CONE := 0.092
const DOUBLE_CONE := 0.117
const PRECISE_ROUNDS := 3
const SHOTS_TO_FULL_SPREAD := 10
const RESET_TIME := 0.40
const BURST_DEGREES := 3.15
const RUN_DEGREES := 3.50
const JUMP_DEGREES := 5.45
const PIKE := Items.PIKE.id
const PIKE_HIP_DEGREES := 10.5
const PIKE_SETTLE_TIME := 0.60
const PISTOL := Items.DART.id
const RIVET := Items.RIVET.id
# Item ids are part of the network protocol. Shields never alias weapons
# when another part of the catalogue becomes playable.
const BLADE := Items.BLADE.id
const JUDGE := Items.JUDGE.id
const TRIDENT := Items.TRIDENT.id
const SALVO_GAP := Items.TRIDENT.gap
const SALVO_SIZE := Items.TRIDENT.burst
const DOUBLE := Items.DOUBLE.id
const DOUBLE_PELLETS := Items.DOUBLE.pellets
const FANG := Items.FANG.id
const WHISPER := Items.WHISPER.id
const TWIN := Items.TWIN.id
const BOLT := Items.BOLT.id
const HAMMER := Items.HAMMER.id
const WEAPON_COUNT := HAMMER
const LIGHT_SHIELD := Items.LIGHT_SHIELD.id
const HEAVY_SHIELD := Items.HEAVY_SHIELD.id
const ITEM_COUNT := HEAVY_SHIELD
const MAX_SHIELD := Items.HEAVY_SHIELD.armor
const MAG_SIZE := Items.PULSE.capacity
const BOX_SIZE := Items.RIVET.capacity
# Two rounds per gear. Starting cold, the seventh shot reaches full rate.
const RAMP_STEP := Items.RIVET.ramp_step
const RAMP_MAX := Items.RIVET.ramp_max
const STARTER_MASK := 1 << (PISTOL - 1)
const ALL_WEAPONS := (1 << WEAPON_COUNT) - 1
const BLADE_MASK := 1 << (BLADE - 1)
# The last weapon on the ordinary kit list. HAMMER is a fixed kit only.
const GROUP_COUNT := BOLT
static var GROUP_MASK := Items.mask(Items.Access.GROUP)
static var SHOP_MASK := Items.mask(Items.Access.SHOP)
enum Income { KILL, ASSIST, RESPAWN }
const KILL_REWARD := 150
const ASSIST_REWARD := 75
const RESPAWN_REWARD := 75
const MAX_CREDITS := (1 << 22) - 1
# Legacy dense columns stay indexable for physics and rendering.
const RESPAWN_MIN: int = Items.PULSE.price
const SCOPE_IN := 0.80
static var NAMES := Items.column("name")
static var PRICES := Items.column("price", Items.INVENTORY)
static var ZOOM := Items.column("zoom")
static var AIM_TICKS := Items.column("aim_ticks")
static var AIM_SPEED := Items.column("aim_speed")
static var AIM_SPREAD := Items.column("aim_spread")
static var AIM_KICK := Items.column("aim_kick")
static var RELOAD_TICKS := Items.column("reload")
static var FIRE_TICKS := Items.column("interval")
static var REACH := Items.column("reach")
static var KICK := Items.column("kick")
static var DAMAGE := Items.column("damage")
static var _slots := Items.column("slot")
static var _capacities := Items.column("capacity")
static var _triggers := Items.column("trigger")
static var _delivery := Items.column("delivery")
static var _pellets := Items.column("pellets")

# Keep a firing sequence while a weapon is holstered. Otherwise a quick
# double swap grants a free recovery to PIKE or a fresh three-shot burst.
class Burst:
	var profile := 1
	var offset := Vector2.ZERO
	var heat := 0.0
	var spring := Vector2.ZERO
	var age := 1.0
	var rounds := 0

	func clear() -> void:
		offset = Vector2.ZERO
		spring = Vector2.ZERO
		heat = 0.0
		age = 1.0
		rounds = 0

	func recover(delta: float) -> void:
		if rounds == 0:
			return
		age += delta
		if age + 0.000001 >= (PIKE_SETTLE_TIME if profile == PIKE else RESET_TIME):
			clear()
			return
		# The kick is visible, but settles before the next 7 Hz round leaves the muzzle.
		spring = spring * exp(-delta * 29.0) if age < 0.12 else Vector2.ZERO
		if age > 0.165:
			offset *= exp(-delta * 18.0)
			if profile == PIKE:
				# The action can cycle before the reticle has closed. Holding the
				# trigger leaves about 2.5 degrees of spread on the next shot.
				heat = clampf((PIKE_SETTLE_TIME - age) / 0.30, 0.0, 1.0)
			else:
				# A 17-tick pistol cadence carries some bloom, 20-tick taps cool.
				heat = move_toward(heat, 0.0, delta * (2.0 if profile == PISTOL else 4.5))

	func kick(control: float, heavy: bool) -> void:
		var lateral := float(BURST_DRIFT[rounds % BURST_DRIFT.size()])
		rounds += 1
		# The shot has already been resolved. Recoil from round three starts
		# affecting round four. Running and airborne penalties stay independent.
		if profile == RIVET:
			# The gun climbs early, then drifts sideways about the braced aim.
			offset += Vector2(deg_to_rad(lateral * 1.25), 0.0058) * control
			offset = offset.clamp(Vector2(-0.035, 0), Vector2(0.035, 0.066 * control))
			heat = minf(1.0, heat + 0.095)
		elif profile == 3:
			offset += Vector2(deg_to_rad(lateral * 0.68), 0.0026) * control
			offset = offset.clamp(Vector2(-0.027, 0), Vector2(0.027, 0.047))
			heat = minf(1, heat + 0.12)
		elif profile == PIKE:
			offset = Vector2(deg_to_rad(lateral * 0.6), 0.032) * control
			heat = 1.0
		elif profile == PISTOL:
			offset = (offset + Vector2(deg_to_rad(lateral * 0.55), 0.0048) * control).limit_length(0.030)
			heat = minf(1.0, heat + 0.22)
		elif heavy or rounds >= PRECISE_ROUNDS:
			var rise := 1.45 if heavy else 0.24 + 0.32 * heat
			offset += Vector2(deg_to_rad(lateral), deg_to_rad(rise)) * control
			offset = offset.clamp(Vector2(-0.034, 0), Vector2(0.034, 0.076))
			heat = minf(1, heat + (0.66 if heavy else 1.0 / SHOTS_TO_FULL_SPREAD))
		spring = Vector2(deg_to_rad(lateral*1.35), deg_to_rad(1.62 if heavy else 0.42)) * control
		if profile == RIVET:
			spring.y = 0.012 * control
		elif profile == PIKE:
			spring.y = 0.026 * control
		elif profile == 3:
			spring *= 0.55
		elif profile == PISTOL:
			spring.y = 0.0105 * control
		age = 0

var _active := Burst.new()
var _holstered: Array[Burst] = []
var profile: int:
	get: return _active.profile
	set(weapon):
		if weapon == _active.profile:
			return
		if _active.rounds > 0:
			_holstered.append(_active)
		for i in _holstered.size():
			if _holstered[i].profile == weapon:
				_active = _holstered.pop_at(i)
				return
		if _active.rounds > 0:
			_active = Burst.new()
		_active.profile = weapon
var offset: Vector2:
	get: return _active.offset
var heat: float:
	get: return _active.heat
var steady := 0.0
var pace := 0.0
var _number := 0
var _air := false
var _low := false
var _rng := RandomNumberGenerator.new()

const Slot := Items.Slot

static func slot(weapon: int) -> int:
	return _slots[weapon - 1] if valid_weapon(weapon) else Slot.PRIMARY

static func valid_weapon(weapon: int) -> bool:
	return weapon >= 1 and weapon <= WEAPON_COUNT

static func valid_item(which: int) -> bool:
	return which >= 1 and which <= ITEM_COUNT

static func shield_capacity(which: int) -> int:
	return Items.INVENTORY[which - 1].armor if which in [LIGHT_SHIELD, HEAVY_SHIELD] else 0

static func item_name(which: int) -> String:
	return Items.INVENTORY[which - 1].name if valid_item(which) else ""

static func weapon_name(weapon: int) -> String:
	return NAMES[weapon - 1]

static func price(weapon: int) -> int:
	return PRICES[weapon - 1]

static func respawn_credits(balance: int) -> int:
	return mini(MAX_CREDITS, maxi(RESPAWN_MIN, balance + RESPAWN_REWARD))

static func reload_duration(weapon: int) -> int:
	return RELOAD_TICKS[weapon - 1]

static func needs_release(weapon: int) -> bool:
	return valid_weapon(weapon) and _triggers[weapon - 1] != Items.Trigger.AUTO

static func supports_aim(weapon: int) -> bool:
	return valid_weapon(weapon) and ZOOM[weapon - 1] > 1.0

static func in_flight(weapon: int) -> bool:
	return valid_weapon(weapon) and _delivery[weapon - 1] == Items.Delivery.PROJECTILE

static func capacity(weapon: int) -> int:
	return _capacities[weapon - 1] if valid_weapon(weapon) else 0

static func cooldown_ticks(weapon: int, spin := 0) -> int:
	if weapon == RIVET:
		return FIRE_TICKS[RIVET - 1] - clampi(spin, 0, RAMP_MAX) / (RAMP_STEP * 2)
	return FIRE_TICKS[weapon - 1]

static func projectile_count(weapon: int) -> int:
	return _pellets[weapon - 1] if valid_weapon(weapon) else 1

static func base_damage(weapon: int) -> int:
	return DAMAGE[weapon - 1][0]

static func recoil_strength(weapon: int) -> float:
	return KICK[weapon - 1]

static func shot_range(weapon: int) -> float:
	return REACH[weapon - 1]

static func damage(weapon: int, distance: float, zone := 0) -> int:
	if not valid_weapon(weapon) or zone < 0 or zone > 2:
		return 0
	if distance >= shot_range(weapon):
		return 0
	var power: int = DAMAGE[weapon - 1][zone]
	if weapon == 1:
		return roundi(power * lerpf(1.0, 0.80, smoothstep(35.0, 65.0, distance)))
	if weapon == DOUBLE:
		return roundi(power * clampf((shot_range(DOUBLE) - distance) / 7.0, 0.0, 1.0))
	if weapon == 2:
		var remaining := (SCATTER_RANGE - distance) / (SCATTER_RANGE - FULL_DAMAGE_RANGE)
		return roundi(power * clampf(remaining, 0.0, 1.0))
	if weapon == 3:
		return roundi(power * lerpf(1.0, 0.50, smoothstep(10.0, 29.0, distance)))
	if weapon == TWIN:
		return roundi(power * lerpf(1.0, 0.45, smoothstep(8.0, 24.0, distance)))
	if weapon == WHISPER:
		return roundi(power * lerpf(1.0, 0.39, clampf((distance - 18.0) / 11.0, 0.0, 1.0)))
	if weapon == FANG:
		return roundi(power * lerpf(1.0, 0.68, smoothstep(33.0, 60.0, distance)))
	if weapon == TRIDENT:
		return roundi(power * lerpf(1.0, 0.78, smoothstep(25.0, 55.0, distance)))
	if weapon == JUDGE:
		return roundi(power * lerpf(1.0, 0.55, smoothstep(18.0, 47.0, distance)))
	if weapon == RIVET:
		return roundi(power * lerpf(1.0, 0.75, smoothstep(26.0, 54.0, distance)))
	if weapon == PISTOL:
		return roundi(power * lerpf(1.0, 0.5, smoothstep(9.0, 30.0, distance)))
	return power

func end_burst() -> void:
	_active.clear()

func reset() -> void:
	_holstered.clear()
	end_burst()
	profile = 1
	steady = 0.0
	pace = 0.0
	_number = 0
	_air = false
	_low = false

func tick(delta: float, movement: Vector3, grounded: bool, low: bool) -> void:
	_low = low
	_air = not grounded
	pace = move_toward(pace, clampf(Vector2(movement.x, movement.z).length() / 7.6, 0, 1), delta * 6.5)
	_active.recover(delta)
	# Idle guns need no simulation. This list only lives for the remaining
	# fraction of a second after switching away from a running burst.
	for i in range(_holstered.size() - 1, -1, -1):
		_holstered[i].recover(delta)
		if _holstered[i].rounds == 0:
			_holstered.remove_at(i)

func aim() -> Vector2:
	return offset + _active.spring

func deviation() -> float:
	if profile == BLADE:
		return 0.0
	if profile == PIKE:
		# Reversing the scope animation can put it within a fraction of a
		# tick of full aim. Keep a minimum cone until it actually settles.
		var focus := 0.0 if _air else steady
		var lifting := 0.0
		if focus < 1.0:
			lifting = maxf(3.2, PIKE_HIP_DEGREES * sqrt(sqrt(1.0 - focus)))
		var stride := 11.0 * pace * lerpf(1.0, AIM_SPREAD[PIKE - 1], focus)
		return deg_to_rad(lifting + stride + 4.8 * heat + (12.0 if _air else 0.0))
	var degrees: float
	if profile == HAMMER:
		degrees = 0.10 + 1.25 * pace
	elif profile == BOLT:
		degrees = 0.04 + 1.7 * pace
	elif profile == TRIDENT:
		degrees = 0.11 + 2.65 * heat + 3.7 * pace
	elif profile == TWIN:
		degrees = 0.85 + 4.0 * heat + 5.3 * pace
	elif profile == WHISPER:
		degrees = 0.38 + 3.35 * heat + 1.7 * pace
	elif profile == FANG:
		degrees = 0.13 + 3.8 * heat + 4.1 * pace
	elif profile == JUDGE:
		degrees = 0.16 + 4.5 * heat + 3.4 * pace
	elif profile == RIVET:
		degrees = 0.62 + 3.45 * heat + 5.2 * pace
	elif profile == 3:
		degrees = 0.36 + 3.2 * heat + 1.1 * pace
	elif profile == PISTOL:
		degrees = 0.36 + 2.35 * heat + 2.35 * pace
	else:
		degrees = heat * (0.32 + heat * 0.68) * BURST_DEGREES
		degrees += pace * (2.55 if profile in [2, DOUBLE] else RUN_DEGREES)
	if _air:
		degrees += JUMP_DEGREES
	else:
		degrees *= lerpf(1.0, AIM_SPREAD[profile - 1], steady)
		if _low:
			degrees *= 0.56
	return deg_to_rad(degrees)

func kick(heavy: bool) -> void:
	if profile == BLADE:
		return
	var control := 0.77 if _low and not _air else 1.0
	if not _air:
		control *= lerpf(1.0, AIM_KICK[profile - 1], steady)
	_active.kick(control, heavy)
	_number += 1

func directions(yaw: float, pitch: float, heavy: bool) -> PackedVector3Array:
	var sight := aim()
	yaw += sight.x
	pitch = clampf(pitch + sight.y, -1.55, 1.55)
	var cy := cos(yaw)
	var sy := sin(yaw)
	var cp := cos(pitch)
	var front := Vector3(cy * cp, sin(pitch), sy * cp)
	var cone := deviation()
	var rays := PackedVector3Array()
	var pellets := DOUBLE_PELLETS if profile == DOUBLE else SCATTER_PELLETS
	rays.resize(pellets if heavy else 1)
	if not heavy and cone == 0.0:
		rays[0] = front.normalized()
		return rays
	var right := Vector3(-sy, 0.0, cy)
	var up := right.cross(front)
	# Reseed per volley so a preview cannot change the next shot. Consume
	# both disk samples even at zero spread to preserve the pellet pattern.
	_rng.seed = 71389 + 15485863 * _number
	var angle := _rng.randf()
	var radius := _rng.randf()
	var centre := front
	if cone != 0.0:
		var drift := Vector2.from_angle(angle * TAU) * sqrt(radius) * tan(cone)
		centre = front + right * drift.x + up * drift.y
	rays[0] = centre.normalized()
	if not heavy:
		return rays
	# One central pellet plus a rotated, evenly distributed pattern.
	var turn := _rng.randf() * TAU
	var pellet_cone := (DOUBLE_CONE if profile == DOUBLE else PELLET_CONE) * (1.0 if _air else lerpf(1.0, 0.95, steady))
	for i in pellets - 1:
		var r := sqrt((i + 1.0) / (pellets - 1)) * pellet_cone
		var azimuth := turn + i * 2.39996323 + _rng.randf_range(-0.10, 0.10)
		rays[i + 1] = (centre + r * (right*cos(azimuth) + up*sin(azimuth))).normalized()
	return rays
