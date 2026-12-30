extends RefCounted
## Footfalls follow actual ground travel. One tracker per listener-side body,
## so packet timing, obstructed movement and camera movement do not make noise.
const Sound = preload("res://logic/sound.gd")
const QUIET_SPEED := 1.4 # metres per second, also evaluated on remote snapshots
var _previous := Vector3.INF
var _distance := 0.0
var _elapsed := 1.0
var _drop_speed := 0.0
var _silent := false
# The authoritative match can listen to the very same stride events with
# its audio mixer muted. Arguments are feet, ground speed, crouch and landing.
var report := Callable()
var gain_db := 0.0
var heavy := false

func set_silent(enabled: bool) -> void:
	_silent = enabled

func reset() -> void:
	_reset_stride(Vector3.INF)
	_silent = false

func _reset_stride(at: Vector3) -> void:
	_previous = at
	_distance = 0.0
	_elapsed = 1.0
	_drop_speed = 0.0

func sample(delta: float, feet: Vector3, velocity: Vector3, grounded: bool, low: bool,
		sound: Sound, remote := false, water := false, silent := false) -> void:
	if sound.muted and report.is_null():
		_previous = Vector3.INF
		return
	if _previous.distance_squared_to(feet) > 2.25:
		# New life, teleport or large correction. Never play a burst of steps.
		_reset_stride(feet)
		return
	var travel := Vector2(feet.x - _previous.x, feet.z - _previous.z).length()
	_previous = feet
	_elapsed += delta
	if not grounded:
		_distance = 0.0
		_drop_speed = maxf(_drop_speed, -velocity.y)
		return
	var landing := _drop_speed > 4.0
	_drop_speed = 0.0
	var speed := Vector2(velocity.x, velocity.z).length()
	if not landing:
		# Walking softly never suppresses a landing or banks a future step.
		if silent or _silent or (low and speed <= QUIET_SPEED):
			_distance = 0.0
			return
		if travel < 0.002 or speed < 0.35:
			if _elapsed > 0.45:
				_distance = 0.0
			return
		_distance += travel
		var stride := lerpf(1.05, 2.28, clampf(speed / 7.6, 0, 1))
		if _elapsed > 0.55:
			stride *= 0.56
		if _distance < stride or _elapsed < 0.245:
			return
		_distance = fmod(_distance, stride)
	else:
		_distance = 0.0
	_elapsed = 0
	if report.is_valid():
		report.call(feet, speed, low, landing)
	if sound.muted:
		return
	if water:
		sound.play("splash")
	else:
		sound.footfall(speed, low, landing, feet + Vector3.UP * 0.24 if remote else Vector3.INF, gain_db, heavy)
