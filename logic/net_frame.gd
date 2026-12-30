extends RefCounted
## An independent snapshot for clients that negotiated packed updates. Nothing
## depends on a previous roster, baseline or delta reaching the phone.
const Wire = preload("res://logic/net_wire.gd")
const Runner = preload("res://logic/runner.gd")
const HEADER := 6
const BASE := 15
const HUMAN_BYTES := 4 + Wire.GEAR_BYTES # Input ACK, equipment and wallet.
const MAX_RECORD := BASE + 4 + HUMAN_BYTES + 1 + 4 + 6 + 10 # Long life, timer, wide stats, velocity.
const SCALE := 256.0
const YAW := 32767.0 / PI
const PITCH := 32767.0 / (PI * 0.5)
const PLANAR := 1
const VERTICAL := 2
const STATS := 4
const WIDE_STATS := 8
const WEAPON_HIGH := 16
const SLOT_HIGH := 96
const TEAMS := 128
# Leave room for ENet and UDP overhead. Only unusually large rosters, such
# as sixty moving humans or a full-precision fallback, need multiple parts.
const PACKET_LIMIT := Wire.PACKET_LIMIT
const PART_HEADER := 8
const CHUNK := PACKET_LIMIT - PART_HEADER

static func encode(tick: int, fighters: Array, scores: Array[int]) -> PackedByteArray:
	var teams := not scores.is_empty()
	var data := Wire.packet(Wire.Kind.FRAME, HEADER + MAX_RECORD * fighters.size() + (8 if teams else 0))
	data.encode_u32(1, tick)
	data[5] = fighters.size() | (TEAMS if teams else 0)
	var i := HEADER
	for f in fighters:
		var body: Runner = f.body
		var p := body.position
		var v := body.velocity
		# Larger future maps can always fall back to the full-precision format.
		if absf(p.x) >= 127.99 or absf(p.y) >= 127.99 or absf(p.z) >= 127.99 \
				or v.length_squared() >= 9999.0 or absf(body.yaw) > PI + 0.00001 \
				or absf(body.pitch) > PI * 0.5 or f.respawn * Wire.HZ > 255:
			return Wire.state(tick, fighters, scores)
		var bot: bool = teams and f.bot
		var more := 0 if bot else body.extra_gear()
		var extended := more != 0 or body.weapon >= 8 or body.hp > 100
		var code := 7 if extended else body.weapon - 1
		data[i] = ((f.slot & 15) << 4) | int(body.crouched) | (int(body.is_on_floor()) << 1) | ((code & 1) << 2) | (int(bot) << 3)
		data[i + 1] = (body.hp if body.hp <= 100 else 0) | (128 if body.reload_ticks else 0)
		var flags_at := i + 2
		# Bits 5–6 extend the slot. Weapon bits 1 and 2 live in bits 7 and 4.
		var flags: int = ((f.slot >> 4) << 5) | ((code & 2) << 6)
		if code & 4:
			flags |= WEAPON_HIGH
		# Life zero is reserved as the escape for long matches.
		data.encode_u16(i + 3, f.life if f.life <= 65535 else 0)
		data.encode_s16(i + 5, roundi(p.x * SCALE))
		data.encode_s16(i + 7, roundi(p.y * SCALE))
		data.encode_s16(i + 9, roundi(p.z * SCALE))
		data.encode_s16(i + 11, roundi(body.yaw * YAW))
		data.encode_s16(i + 13, roundi(body.pitch * PITCH))
		i += BASE
		# Code 7 escapes into an item number, optional wide health, and a
		# canonical little-endian tail. Unmodified six-gun kits cost zero.
		if extended:
			var start := i
			i += 1
			var width := 0
			while more:
				data[i] = more & 255
				width += 1
				more >>= 8
				i += 1
			data[start] = body.weapon | (width << 4)
			if body.hp > 100:
				data[start] |= 128
				data.encode_u16(i, body.hp)
				i += 2
		if f.life > 65535:
			data.encode_u32(i, f.life)
			i += 4
		if not bot:
			data.encode_u32(i, f.ack)
			Wire.write_gear(data, i + 4, body)
			i += HUMAN_BYTES
		if body.reload_ticks:
			data[i] = body.reload_ticks
			i += 1
		elif body.hp == 0:
			data[i] = clampi(roundi(f.respawn * Wire.HZ), 0, 255)
			i += 1
		if f.kills > 255 or f.deaths > 255:
			flags |= WIDE_STATS
			data.encode_u16(i, mini(f.kills, 65535))
			data.encode_u16(i + 2, mini(f.deaths, 65535))
			i += 4
		elif f.kills or f.deaths:
			flags |= STATS
			data[i] = f.kills
			data[i + 1] = f.deaths
			i += 2
		if v.x != 0.0 or v.z != 0.0:
			flags |= PLANAR
			data.encode_s16(i, roundi(v.x * SCALE))
			data.encode_s16(i + 2, roundi(v.z * SCALE))
			i += 4
		if v.y != 0.0:
			flags |= VERTICAL
			data.encode_s16(i, roundi(v.y * SCALE))
			i += 2
		data[flags_at] = flags
	if teams:
		data.encode_u32(i, scores[0])
		data.encode_u32(i + 4, scores[1])
		i += 8
	data.resize(i)
	return data

static func players(data: PackedByteArray, party := false, single := false, group := 0) -> Array:
	if data.size() < HEADER or data[0] != Wire.Kind.FRAME:
		return []
	var teams := bool(data[5] & TEAMS)
	var count := data[5] & 127
	if party:
		if not teams or count < 1 or count > Wire.TEAM_SLOTS:
			return []
	elif (teams and count != Wire.TEAM_SLOTS) or (not teams and count not in [1, 2]):
		return []
	var end := data.size() - (8 if teams else 0)
	if end < HEADER + count * BASE or end > HEADER + count * MAX_RECORD:
		return []
	var tick := data.decode_u32(1)
	var limit := Wire.TEAM_SLOTS if teams else 2
	var seen := 0
	var i := HEADER
	var result := []
	for n in count:
		if i + BASE > end:
			return []
		var tag := data[i]
		var flags := data[i + 2]
		var slot := (tag >> 4) | ((flags & SLOT_HIGH) >> 1)
		var bot := bool(tag & 8)
		var weapon := 1 + ((tag >> 2) & 1) + ((flags >> 6) & 2) + ((flags & WEAPON_HIGH) >> 2)
		var hp := data[i + 1] & 127
		var reloading := bool(data[i + 1] & 128)
		var cursor := i + BASE
		var more := 0
		if weapon == 8:
			if cursor >= end:
				return []
			var tag2 := data[cursor]
			cursor += 1
			weapon = tag2 & 15
			var width := (tag2 >> 4) & 7
			if (bot and width) or cursor + width > end or (width and not data[cursor + width - 1]):
				return []
			for j in width:
				more |= data[cursor + j] << (j * 8)
			cursor += width
			if tag2 & 128:
				if not party or hp or cursor + 2 > end:
					return []
				hp = data.decode_u16(cursor)
				cursor += 2
				if hp <= 100 or hp > Wire.MAX_HP:
					return []
			elif not width and weapon < 8:
				return []
		if not Wire.Ballistics.valid_weapon(weapon) or (data[i + 1] & 127) > 100:
			return []
		if slot >= limit or (seen & (1 << slot)) or (bot and not teams):
			return []
		if (hp == 0 and reloading) or ((flags & STATS) and (flags & WIDE_STATS)):
			return []
		seen |= 1 << slot
		# Validate the complete variable tail BEFORE decoding any optional field.
		var life := data.decode_u16(i + 3)
		var extra := 0 if bot else HUMAN_BYTES
		extra += int(hp == 0 or reloading) + (4 if life == 0 else 0)
		extra += (4 if flags & WIDE_STATS else 2 if flags & STATS else 0)
		extra += (4 if flags & PLANAR else 0) + (2 if flags & VERTICAL else 0)
		if cursor + extra > end:
			return []
		var pos := Vector3(data.decode_s16(i + 5), data.decode_s16(i + 7), data.decode_s16(i + 9)) / SCALE
		var yaw := data.decode_s16(i + 11) / YAW
		var pitch := data.decode_s16(i + 13) / PITCH
		i = cursor
		if life == 0:
			life = data.decode_u32(i)
			if life <= 65535:
				return []
			i += 4
		var ack := 0
		var gear := 0
		var credits := 0
		if not bot:
			ack = data.decode_u32(i)
			gear = Wire.read_gear(data, i + 4)
			credits = Wire.read_credits(data, i + 4)
			if not Wire.valid_gear(gear, credits, weapon, single and party, more, group if hp and party else 0):
				return []
			i += HUMAN_BYTES
		var respawn := 0.0
		var remaining := 0
		if reloading:
			remaining = data[i]
			if remaining == 0 or remaining > Wire.Ballistics.reload_duration(weapon):
				return []
			i += 1
		elif hp == 0:
			respawn = data[i] / Wire.HZ
			i += 1
		var kills := 0
		var deaths := 0
		if flags & WIDE_STATS:
			kills = data.decode_u16(i)
			deaths = data.decode_u16(i + 2)
			i += 4
		elif flags & STATS:
			kills = data[i]
			deaths = data[i + 1]
			i += 2
		var v := Vector3.ZERO
		if flags & PLANAR:
			v.x = data.decode_s16(i) / SCALE
			v.z = data.decode_s16(i + 2) / SCALE
			i += 4
		if flags & VERTICAL:
			v.y = data.decode_s16(i) / SCALE
			i += 2
		if v.length_squared() > 10000.0 or life == 0:
			return []
		result.append({
			"tick": tick, "slot": slot, "team": Wire.side(slot) if teams else -1, "bot": bot,
			"crouched": bool(tag & 1), "grounded": bool(tag & 2), "weapon": weapon,
			"gear": gear, "extra": more, "peek": Runner.Peek.unpack(more), "credits": credits, "reload_ticks": remaining,
			"ammo": -1 if bot else Runner.unpack_ammo(gear, more, weapon),
			"hp": hp, "kills": kills, "deaths": deaths, "life": life, "ack": ack, "respawn": respawn,
			"position": pos, "velocity": v, "yaw": yaw, "pitch": pitch,
		})
	return result if i == end else []

# Keep the normal path allocation-free apart from the one-element array.
# Every part belongs to one independent snapshot. A lost part never delays
# the next tick or leaves a half-updated scoreboard on the client.
static func packets(frame: PackedByteArray, kind: int = Wire.Kind.PART) -> Array[PackedByteArray]:
	var result: Array[PackedByteArray] = []
	if frame.size() <= PACKET_LIMIT:
		result.append(frame)
		return result
	var tick := frame.decode_u32(1)
	for offset in range(0, frame.size(), CHUNK):
		var part := Wire.packet(kind, PART_HEADER)
		part.encode_u32(1, tick)
		part.encode_u16(5, frame.size())
		part[7] = result.size()
		part.append_array(frame.slice(offset, offset + CHUNK))
		result.append(part)
	return result

class Assembly:
	var _tick := -1
	var _length := 0
	var _mask := 0
	var _parts: Array[PackedByteArray] = []

	func accept(part: PackedByteArray, last_tick: int, kind: int = Wire.Kind.PART, expected := -1,
			max_bytes := Wire.TEAM_STATE_BYTES) -> PackedByteArray:
		if part.size() <= PART_HEADER or part.size() > PACKET_LIMIT or part[0] != kind:
			return PackedByteArray()
		var at := part.decode_u32(1)
		var size := part.decode_u16(5)
		var index := part[7]
		var start := index * CHUNK
		if at <= last_tick or at < _tick or size <= PACKET_LIMIT or size > max_bytes \
				or start >= size or part.size() != PART_HEADER + mini(size - start, CHUNK):
			return PackedByteArray()
		if at != _tick:
			_tick = at
			_length = size
			_mask = 0
			_parts.resize(ceili(float(size) / CHUNK))
		if size != _length or (_mask & (1 << index)):
			return PackedByteArray()
		_parts[index] = part.slice(PART_HEADER)
		_mask |= 1 << index
		if _mask != (1 << _parts.size()) - 1:
			return PackedByteArray()
		var data := PackedByteArray()
		for chunk in _parts:
			data.append_array(chunk)
		if data.decode_u32(1) != at:
			return PackedByteArray()
		if (data[0] != expected if expected >= 0 else data[0] not in [Wire.Kind.FRAME, Wire.Kind.STATE]):
			return PackedByteArray()
		return data
