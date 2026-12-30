extends RefCounted
## Reliable presentation events. Each batch belongs to one match tick and
## round. A spawn generation guards each actor referenced by an event.
const Wire = preload("res://logic/net_wire.gd")
const HEADER := 13 # type, sequence, tick, round
const WAIT_LIMIT := 32
const EVENTS := [Wire.Kind.SHOT, Wire.Kind.HURT, Wire.Kind.FRAG, Wire.Kind.INCOME]

static func first(raw: PackedByteArray) -> int:
	match raw[0]:
		Wire.Kind.FRAG: return raw[5]
		Wire.Kind.INCOME: return -1 # the private recipient
	return raw[1]

static func second(raw: PackedByteArray) -> int:
	match raw[0]:
		Wire.Kind.FRAG: return raw[6] - 1
		Wire.Kind.HURT: return raw[2]
	return -1

# Backlog, simulation and recipient accounting all use the same clock.
# A caller flushes first if a new tick or record would overrun the MTU.
static func append(batch: PackedByteArray, raw: PackedByteArray, at: int, round_id: int,
		lives: PackedInt64Array, private_slot := -1) -> bool:
	var a := private_slot if raw[0] == Wire.Kind.INCOME else first(raw)
	var b := second(raw)
	var block := raw.size() + (5 if b < 0 else 9)
	if batch.is_empty():
		batch.resize(HEADER)
		batch[0] = Wire.Kind.COMBAT
		batch.encode_u32(5, at)
		batch.encode_u32(9, round_id)
	elif batch.size() + block > Wire.PACKET_LIMIT or batch.decode_u32(5) != at or batch.decode_u32(9) != round_id:
		return false
	batch.append(raw.size())
	batch.append_array(raw)
	var cursor := batch.size()
	batch.resize(cursor + (4 if b < 0 else 8))
	batch.encode_u32(cursor, lives[a])
	if b >= 0:
		batch.encode_u32(cursor + 4, lives[b])
	return true

var _last := 0
var _lives := PackedInt64Array()
var _pending: Array[Dictionary] = []

func _init() -> void:
	_lives.resize(Wire.TEAM_SLOTS)

func observe(roster: Array, local: int, deliver: Callable) -> void:
	for item in roster:
		_lives[item.slot] = item.life
	if _pending.is_empty():
		return
	var old := _pending
	_pending = []
	for line in old:
		_forward(line.payload, line.a, line.b, local, deliver)

func _forward(raw: PackedByteArray, life_a: int, life_b: int, local: int, deliver: Callable) -> void:
	var a := local if raw[0] == Wire.Kind.INCOME else first(raw)
	var b := second(raw)
	# Remote inputs may precede the first movement update. Never replay an
	# earlier occupant's animations on a more recent occupant of that slot.
	if life_a < _lives[a] or (b >= 0 and life_b < _lives[b]):
		return
	if (a == local and life_a > _lives[local]) or (b == local and life_b > _lives[local]):
		# A spawn payout often overtakes the unreliable movement frame.
		if _pending.size() == WAIT_LIMIT:
			_pending.pop_front()
		_pending.append({"payload": raw, "a": life_a, "b": life_b})
		return
	deliver.call(raw)

static func valid(raw: PackedByteArray) -> bool:
	match raw[0]:
		Wire.Kind.SHOT: return not Wire.endpoints(raw).is_empty()
		Wire.Kind.HURT:
			return Wire.valid_hurt_packet(raw) and Wire.vector(raw, 4).length_squared() < 62500.0
		Wire.Kind.FRAG: return Wire.valid_frag(raw, Wire.TEAM_SLOTS)
		Wire.Kind.INCOME: return Wire.valid_income(raw)
	return false

func receive(batch: PackedByteArray, local: int, round_id: int, start: int, deliver: Callable) -> bool:
	if local < 0 or local >= Wire.TEAM_SLOTS or batch.size() <= HEADER or batch.size() > Wire.PACKET_LIMIT \
			or batch[0] != Wire.Kind.COMBAT or batch.decode_u32(9) != round_id or batch.decode_u32(5) < start:
		return false
	var seq := batch.decode_u32(1)
	var gap := (seq - _last) & 0xffffffff
	if not seq or (_last and (gap == 0 or gap >= 0x80000000)):
		return false
	var bodies: Array[PackedByteArray] = []
	var cursor := HEADER
	# Validate the complete frame before emitting any sound or HUD effect.
	while cursor < batch.size():
		var length := batch[cursor]
		cursor += 1
		if length < 3 or cursor + length + 4 > batch.size():
			return false
		var raw := batch.slice(cursor, cursor + length)
		if not valid(raw) or (raw[0] == Wire.Kind.FRAG and raw.decode_u32(1) != batch.decode_u32(5)):
			return false
		cursor += length
		if not batch.decode_u32(cursor):
			return false
		cursor += 4
		if second(raw) >= 0:
			if cursor + 4 > batch.size() or not batch.decode_u32(cursor):
				return false
			cursor += 4
		bodies.append(raw)
	_last = seq
	cursor = HEADER
	for raw in bodies:
		cursor += raw.size() + 1
		var a := batch.decode_u32(cursor)
		cursor += 4
		var b := 0
		if second(raw) >= 0:
			b = batch.decode_u32(cursor)
			cursor += 4
		_forward(raw, a, b, local, deliver)
	return true
