extends RefCounted
## Reliable edges only. Throw requests cannot specify a transform, price,
## elapsed fuse, target or damage. The slot revision guards a replacement
## and the life guards revival. Shots use their own, separate id namespace.
const Net = preload("res://logic/net_wire.gd")
const Gear = preload("res://logic/ordnance.gd")
enum { BUY = 1, USE, SLOT, EVENT, SYNC, BLIND, RECLAIM }
enum { CURRENT, PURCHASED, CONSUMED, DECLINED, HEALING, INTERRUPTED, RECOVERED }
const Frame = preload("res://logic/net_frame.gd")
const ROW := 31
const LIMIT := Gear.CAP + 2 * Net.TEAM_SLOTS
const SYNC_MAX_BYTES := 5 + 3 + LIMIT * ROW
const PROJECTILES := [Gear.BOLT, Gear.HAMMER, Gear.FRAG, Gear.SMOKE, Gear.FLASH, Gear.KNIFE, Gear.FIRE]

static func request(op: int, life: int, serial: int, kind: int) -> PackedByteArray:
	var data := Net.packet(Net.Kind.DEVICE, 9)
	data[1] = op
	data.encode_u32(2, life)
	data.encode_u16(6, serial)
	data[8] = kind
	return data

static func knife_request(life: int, serial: int, id: int) -> PackedByteArray:
	if id <= 0 or id > 65535:
		return PackedByteArray()
	var data := request(RECLAIM, life, serial, Gear.KNIFE)
	data.resize(11)
	data.encode_u16(9, id)
	return data

static func action(data: PackedByteArray, life: int) -> Dictionary:
	if data.size() not in [9,11] or data[0] != Net.Kind.DEVICE or data[1] not in [BUY, USE, RECLAIM] \
			or data.decode_u32(2) != life or not life or data[8] < Gear.FRAG or data[8] > Gear.BARRIER:
		return {}
	if data[1] == RECLAIM and data[8] == Gear.KNIFE:
		if data.size() != 11 or not data.decode_u16(9):
			return {}
		return {"op": RECLAIM, "serial":data.decode_u16(6), "kind":Gear.KNIFE, "id":data.decode_u16(9)}
	if data.size() != 9:
		return {}
	return {"op": data[1], "serial": data.decode_u16(6), "kind": data[8]}

static func inventory(life: int, serial: int, kind: int, reason := CURRENT, duration := 0) -> PackedByteArray:
	var data := request(SLOT, life, serial, kind)
	data.resize(12)
	data[9] = reason
	data.encode_u16(10, duration)
	return data

static func flash(ticks: int) -> PackedByteArray:
	var data := Net.packet(Net.Kind.DEVICE, 4)
	data[1] = BLIND
	data.encode_u16(2, ticks)
	return data

static func event(record: Dictionary) -> PackedByteArray:
	return pack([record], false)

static func pack(records: Array, whole := true) -> PackedByteArray:
	if records.size() > LIMIT or (not whole and records.size() != 1):
		return PackedByteArray()
	var data := Net.packet(Net.Kind.DEVICE, 3 + ROW * records.size())
	data[1] = SYNC if whole else EVENT
	data[2] = records.size()
	var p := 3
	for r: Dictionary in records:
		data[p] = r.op
		data.encode_u16(p + 1, r.id)
		data[p + 3] = r.kind
		data[p + 4] = r.owner + 1
		data.encode_u16(p + 5, maxi(0, r.ticks))
		for axis in 3:
			data.encode_float(p + 7 + 4 * axis, r.pos[axis])
			data.encode_float(p + 19 + 4 * axis, r.vel[axis])
		p += ROW
	return data

# A small sync remains a single reliable DEVICE. Larger snapshots use
# the frame assembler, isolated from room and movement state. The tick
# tags the whole envelope, including the nested packet type.
static func sync_packets(records: Array, tick: int) -> Array[PackedByteArray]:
	var data := pack(records)
	if data.is_empty():
		return []
	if data.size() <= Net.PACKET_LIMIT:
		return [data]
	var envelope := Net.packet(Net.Kind.DEVICE, 5)
	envelope.encode_u32(1, tick)
	envelope.append_array(data)
	return Frame.packets(envelope, Net.Kind.DEVICE_PART)

var _assembly := Frame.Assembly.new()
var _last_sync := -1

func receive(data: PackedByteArray) -> Dictionary:
	if data.is_empty() or data.size() > Net.PACKET_LIMIT:
		return {}
	if data[0] != Net.Kind.DEVICE_PART:
		return unpack(data)
	var full := _assembly.accept(data, _last_sync, Net.Kind.DEVICE_PART, Net.Kind.DEVICE, SYNC_MAX_BYTES)
	if full.is_empty() or full[6] != SYNC:
		return {}
	var state := unpack(full.slice(5))
	if not state.is_empty():
		_last_sync = full.decode_u32(1)
	return state

static func unpack(data: PackedByteArray) -> Dictionary:
	if data.size() < 3 or data[0] != Net.Kind.DEVICE:
		return {}
	var op := data[1]
	if op == BLIND:
		if data.size() != 4 or data.decode_u16(2) > Gear.FLASH_LIMIT:
			return {}
		return {"op": op, "ticks": data.decode_u16(2)}
	if op == SLOT:
		if data.size() != 12 or not data.decode_u32(2) or data[9] > RECOVERED or data.decode_u16(10) > 2 * Gear.HZ \
				or (data[8] and (data[8] < Gear.FRAG or data[8] > Gear.BARRIER)):
			return {}
		return {"op": op, "life": data.decode_u32(2), "serial": data.decode_u16(6),
				"kind": data[8], "reason": data[9], "ticks": data.decode_u16(10)}
	var count := data[2]
	if op not in [SYNC, EVENT] or (op == EVENT and count != 1) or count > LIMIT or data.size() != 3 + count * ROW:
		return {}
	var records: Array[Dictionary] = []
	var keys := {}
	var p := 3
	for i in count:
		var step := data[p]
		var id := data.decode_u16(p + 1)
		var kind := data[p + 3]
		var owner := data[p + 4] - 1
		var time := data.decode_u16(p + 5)
		var fixed := kind in [Gear.MINE, Gear.BARRIER]
		var key := id + (65536 if fixed else 0)
		if not id or keys.has(key) or owner >= Net.TEAM_SLOTS or time > 2100 \
				or step < Gear.SPAWN or step > Gear.CLEAR or (op == SYNC and step not in [Gear.SPAWN, Gear.FIELD]):
			return {}
		if fixed:
			if step not in [Gear.FIELD, Gear.CLEAR, Gear.END]:
				return {}
		elif kind not in PROJECTILES or owner < 0:
			return {}
		keys[key] = true
		var pos := Vector3.ZERO
		var vel := Vector3.ZERO
		for axis in 3:
			pos[axis] = data.decode_float(p + 7 + 4 * axis)
			vel[axis] = data.decode_float(p + 19 + 4 * axis)
		if not pos.is_finite() or not vel.is_finite() or pos.length_squared() > 1024.0 * 1024.0 or vel.length_squared() > 256.0 * 256.0:
			return {}
		records.append({"op": step, "id": id, "kind": kind, "owner": owner, "ticks": time, "pos": pos, "vel": vel})
		p += ROW
	return {"op": op, "records": records}
