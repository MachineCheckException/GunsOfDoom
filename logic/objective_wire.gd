extends RefCounted
## Low-rate room state that also travels in a reconnect snapshot. Lengths
## and slot masks are bounded independently of the gameplay mode.
const Wire = preload("res://logic/net_wire.gd")
const SLOTS := Wire.TEAM_SLOTS
const MAX_BYTES := 920
const FIXED := 58
const BITS := ["yellow", "wounded", "out", "frozen", "melee"]
const COUNTS := ["points", "revives"]
const LABELS := ["title", "detail", "reason"]
const TEXT := [60, 110, 82]
const SPOTS := 6

static func pack(state: Dictionary) -> PackedByteArray:
	var obj: Dictionary = state.get("objective", {})
	var data := PackedByteArray()
	if obj.is_empty():
		return data
	data.resize(FIXED)
	for i in BITS.size():
		var mask: int = obj.get(BITS[i], 0)
		if mask < 0 or mask >> SLOTS:
			return PackedByteArray()
		data.encode_u64(i * 8, mask)
	data[40] = int(obj.get("sides", false))
	data[41] = 1 + obj.get("star", -1)
	data[42] = int(obj.get("stage", 0))
	data[43] = 1 + obj.get("carrier", -1)
	data.encode_u32(44, obj.get("until", 0))
	data.encode_u16(48, obj.get("progress", 0))
	data.encode_u16(50, obj.get("total", 0))
	for i in LABELS.size():
		var text: PackedByteArray = obj.get(LABELS[i], "").to_utf8_buffer()
		if text.size() > TEXT[i]:
			return PackedByteArray()
		data[52 + i] = text.size()
		data.append_array(text)
	for i in COUNTS.size():
		var stats: Dictionary = obj.get(COUNTS[i], {})
		if stats.size() > SLOTS:
			return PackedByteArray()
		data[55 + i] = stats.size()
		for slot: int in stats:
			if slot < 0 or slot >= SLOTS or stats[slot] < 0 or stats[slot] > 65535:
				return PackedByteArray()
			data.append(slot)
			data.append(stats[slot] & 255)
			data.append(stats[slot] >> 8)
	var marks: Array = obj.get("marks", [])
	if marks.size() > SPOTS:
		return PackedByteArray()
	data[57] = marks.size()
	for point: Vector3 in marks:
		var at := data.size()
		data.resize(at + 12)
		data.encode_float(at, point.x)
		data.encode_float(at + 4, point.y)
		data.encode_float(at + 8, point.z)
	return data

static func unpack(data: PackedByteArray) -> Dictionary:
	if data.size() < FIXED or data.size() > MAX_BYTES or data[40] > 1 or data[41] > SLOTS \
			or data[43] > SLOTS or data[57] > SPOTS:
		return {}
	var obj := {"sides": bool(data[40]), "star": data[41] - 1, "stage": data[42], "carrier": data[43] - 1,
			"until": data.decode_u32(44), "progress": data.decode_u16(48), "total": data.decode_u16(50)}
	for i in BITS.size():
		var mask := data.decode_u64(i * 8)
		if mask < 0 or mask >> SLOTS:
			return {}
		obj[BITS[i]] = mask
	var at := FIXED
	for i in LABELS.size():
		var size := data[52 + i]
		if size > TEXT[i] or at + size > data.size():
			return {}
		var bytes := data.slice(at, at + size)
		if bytes.has(0):
			return {}
		var text := bytes.get_string_from_utf8()
		if text.to_utf8_buffer() != bytes:
			return {}
		obj[LABELS[i]] = text
		at += size
	for i in COUNTS.size():
		var size := data[55 + i]
		if size > SLOTS or at + 3 * size > data.size():
			return {}
		var stats := {}
		for n in size:
			var slot := data[at]
			if slot >= SLOTS or stats.has(slot):
				return {}
			stats[slot] = data.decode_u16(at + 1)
			at += 3
		obj[COUNTS[i]] = stats
	if at + 12 * data[57] != data.size():
		return {}
	var points: Array[Vector3] = []
	for n in data[57]:
		var pos := Vector3(data.decode_float(at), data.decode_float(at + 4), data.decode_float(at + 8))
		if not pos.is_finite() or pos.length() > 250:
			return {}
		points.append(pos)
		at += 12
	obj.marks = points
	return {"objective": obj}

static func apply(state: Dictionary) -> void:
	if not state.has("objective"):
		return
	var obj: Dictionary = state.objective
	for row: Dictionary in state.players:
		if obj.sides:
			row.team = (obj.yellow >> row.slot) & 1
		if not obj.points.is_empty():
			row.objective = obj.points.get(row.slot, 0)
		if not obj.revives.is_empty():
			row.revives = obj.revives.get(row.slot, 0)
