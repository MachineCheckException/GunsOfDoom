extends RefCounted
## Sight displacement, bloom and pellet directions shared by server and client.
## Yaw and pitch input stay independent, so pulling down can counter a burst.
const BURST_DRIFT := [0.09, -0.07, 0.13, 0.17, 0.25, 0.12, -0.19, -0.32, -0.27, -0.14, 0.22, 0.36]
const PULSE_COOLDOWN := 10
const SCATTER_COOLDOWN := 43
const PIKE_COOLDOWN := 31
const SCATTER_PELLETS := 9
const PULSE_DAMAGE := 22
const SCATTER_DAMAGE := 16
const PULSE_RANGE := 180.0
const SCATTER_RANGE := 15.0
const FULL_DAMAGE_RANGE := 5.0
const PELLET_CONE := 0.092
const DOUBLE_CONE := 0.117
const PRECISE_ROUNDS := 3
const SHOTS_TO_FULL_SPREAD := 10
const RESET_TIME := 0.40
const BURST_DEGREES := 3.15
const RUN_DEGREES := 3.50
const JUMP_DEGREES := 5.45
const PIKE := 4
const PIKE_HIP_DEGREES := 10.5
const PIKE_SETTLE_TIME := 0.60
const PISTOL := 5
const RIVET := 6
# Item ids are part of the network protocol. Shields never alias weapons
# when another part of the catalogue becomes playable.
const BLADE := 7
const JUDGE := 8
const TRIDENT := 9
const SALVO_GAP := 5 # 70 ms at 70 Hz
const DOUBLE := 10
const DOUBLE_PELLETS := 8
const FANG := 11
const WHISPER := 12
const TWIN := 13
const BOLT := 14
const HAMMER := 15
const WEAPON_COUNT := HAMMER
const LIGHT_SHIELD := 16
const HEAVY_SHIELD := 17
const ITEM_COUNT := HEAVY_SHIELD
const MAX_SHIELD := 50
const MAG_SIZE := 30
const BOX_SIZE := 100
# Two rounds per gear. Starting cold, the seventh shot reaches full rate.
const RAMP_STEP := 6
const RAMP_MAX := 36
const STARTER_MASK := 1 << (PISTOL - 1)
const ALL_WEAPONS := (1 << WEAPON_COUNT) - 1
const BLADE_MASK := 1 << (BLADE - 1)
# The last weapon on the ordinary kit list. HAMMER is a fixed kit only.
const GROUP_COUNT := BOLT
const GROUP_MASK := ALL_WEAPONS & ~(1 << (HAMMER - 1))
const SHOP_MASK := GROUP_MASK & ~BLADE_MASK
enum Income { KILL, ASSIST, RESPAWN }
const KILL_REWARD := 150
const ASSIST_REWARD := 75
const RESPAWN_REWARD := 75
const MAX_CREDITS := (1 << 22) - 1
# IDs are shared by the authoritative match, input, HUD and the two rigs.
const NAMES := ["PULSE", "SCATTER", "VIPER", "PIKE", "DART", "RIVET", "BLADE", "JUDGE", "TRIDENT", "DOUBLE", "FANG", "WHISPER", "TWIN", "BOLT", "HAMMER"]
const PRICES := [150, 100, 200, 350, 0, 400, 0, 175, 250, 175, 275, 250, 200, 300, 0, 75, 125]
const RESPAWN_MIN: int = PRICES[0] # PULSE
# Zoom is optical magnification, relative to the 65-degree hip camera.
# Settle time, movement and accuracy all use the same weapon index.
const SCOPE_IN := 0.80
const ZOOM := [1.45, 1.18, 1.32, 3.2, 1.16, 1.38, 1.0, 1.33, 1.38, 1.14, 1.58, 1.26, 1.0, 1.72, 1.0]
const AIM_TICKS := [12, 14, 9, 18, 8, 16, 1, 11, 12, 10, 12, 9, 1, 12, 1]
const AIM_SPEED := [3.45, 3.05, 4.1, 2.45, 4.55, 2.25, 7.6, 3.8, 3.4, 3.6, 3.4, 4.0, 4.55, 3.4, 3.0]
const AIM_SPREAD := [0.58, 0.75, 0.68, 0.80, 0.72, 0.48, 1.0, 0.48, 0.45, 0.79, 0.45, 0.66, 1.0, 0.36, 1.0]
const AIM_KICK := [0.72, 0.85, 0.70, 0.78, 0.8, 0.59, 1.0, 0.76, 0.76, 0.83, 0.76, 0.75, 1.0, 0.76, 1.0]
const RELOAD_TICKS := [126, 168, 98, 147, 70, 245, 0, 147, 126, 147, 126, 105, 133, 112, 196]
const FIRE_TICKS := [PULSE_COOLDOWN, SCATTER_COOLDOWN, 5, PIKE_COOLDOWN, 17, 8, 39, 34, 21, 14, 18, 6, 5, 18, 34]
const REACH := [PULSE_RANGE, SCATTER_RANGE, 46.0, 225.0, 36.0, 110.0, 1.6, 72.0, 105.0, 10.0, 105.0, 44.0, 36.0, 135.0, 130.0]
const KICK := [1.0, 1.6, 0.61, 1.8, 0.52, 1.22, 0.28, 1.5, 0.84, 1.82, 0.94, 0.66, 0.71, 0.84, 2.05]
# Per projectile, in HitZones order: torso, head, legs.
const DAMAGE := [[PULSE_DAMAGE, 55, 15], [SCATTER_DAMAGE, 22, 11], [14, 28, 10], [43, 100, 30], [9, 17, 6], [18, 40, 12], [45, 45, 45], [42, 100, 29], [19, 47, 13], [15, 19, 10], [36, 85, 24], [18, 36, 12], [16, 30, 11], [80, 120, 55], [80, 80, 80]]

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

enum Slot { PRIMARY, SIDEARM, MELEE }

static func slot(weapon: int) -> int:
	# Stable catalogue ids, including those still restricted to custom rooms.
	if weapon in [PISTOL, JUDGE, TWIN]:
		return Slot.SIDEARM
	return Slot.MELEE if weapon == BLADE else Slot.PRIMARY

static func valid_weapon(weapon: int) -> bool:
	return weapon >= 1 and weapon <= WEAPON_COUNT

static func valid_item(which: int) -> bool:
	return valid_weapon(which) or which in [LIGHT_SHIELD, HEAVY_SHIELD]

static func shield_capacity(which: int) -> int:
	return 25 if which == LIGHT_SHIELD else (MAX_SHIELD if which == HEAVY_SHIELD else 0)

static func item_name(which: int) -> String:
	if valid_weapon(which):
		return weapon_name(which)
	return "ЛЁГКИЙ ЩИТ" if which == LIGHT_SHIELD else "ТЯЖЁЛЫЙ ЩИТ"

static func weapon_name(weapon: int) -> String:
	return NAMES[weapon - 1]

static func price(weapon: int) -> int:
	return PRICES[weapon - 1]

static func respawn_credits(balance: int) -> int:
	return mini(MAX_CREDITS, maxi(RESPAWN_MIN, balance + RESPAWN_REWARD))

static func reload_duration(weapon: int) -> int:
	return RELOAD_TICKS[weapon - 1]

static func needs_release(weapon: int) -> bool:
	return weapon in [JUDGE, TRIDENT, DOUBLE, FANG, BOLT, HAMMER]

static func supports_aim(weapon: int) -> bool:
	return weapon not in [BLADE, TWIN, HAMMER]

static func in_flight(weapon: int) -> bool:
	return weapon in [BOLT, HAMMER]

static func capacity(weapon: int) -> int:
	if weapon in [WHISPER, TWIN]:
		return 24
	if weapon == FANG:
		return 12
	if weapon == DOUBLE:
		return 2
	if weapon == JUDGE:
		return 6
	if weapon in [BLADE, BOLT, HAMMER]:
		return 1
	return BOX_SIZE if weapon == RIVET else MAG_SIZE

static func cooldown_ticks(weapon: int, spin := 0) -> int:
	if weapon == RIVET:
		return FIRE_TICKS[RIVET - 1] - clampi(spin, 0, RAMP_MAX) / (RAMP_STEP * 2)
	return FIRE_TICKS[weapon - 1]

static func projectile_count(weapon: int) -> int:
	return SCATTER_PELLETS if weapon == 2 else (DOUBLE_PELLETS if weapon == DOUBLE else 1)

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
