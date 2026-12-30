extends RefCounted
## A full view plus up to five preceding samples. The oldest entry is always
## absolute. Identical samples within the same packet cost one byte each.
const Command = preload("res://logic/controls.gd")
const Runner = preload("res://logic/runner.gd")
const Wire = preload("res://logic/net_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const WINDOW := 6
const HEADER := 14
# Store the third weapon bit separately. It travels in every age tag,
# so a full sample still costs ten bytes and a repeated one costs one.
const STRIDE := 10
const MAX_BYTES := HEADER + STRIDE * WINDOW + 2
const WEAPON_HIGH := 32
const AGE_MASK := 31
const SAME_MOVE := 64
const SAME_VIEW := 128
const UNIT := 32767.0
const MAX_RADIUS_SQUARED := 32768 * 32768 # unit circle plus rounding of two axes
const REST_TICKS := 35
const HEARTBEAT := 4
var _controls := PackedByteArray()
var _ticks := PackedInt64Array()
var _count := 0
var _rest := 0
var _write := 0

func _init() -> void:
	_controls.resize(STRIDE * WINDOW)
	_ticks.resize(WINDOW)

func clear() -> void:
	_count = 0
	_rest = 0
	_write = 0

func push(cmd: Command, body: Runner, tick: int, allow_aim := false) -> bool:
	var flags := Wire.input_flags(cmd, body, allow_aim)
	var high := ((body.weapon - 1) & 12) << 3
	if cmd.peek and flags & 128:
		high |= 128
	var move := cmd.move.limit_length()
	var previous := ((_write + WINDOW - 1) % WINDOW) * STRIDE
	# Don't invent a backlog of unsent ticks on wake-up. After half a second
	# fully settled there is no motion or weapon recovery left to predict.
	if _count and high == _controls[previous + 9] and flags == _controls[previous] and not cmd.shoot and not cmd.jump and not cmd.reload \
			and move == Vector2.ZERO and cmd.look == Vector2.ZERO and body.cooldown == 0 and body.reload_ticks == 0 and body.spin == 0 \
			and body.is_on_floor() and body.velocity.is_zero_approx():
		_rest += 1
		if _rest > REST_TICKS and (_rest - REST_TICKS) % HEARTBEAT:
			return false
	else:
		_rest = 0
	var offset := _write * STRIDE
	_controls[offset] = flags
	_controls[offset + 9] = high
	_controls.encode_s16(offset + 1, roundi(move.x * UNIT))
	_controls.encode_s16(offset + 3, roundi(move.y * UNIT))
	_controls.encode_s16(offset + 5, roundi(body.yaw * Frame.YAW))
	_controls.encode_s16(offset + 7, roundi(body.pitch * Frame.PITCH))
	_ticks[_write] = tick
	_count = mini(WINDOW, _count + 1)
	_write = (_write + 1) % WINDOW
	return true

func encode(life: int, sequence: int, ack := 0) -> PackedByteArray:
	var latest := _ticks[(_write + WINDOW - 1) % WINDOW]
	# Never re-send acknowledged history. A late ACK can only add redundancy.
	var count := clampi(sequence - ack, 1, _count)
	var packet := Wire.packet(Wire.Kind.BATCH, MAX_BYTES)
	packet.encode_u32(1, life)
	packet.encode_u32(5, sequence)
	packet.encode_u32(9, latest)
	packet[13] = count
	var dst := HEADER
	# The fourth bit travels in a per-sample mask. Keep all five age
	# bits and omit the extra byte for the base catalogue.
	var mask := 0
	var peeking := 0
	for i in count:
		var at := (_write + WINDOW - count + i) % WINDOW
		if _controls[at * STRIDE + 9] & 64:
			mask |= 1 << i
		if _controls[at * STRIDE + 9] & 128:
			peeking |= 1 << i
	if mask:
		packet[13] |= 128
		packet[dst] = mask
		dst += 1
	if peeking:
		packet[13] |= 64
		packet[dst] = peeking
		dst += 1
	var previous := -1
	for i in count:
		var index := (_write + WINDOW - count + i) % WINDOW
		var offset := index * STRIDE
		var move := _controls.decode_s32(offset + 1)
		var view := _controls.decode_s32(offset + 5)
		var tag := dst
		packet[tag] = (_controls[offset + 9] & WEAPON_HIGH) | mini(AGE_MASK, latest - _ticks[index])
		dst += 1
		if previous >= 0 and _controls[previous] == _controls[offset] and _controls.decode_s32(previous + 1) == move:
			packet[tag] |= SAME_MOVE
		else:
			packet[dst] = _controls[offset]
			packet.encode_s32(dst + 1, move)
			dst += 5
		if previous >= 0 and _controls.decode_s32(previous + 5) == view:
			packet[tag] |= SAME_VIEW
		else:
			packet.encode_s32(dst, view)
			dst += 4
		previous = offset
	packet.resize(dst)
	return packet

# Validate all records first. A truncated batch never enqueues a partial input.
func unpack(data: PackedByteArray, server_tick: int, allow_aim := false) -> int:
	if data.size() < HEADER + STRIDE or data.size() > MAX_BYTES or data[0] != Wire.Kind.BATCH:
		return 0
	var latest := data.decode_u32(9)
	var count := data[13] & 63
	if count < 1 or count > WINDOW or latest > server_tick:
		return 0
	var src := HEADER
	var mask := 0
	if data[13] & 128:
		mask = data[src]
		if not mask or mask >> count:
			return 0
		src += 1
	var peeking := 0
	if data[13] & 64:
		peeking = data[src]
		if not allow_aim or not peeking or peeking >> count:
			return 0
		src += 1
	var seen := 0
	for index in count:
		if src >= data.size():
			return 0
		var tag := data[src]
		src += 1
		var sample := latest - (tag & AGE_MASK)
		if sample < seen:
			return 0
		seen = sample
		_ticks[index] = seen
		var dst := index * STRIDE
		if index == 0 and tag & (SAME_MOVE | SAME_VIEW):
			return 0
		if tag & SAME_MOVE:
			_controls[dst] = _controls[dst - STRIDE]
			_controls.encode_s32(dst + 1, _controls.decode_s32(dst - STRIDE + 1))
		else:
			if src + 5 > data.size() or (not allow_aim and data[src] > 127):
				return 0
			var x := data.decode_s16(src + 1)
			var z := data.decode_s16(src + 3)
			if x * x + z * z > MAX_RADIUS_SQUARED or x == -32768 or z == -32768:
				return 0
			_controls[dst] = data[src]
			_controls.encode_s32(dst + 1, data.decode_s32(src + 1))
			src += 5
		_controls[dst + 9] = (tag & WEAPON_HIGH) | (((mask >> index) & 1) << 6)
		if peeking & (1 << index):
			if not (_controls[dst] & 128):
				return 0
			_controls[dst + 9] |= 128
		if not Wire.Ballistics.valid_weapon(_weapon_at(dst)):
			return 0
		if tag & SAME_VIEW:
			_controls.encode_s32(dst + 5, _controls.decode_s32(dst - STRIDE + 5))
		else:
			if src + 4 > data.size() or data.decode_s16(src) == -32768 or absi(data.decode_s16(src + 2)) > ceili(1.5 * Frame.PITCH):
				return 0
			_controls.encode_s32(dst + 5, data.decode_s32(src))
			src += 4
	return count if src == data.size() and seen == latest else 0

func seen_tick(index: int) -> int:
	return _ticks[index]

func _weapon_at(at: int) -> int:
	# SAME_MOVE reuses only the low two bits. A compressed SCATTER → RIVET
	# switch differs solely in the current record's tag.
	return 1 + ((_controls[at] >> 4) & 3) + ((_controls[at + 9] & 96) >> 3)

func command(index: int) -> Command:
	var at := index * STRIDE
	var flags := _controls[at]
	var cmd := Command.new()
	cmd.move = (Vector2(_controls.decode_s16(at + 1), _controls.decode_s16(at + 3)) / UNIT).limit_length()
	cmd.look = Vector2(_controls.decode_s16(at + 5) / Frame.YAW, _controls.decode_s16(at + 7) / Frame.PITCH)
	cmd.switch_to = _weapon_at(at)
	cmd.reload = bool(flags & 64)
	cmd.aim = bool(flags & 128)
	cmd.peek = bool(_controls[at + 9] & 128)
	cmd.shoot = bool(flags & 1)
	cmd.crouch = bool(flags & 2)
	cmd.jump = bool(flags & 4)
	cmd.sprint = bool(flags & 8)
	return cmd
