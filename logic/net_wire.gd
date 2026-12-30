extends RefCounted
## Bounded little-endian records. The network never deserializes objects,
## arbitrary RPCs, dictionaries, or user-supplied paths.
const Command = preload("res://logic/controls.gd")
const Runner = preload("res://logic/runner.gd")
const Ballistics = preload("res://logic/ballistics.gd")

enum Kind { HELLO = 1, WELCOME, FULL, VERSION, INPUT, STATE, SHOT, HURT, LEAVE,
	OPTIONS, FRAME, BATCH, PART, EVENTS, BUY, AIM, RECEIPT, INCOME, REFRESH, REPAIR, GROUND, TAKE, EQUIPPED, FRAG, TRADE, MARK, DEVICE, DEVICE_PART, COMBAT }
const AIM_REVISION := 1
const MAGIC := 0x4455534B
# Inventory ids and snapshot layouts change together. Friends have a separate hello.
const REVISION := 24
const TEAM_REVISION := REVISION
const PACKED_REVISION := REVISION
# Both peers must agree on the time represented by a tick. The view delay
# drives remote animation and the authoritative hitbox rewind together.
const HZ := 70.0
const STATE_TICKS := 2
const GAP_TICKS := 3 * STATE_TICKS
const REPAIR_COOLDOWN := 16
const VIEW_TICKS := 3
const TEAM_SIZE := 30
const TEAM_SLOTS := TEAM_SIZE * 2
const INPUT_BYTES := 22
const GEAR_BYTES := 10
const CREDITS_SHIFT := Runner.GEAR_BITS - 48
const SHIELD_HIT := 1
const SHIELD_BROKEN := 2
const FRIENDLY_HIT := 1 << 5
const MAX_HP := 4095
const PLAYER_BYTES := 50 + GEAR_BYTES + 9
const TEAM_STATE_BYTES := 5 + TEAM_SLOTS * PLAYER_BYTES + 8
const MAX_REDUNDANCY := 3
const THROTTLE_MS := 500
const PACKET_LIMIT := 1180
# A switch can retain the previous gun's cooldown until the bolt settles.
static var _max_cooldown := maxi(Runner.SWAP_TICKS, Ballistics.FIRE_TICKS.max())

# Short LAN sessions start with a very low RTT sample. A long reference
# window can make a single frame of jitter throttle nearly all input for
# several seconds. Keep congestion control, but refresh that baseline often.
static func tune(peer: ENetPacketPeer) -> void:
	if peer and peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_INTERVAL) != THROTTLE_MS:
		peer.throttle_configure(THROTTLE_MS, 4, 1)

static func packet(kind: int, length: int) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(length)
	data[0] = kind
	return data

static func send(peer: ENetMultiplayerPeer, target: int, data: PackedByteArray, reliable := true) -> void:
	peer.set_target_peer(target)
	if reliable:
		peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	elif data[0] == Kind.PART:
		# The assembler orders these by tick and index. ENet's ordered
		# queue would discard a late part needed to complete the same tick.
		peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	else:
		peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	peer.put_packet(data)

# Only the two fixed event types can be bundled. Validate the entire packet
# before dispatching it so a cut-off volley cannot update half the HUD.
static func events(data: PackedByteArray) -> Array[PackedByteArray]:
	var result: Array[PackedByteArray] = []
	if data.size() < 2 or data.size() > PACKET_LIMIT or data[0] != Kind.EVENTS:
		return result
	var index := 1
	while index < data.size():
		var length := data[index]
		index += 1
		if length < 9 or index + length > data.size():
			return []
		if data[index] == Kind.FRAG:
			if length != 9 or not valid_frag(data.slice(index, index + length), TEAM_SLOTS):
				return []
		elif data[index] == Kind.HURT:
			if not valid_hurt_packet(data.slice(index, index + length)):
				return []
		elif data[index] == Kind.SHOT:
			var weapon := data[index + 2]
			if not Ballistics.valid_weapon(weapon) or not _valid_shot_shape(weapon, data, index, length):
				return []
		else:
			return []
		result.append(data.slice(index, index + length))
		index += length
	return result

# Reliable, ordered after HURT. The room clock measures multi-kills even on a
# jittery connection. No position or input from another player is included.
static func frag(at: int, victim: int, attacker: int, weapon: int, zone: int) -> PackedByteArray:
	var data := packet(Kind.FRAG, 9)
	data.encode_u32(1, at)
	data[5] = victim
	data[6] = attacker + 1
	data[7] = weapon
	data[8] = zone
	return data

static func valid_cause(id: int) -> bool:
	const Gear = preload("res://logic/ordnance.gd")
	return Ballistics.valid_weapon(id) or id in [Gear.FRAG, Gear.KNIFE, Gear.MINE, Gear.FIRE]

static func own_blast(weapon: int) -> bool:
	const Gear = preload("res://logic/ordnance.gd")
	return weapon in [Gear.HAMMER, Gear.FRAG, Gear.FIRE]

static func valid_frag(data: PackedByteArray, limit: int) -> bool:
	if data.size() != 9 or data[0] != Kind.FRAG or data[5] >= limit or data[6] > limit or data[8] > 2:
		return false
	if data[6] == 0:
		return (data[7] == 0 or own_blast(data[7])) and data[8] == 0
	return valid_cause(data[7])

static func hello(team := -1) -> PackedByteArray:
	var data := packet(Kind.HELLO, 6 if team < 0 else 7)
	data.encode_u32(1, MAGIC)
	data[5] = REVISION if team < 0 else TEAM_REVISION
	if team >= 0:
		data[6] = team
	return data

static func side(slot: int) -> int:
	return 0 if slot < TEAM_SIZE else 1

static func welcome(slot: int) -> PackedByteArray:
	var data := packet(Kind.WELCOME, 2)
	data[1] = slot
	return data

# Sent on the same ordered reliable channel immediately after the regular
# hello. Only switch to compressed records after the server echoes it.
static func options() -> PackedByteArray:
	var data := packet(Kind.OPTIONS, 6)
	data.encode_u32(1, MAGIC)
	data[5] = PACKED_REVISION
	return data

static func supports_packed(data: PackedByteArray) -> bool:
	return data.size() == 6 and data[0] == Kind.OPTIONS and data[5] == PACKED_REVISION and data.decode_u32(1) == MAGIC

# Aim remains a separate capability, independent of the snapshot codec.
static func aim_option() -> PackedByteArray:
	var data := packet(Kind.AIM, 6)
	data.encode_u32(1, MAGIC)
	data[5] = AIM_REVISION
	return data

static func supports_aim(data: PackedByteArray) -> bool:
	return data.size() == 6 and data[0] == Kind.AIM and data[5] == AIM_REVISION and data.decode_u32(1) == MAGIC

static func _put_vector(data: PackedByteArray, offset: int, p: Vector3) -> void:
	data.encode_float(offset, p.x)
	data.encode_float(offset + 4, p.y)
	data.encode_float(offset + 8, p.z)

static func vector(data: PackedByteArray, offset: int) -> Vector3:
	return Vector3(data.decode_float(offset), data.decode_float(offset + 4), data.decode_float(offset + 8))

# Only dual weapons need one side bit. Each reliable shot is self-contained,
# including the very first one after a pickup or a spectator reconnect.
static func _paired(id: int) -> bool:
	return id == Ballistics.TWIN or id == Ballistics.DOUBLE

static func _valid_shot_shape(weapon: int, data: PackedByteArray, offset: int, length: int) -> bool:
	var paired := _paired(weapon)
	return length == 15 + 12 * Ballistics.projectile_count(weapon) + int(paired) \
			and (not paired or data[offset + length - 1] <= 1)

static func shot_parity(data: PackedByteArray) -> int:
	return int(data[-1]) if _paired(data[2]) else -1

static func shot(slot: int, start: Vector3, ends: PackedVector3Array, weapon: int, before := 0) -> PackedByteArray:
	var data := packet(Kind.SHOT, 15 + 12 * ends.size() + int(_paired(weapon)))
	if _paired(weapon):
		data[-1] = before & 1
	data[1] = slot
	data[2] = weapon
	_put_vector(data, 3, start)
	for i in ends.size():
		_put_vector(data, 15 + 12 * i, ends[i])
	return data

static func endpoints(data: PackedByteArray) -> PackedVector3Array:
	var ends := PackedVector3Array()
	if data.size() < 15 or data[1] >= TEAM_SLOTS or not Ballistics.valid_weapon(data[2]):
		return ends
	var count := Ballistics.projectile_count(data[2])
	var start := vector(data, 3)
	if not _valid_shot_shape(data[2], data, 0, data.size()) or not start.is_finite() or start.length() > 250:
		return ends
	var reach := Ballistics.shot_range(data[2])
	for i in count:
		var end := vector(data, 15 + 12 * i)
		if not end.is_finite() or start.distance_to(end) > reach + 0.001:
			return PackedVector3Array()
		ends.append(end)
	return ends

static func hurt(victim: int, attacker: int, amount: int, origin: Vector3, zone := 0, lethal := false, shield := 0, ally := false) -> PackedByteArray:
	# A juggernaut can absorb more than 255 in one shotgun volley.
	var large := amount > 100 + Ballistics.MAX_SHIELD
	var data := packet(Kind.HURT, 18 if large else 17)
	data[1] = victim
	data[2] = attacker
	data[3] = amount & 255
	if large:
		data[17] = amount >> 8
	_put_vector(data, 4, origin)
	data[16] = zone | (int(lethal) << 2) | (shield << 3) | (FRIENDLY_HIT if ally else 0)
	return data

static func hurt_amount(data: PackedByteArray) -> int:
	return data[3] | ((data[17] << 8) if data.size() == 18 else 0)

static func valid_hurt_packet(data: PackedByteArray, limit := TEAM_SLOTS) -> bool:
	if data.size() not in [17, 18] or data[0] != Kind.HURT or data[1] >= limit or data[2] >= limit:
		return false
	var amount := hurt_amount(data)
	return (data.size() == 18) == (amount > 100 + Ballistics.MAX_SHIELD) and valid_hurt(amount, data[16])

static func valid_hurt(amount: int, flags: int) -> bool:
	return amount > 0 and amount <= MAX_HP + Ballistics.MAX_SHIELD and (flags & 3) < 3 and ((flags & ~FRIENDLY_HIT) >> 3) <= SHIELD_BROKEN

# Only the recipient gets this optional notification. The balance is always
# read from snapshots, so older revision 9 clients can ignore this message.
static func income(reason: int, amount: int) -> PackedByteArray:
	return PackedByteArray([Kind.INCOME, reason, amount])

static func valid_income(data: PackedByteArray) -> bool:
	if data.size() != 3 or data[0] != Kind.INCOME or data[2] == 0:
		return false
	match data[1]:
		Ballistics.Income.KILL: return data[2] <= Ballistics.KILL_REWARD
		Ballistics.Income.ASSIST: return data[2] <= Ballistics.ASSIST_REWARD
		Ballistics.Income.RESPAWN: return data[2] <= maxi(Ballistics.RESPAWN_MIN, Ballistics.RESPAWN_REWARD)
	return false

static func equipped(life: int, weapon: int) -> PackedByteArray:
	var data := packet(Kind.EQUIPPED, 6)
	data.encode_u32(1, life)
	data[5] = weapon
	return data

static func buy(life: int, weapon: int, replacing := -1) -> PackedByteArray:
	var data := packet(Kind.BUY, 6)
	data.encode_u32(1, life)
	data[5] = weapon
	if replacing >= 0:
		data.append(replacing)
	return data

# A shield can break between two snapshots. A receipt still confirms
# the purchase without letting the client predict points or protection.
static func receipt(request: PackedByteArray, granted: bool) -> PackedByteArray:
	var data := packet(Kind.RECEIPT, 7)
	data.encode_u32(1, request.decode_u32(1))
	data[5] = request[5]
	data[6] = int(granted)
	return data

# Six magazine counts take the first word. The upper 24 gear bits and
# the 22-bit wallet follow. Decode all 24 wallet bits so nonzero padding
# is rejected by valid_gear, not silently discarded.
static func write_gear(data: PackedByteArray, offset: int, body: Runner) -> void:
	var gear := body.gear()
	data.encode_u32(offset, gear & 0xffffffff)
	data.encode_u16(offset + 4, (gear >> 32) & 0xffff)
	data.encode_u32(offset + 6, (gear >> 48) | (body.credits << CREDITS_SHIFT))

static func read_gear(data: PackedByteArray, offset: int) -> int:
	return data.decode_u32(offset) | (data.decode_u16(offset + 4) << 32) | (data[offset + 6] << 48)

static func read_credits(data: PackedByteArray, offset: int) -> int:
	return data.decode_u32(offset + 6) >> CREDITS_SHIFT

static func valid_gear(gear: int, credits: int, weapon: int, single := false, extra := 0, group := 0) -> bool:
	if not Ballistics.valid_weapon(weapon) or gear < 0 or credits < 0 or credits > Ballistics.MAX_CREDITS:
		return false
	var owned := Runner.unpack_mask(gear, extra)
	var bits := Runner.ROUNDS_AT + 5 * maxi(0, Ballistics.WEAPON_COUNT - Ballistics.BLADE)
	if extra < 0 or (extra & ~(Runner.TRIGGER_BIT | Runner.CHAMBER_BIT | Runner.SALVO_BITS | Runner.Peek.BITS)) >> bits or owned & ~Ballistics.ALL_WEAPONS:
		return false
	if ((gear >> Runner.TIMER_SHIFT) & 63) > _max_cooldown:
		return false
	if ((gear >> Runner.SHIELD_SHIFT) & 63) > Ballistics.MAX_SHIELD or (gear >> Runner.SPIN_SHIFT) > Ballistics.RAMP_MAX:
		return false
	if (extra & Runner.Peek.BITS) == Runner.Peek.BITS or (extra & Runner.Peek.BITS and not Ballistics.supports_aim(weapon)):
		return false
	var salvo := (extra >> Runner.SALVO_SHIFT) & 3
	if salvo and (weapon != Ballistics.TRIDENT or salvo > 2 or salvo > Runner.unpack_ammo(gear, extra, weapon)):
		return false
	if extra & Runner.CHAMBER_BIT:
		if owned != (Ballistics.STARTER_MASK | Ballistics.BLADE_MASK) or credits or (gear >> Runner.SHIELD_SHIFT) \
				or Runner.unpack_ammo(gear, extra, Ballistics.PISTOL) > 1:
			return false
	var active := 1 << (weapon - 1)
	if single:
		if owned != active or credits or ((gear >> Runner.SHIELD_SHIFT) & 63):
			return false
	elif group:
		if (owned & ~group) or not (owned & active):
			return false
	elif not (owned & (Ballistics.STARTER_MASK | (1 << (Ballistics.JUDGE - 1)) | (1 << (Ballistics.TWIN - 1)))) or not (owned & active):
		return false
	for i in Ballistics.RIVET:
		var mask := 127 if i + 1 == Ballistics.RIVET else 31
		if ((gear >> (5 * i)) & mask) > Ballistics.capacity(i + 1):
			return false
	if extra:
		for id in range(Ballistics.JUDGE, Ballistics.WEAPON_COUNT + 1):
			if Runner.unpack_ammo(gear, extra, id) < 0:
				return false
	return true

static func input_flags(cmd: Command, body: Runner, allow_aim: bool) -> int:
	var flags := int(cmd.shoot) | (int(cmd.crouch) << 1) | (int(cmd.jump) << 2) | (int(cmd.sprint) << 3)
	return flags | (((body.weapon - 1) & 3) << 4) | (int(cmd.reload) << 6) | (int(allow_aim and cmd.aim) << 7)

static func input_frame(cmd: Command, body: Runner, seen_tick: int, allow_aim := false) -> PackedByteArray:
	var data := packet(input_flags(cmd, body, allow_aim), INPUT_BYTES)
	var move := cmd.move.limit_length()
	data.encode_float(1, move.x)
	data.encode_float(5, move.y)
	data.encode_float(9, body.yaw)
	data.encode_float(13, body.pitch)
	data.encode_u32(17, seen_tick)
	data[21] = ((body.weapon - 1) >> 2) | (128 if allow_aim and cmd.aim and cmd.peek else 0)
	return data

static func inputs(life: int, sequence: int, frames: Array[PackedByteArray]) -> PackedByteArray:
	var data := packet(Kind.INPUT, 9)
	data.encode_u32(1, life)
	data.encode_u32(5, sequence)
	for frame in frames:
		data.append_array(frame)
	return data

static func decode_input(data: PackedByteArray, offset: int, allow_aim := false) -> Command:
	if offset < 0 or offset + INPUT_BYTES > data.size():
		return null
	var flags := data[offset]
	var high := data[offset + 21]
	if high & 124 or (high & 128 and not (flags & 128)):
		return null
	var weapon := 1 + ((flags >> 4) & 3) + ((high & 3) << 2)
	if not Ballistics.valid_weapon(weapon):
		return null
	var move := Vector2(data.decode_float(offset + 1), data.decode_float(offset + 5))
	var angles := Vector2(data.decode_float(offset + 9), data.decode_float(offset + 13))
	if (not allow_aim and flags > 127) or not move.is_finite() or not angles.is_finite():
		return null
	if move.length_squared() > 1.01 or absf(angles.x) > PI + 0.001 or absf(angles.y) > 1.5:
		return null
	var cmd := Command.new()
	cmd.move = move.limit_length()
	# Absolute view and weapon choice survive lost packets and rapid turns.
	cmd.look = angles
	cmd.switch_to = weapon
	cmd.reload = bool(flags & 64)
	cmd.aim = bool(flags & 128)
	cmd.peek = bool(high & 128)
	cmd.shoot = bool(flags & 1)
	cmd.crouch = bool(flags & 2)
	cmd.jump = bool(flags & 4)
	cmd.sprint = bool(flags & 8)
	return cmd

static func state(tick: int, fighters: Array, scores: Array[int] = []) -> PackedByteArray:
	var teams := not scores.is_empty()
	var data := packet(Kind.STATE, 5 + PLAYER_BYTES * fighters.size() + (8 if teams else 0))
	data.encode_u32(1, tick)
	var i := 5
	for fighter in fighters:
		var body: Runner = fighter.body
		data[i] = fighter.slot
		data[i + 1] = int(body.crouched) | (int(body.is_on_floor()) << 1) | ((body.weapon - 1) << 2)
		if teams and fighter.bot:
			data[i + 1] |= 64
		data[i + 2] = body.hp & 255
		data[i + 60] = body.hp >> 8
		data.encode_u64(i + 61, body.extra_gear())
		data.encode_u16(i + 3, mini(fighter.kills, 65535))
		data.encode_u16(i + 5, mini(fighter.deaths, 65535))
		data.encode_u32(i + 7, fighter.life)
		data.encode_u32(i + 11, fighter.ack)
		data.encode_u16(i + 15, roundi(fighter.respawn * 1000))
		_put_vector(data, i + 17, body.position)
		_put_vector(data, i + 29, body.velocity)
		data.encode_float(i + 41, body.yaw)
		data.encode_float(i + 45, body.pitch)
		data[i + 49] = body.reload_ticks
		write_gear(data, i + 50, body)
		i += PLAYER_BYTES
	if teams:
		data.encode_u32(i, scores[0])
		data.encode_u32(i + 4, scores[1])
	return data

static func players(data: PackedByteArray, party := false, single := false, group := 0) -> Array:
	# A party is negotiated out of band. Never infer a partial room from a truncated old snapshot.
	if party and (data.size() < 13 + PLAYER_BYTES or data.size() > TEAM_STATE_BYTES or (data.size() - 13) % PLAYER_BYTES):
		return []
	var teams := party or data.size() == TEAM_STATE_BYTES
	if not teams and data.size() not in [5 + PLAYER_BYTES, 5 + PLAYER_BYTES * 2]:
		return []
	if data[0] != Kind.STATE:
		return []
	var result := []
	var seen := 0
	var limit := TEAM_SLOTS if teams else 2
	var end := data.size() - (8 if teams else 0)
	for i in range(5, end, PLAYER_BYTES):
		var pos := vector(data, i + 17)
		var vel := vector(data, i + 29)
		var yaw := data.decode_float(i + 41)
		var pitch := data.decode_float(i + 45)
		var flags := data[i + 1]
		var slot := data[i]
		var hp := data[i + 2] | (data[i + 60] << 8)
		if slot >= limit or flags > (127 if teams else 63) or hp > (MAX_HP if party else 100) or not pos.is_finite() or not vel.is_finite():
			return []
		if not is_finite(yaw) or not is_finite(pitch) or pos.length() > 250 or vel.length() > 100:
			return []
		var weapon := 1 + ((flags >> 2) & 15)
		var remaining := data[i + 49]
		var gear := read_gear(data, i + 50)
		var credits := read_credits(data, i + 50)
		var extra := data.decode_u64(i + 61)
		if not valid_gear(gear, credits, weapon, single and party, extra, group if hp and party else 0) or remaining > Ballistics.reload_duration(weapon) or (hp == 0 and remaining):
			return []
		if seen & (1 << slot):
			return []
		seen |= 1 << slot
		result.append({
			"tick": data.decode_u32(1),
			"slot": slot, "team": side(slot) if teams else -1, "bot": bool(flags & 64),
			"crouched": bool(flags & 1), "grounded": bool(flags & 2),
			"weapon": weapon, "reload_ticks": remaining, "gear": gear, "credits": credits,
			"extra": extra, "peek": Runner.Peek.unpack(extra), "ammo": Runner.unpack_ammo(gear, extra, weapon),
			"hp": hp, "kills": data.decode_u16(i + 3),
			"deaths": data.decode_u16(i + 5), "life": data.decode_u32(i + 7),
			"ack": data.decode_u32(i + 11), "respawn": data.decode_u16(i + 15) / 1000.0,
			"position": pos, "velocity": vel, "yaw": yaw, "pitch": pitch,
		})
	return result
