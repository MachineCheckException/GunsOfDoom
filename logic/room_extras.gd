extends RefCounted
## Low-rate room extensions live behind a presence bit. Each block owns a
## distinct key set and validates its own bounded fields before merge.
const BLOCKS := [preload("res://logic/series_wire.gd"), preload("res://logic/objective_wire.gd"),
		preload("res://logic/tournament_wire.gd")]

static func append(data: PackedByteArray, state: Dictionary) -> bool:
	var start := data.size()
	for i in BLOCKS.size():
		var block: PackedByteArray = BLOCKS[i].pack(state)
		if block.is_empty():
			continue
		var at := data.size()
		data.resize(at + 3)
		data[at] = i
		data.encode_u16(at + 1, block.size())
		data.append_array(block)
	return data.size() != start

static func read(data: PackedByteArray, at: int, state: Dictionary) -> bool:
	if at >= data.size():
		return false
	var previous := -1
	while at < data.size():
		if at + 3 > data.size():
			return false
		var id := data[at]
		var length := data.decode_u16(at + 1)
		at += 3
		if id <= previous or id >= BLOCKS.size() or not length or length > BLOCKS[id].MAX_BYTES or at + length > data.size():
			return false
		var info: Dictionary = BLOCKS[id].unpack(data.slice(at, at + length))
		if info.is_empty():
			return false
		for field: String in info:
			if state.has(field):
				return false
		state.merge(info)
		previous = id
		at += length
	return true
