extends RefCounted
## Angular velocity is in rad/s in display coordinates. Godot 4.8 on Android
## rotates the sensor readings before Input.get_gyroscope() sees them. Keep
## only the calibration offset in device coordinates so a flip preserves it.
enum { OFF, SCOPED, ALWAYS }
enum Calibration { IDLE, SAMPLING, DONE, MOVED, INTERRUPTED }
const MAX_GAP := 0.10
const SETTLE := 0.30
const MEASURE := 1.0
const MAX_BIAS := 0.08
const MAX_NOISE := 0.020
const MIN_SAMPLES := 15
const DEAD_ZONE := 0.012
const SMOOTH_SECONDS := 0.018
const MAX_RATE := 20.0

var available := false
var mode := OFF
var sensitivity := 1.0
var direction := Vector2.ONE
var calibration := Calibration.IDLE
var bias := Vector3.ZERO
var _filtered := Vector2.ZERO
var _last_us := -1
var _rotation := -1
var _measuring_rotation := -1
var _elapsed := 0.0
var _samples := 0
var _mean := Vector3.ZERO
var _scatter := 0.0

static func rotated(offset: Vector3, quarter_turns: int) -> Vector3:
	match posmod(quarter_turns, 4):
		1: return Vector3(-offset.y, offset.x, offset.z)
		2: return Vector3(-offset.x, -offset.y, offset.z)
		3: return Vector3(offset.y, -offset.x, offset.z)
		_: return offset

func reset_motion() -> void:
	_last_us = -1
	_rotation = -1
	_filtered = Vector2.ZERO

func set_bias(value: Vector3) -> bool:
	if not value.is_finite() or value.length() > MAX_BIAS:
		return false
	bias = value
	reset_motion()
	return true

func begin_calibration() -> void:
	if not available:
		return
	reset_motion()
	calibration = Calibration.SAMPLING
	_measuring_rotation = -1
	_elapsed = 0.0
	_samples = 0
	_mean = Vector3.ZERO
	_scatter = 0.0

func cancel_calibration() -> void:
	calibration = Calibration.IDLE
	reset_motion()

func progress() -> float:
	return clampf(_elapsed / (SETTLE + MEASURE), 0.0, 1.0)

# Return true exactly once when a new bias can be persisted. Neither movement
# nor loss of focus is allowed to replace a previous good measurement.
func measure(rate: Vector3, rotation: int, delta: float) -> bool:
	if calibration != Calibration.SAMPLING:
		return false
	if not available or not rate.is_finite() or not is_finite(delta) or delta <= 0.0 or delta > MAX_GAP \
			or (_measuring_rotation != -1 and rotation != _measuring_rotation):
		calibration = Calibration.INTERRUPTED
		return false
	_measuring_rotation = rotation
	_elapsed += delta
	if _elapsed < SETTLE:
		return false
	if rate.length() > MAX_BIAS * 1.5:
		calibration = Calibration.MOVED
		return false
	_samples += 1
	var diff := rate - _mean
	_mean += diff / _samples
	_scatter += diff.dot(rate - _mean)
	if _elapsed < SETTLE + MEASURE or _samples < MIN_SAMPLES:
		return false
	if _scatter / _samples > MAX_NOISE * MAX_NOISE or not set_bias(rotated(_mean, -rotation)):
		calibration = Calibration.MOVED
		return false
	calibration = Calibration.DONE
	return true

func turn(rate: Vector3, rotation: int, now_us: int, aiming: bool, playing := true) -> Vector2:
	if not available or not playing or mode == OFF or (mode == SCOPED and not aiming) \
			or calibration == Calibration.SAMPLING or not rate.is_finite() or rate.length() > MAX_RATE:
		reset_motion()
		return Vector2.ZERO
	# A monotonic clock avoids integrating a stale reading several times when
	# the simulation catches up after a long render frame or a suspended app.
	var dt := (now_us - _last_us) * 0.000001
	var discontinuity := _last_us < 0 or dt <= 0.0 or dt > MAX_GAP or rotation != _rotation
	_last_us = now_us
	_rotation = rotation
	if discontinuity or rate == Vector3.ZERO:
		_filtered = Vector2.ZERO
		return Vector2.ZERO
	var corrected := rate - rotated(bias, rotation)
	var target := Vector2(-corrected.y, corrected.x)
	if target.length_squared() <= DEAD_ZONE * DEAD_ZONE:
		_filtered = Vector2.ZERO
		return Vector2.ZERO
	_filtered = _filtered.lerp(target, 1.0 - exp(-dt / SMOOTH_SECONDS))
	return (_filtered * direction * (dt * sensitivity)).limit_length(0.35)
