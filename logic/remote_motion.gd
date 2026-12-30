extends RefCounted
## A render clock in server ticks. A packet's arrival determines our clock
## drift, never the length of the path between two authoritative poses.
const Wire = preload("res://logic/net_wire.gd")
const HZ := Wire.HZ
const DELAY := float(Wire.VIEW_TICKS)
const HISTORY := 8
const RESET_GAP := 14.0

class Sample:
	var tick: float
	var feet: Vector3
	var velocity: Vector3
	var yaw: float
	var pitch: float
	var peek: float
	var crouched: bool
	var grounded: bool

var position := Vector3.ZERO
var velocity := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var peek := 0.0
var crouched := false
var grounded := true
var snapped := false
var _samples: Array[Sample] = []
var _head := 0
var _count := 0
var _stamped := false
var _clock := 0.0
var _drift := 0.0
var _age := 0.0
var _pending := false
var _starting := false
var _predicting := false
var _offset := Vector3.ZERO

func _init() -> void:
	for i in HISTORY:
		_samples.append(Sample.new())

func clear() -> void:
	_count = 0

func push(state: Dictionary, fresh: bool) -> bool:
	var stamped := state.has("tick")
	var tick := float(state.get("tick", 0))
	if stamped and _stamped and _count > 0:
		var latest := _samples[_head].tick
		if tick < latest or (tick == latest and not fresh):
			return false # Includes old-life packets after a respawn.
	snapped = fresh or _count == 0 or stamped != _stamped
	var feet: Vector3 = state.position
	var speed: Vector3 = state.velocity if state.hp > 0 else Vector3.ZERO
	if not snapped:
		var last := _samples[_head]
		if not stamped:
			tick = last.tick + maxf(_age, 0.001)
		var gap := tick - last.tick
		var travel := feet.distance_squared_to(last.feet)
		# Do not replay old paths across teleports or a suspended client.
		snapped = gap > RESET_GAP or _age > RESET_GAP or travel > 2.25 \
				or absf(tick - DELAY - _clock) > RESET_GAP
		# Server input starvation can leave a nonzero velocity at rest.
		if travel < 0.000001:
			speed = Vector3.ZERO
	if snapped:
		_count = 0
		_stamped = stamped
		_clock = tick - DELAY
		_drift = 0.0
		_offset = Vector3.ZERO
		_starting = true
		_predicting = false
	_head = (_head + 1) % HISTORY
	_count = mini(HISTORY, _count + 1)
	var sample := _samples[_head]
	sample.tick = tick
	sample.feet = feet
	sample.velocity = speed
	sample.yaw = state.yaw
	sample.pitch = state.pitch
	sample.peek = state.get("peek", 0)
	sample.crouched = state.crouched
	sample.grounded = state.grounded
	_pending = true
	_age = 0.0
	return true

func advance(seconds: float) -> void:
	var step := seconds * HZ
	var newest := _samples[_head]
	_age += step
	if _starting:
		_clock = newest.tick - DELAY
		_starting = false
	else:
		if _pending and newest.velocity.is_zero_approx():
			_offset = Vector3.ZERO
		elif _pending and _predicting:
			# Reconcile a missed turn without dragging a stopped player.
			var previous := position
			_sample(_clock)
			_offset = (previous - position).limit_length(0.35)
		_clock += step
		if _pending:
			# Once per rendered frame, even when several packets arrived together.
			var error := clampf(newest.tick - DELAY - _clock, -3.0, 3.0)
			_drift = lerpf(_drift, error, 0.08)
		var adjust := step * clampf(_drift * 0.06, -0.06, 0.06)
		_clock += adjust
		_drift -= adjust
	_pending = false
	_predicting = _clock > newest.tick
	_sample(_clock)
	if not _offset.is_zero_approx():
		_offset *= exp(-seconds * 19.0)
		position += _offset

func _sample(at: float) -> void:
	var b := _samples[_head]
	if at > b.tick:
		# Coast through a skipped packet, then integrate a smoothstep brake.
		# At sprint speed the full 3.25-tick lead stays inside one body radius.
		var over := at - b.tick
		var t := clampf((over - 1.5) / 3.5, 0.0, 1.0)
		var travel := minf(over, 1.5) + 3.5 * (t - t*t*t * (1.0 - 0.5*t))
		var speed := b.velocity.limit_length(10.0) if _count > 1 else Vector3.ZERO
		position = b.feet + speed * (travel / HZ)
		velocity = speed * (1.0 - t*t*(3.0 - 2.0*t))
		yaw = b.yaw
		pitch = b.pitch
		peek = b.peek
	else:
		# A negative array index wraps around the fixed ring.
		var i := _head
		var oldest := _head - _count + 1
		while i > oldest and _samples[i - 1].tick > at:
			i -= 1
		b = _samples[i]
		var a := _samples[maxi(i - 1, oldest)]
		var blend := clampf((at - a.tick) / (b.tick - a.tick), 0.0, 1.0) if a != b else 1.0
		position = a.feet.lerp(b.feet, blend)
		velocity = a.velocity.lerp(b.velocity, blend)
		yaw = lerp_angle(a.yaw, b.yaw, blend)
		pitch = lerpf(a.pitch, b.pitch, blend)
		peek = lerpf(a.peek, b.peek, blend)
	crouched = b.crouched
	grounded = b.grounded
