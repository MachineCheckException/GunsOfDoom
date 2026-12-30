extends SceneTree
## Pure sensor traces. No Java, virtual touchscreen or physical device needed.
const Gyro = preload("res://logic/gyro_aim.gd")
const OFFSET := Vector3(0.022, -0.035, 0.008)
const TURN := Vector3(0.25, -0.6, 0.0)
var checks := 0
var failed := false

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL gyro: ", label)
		failed = true

func _noise(i: int) -> Vector3:
	return Vector3(sin(i * 0.79), cos(i * 0.71), sin(i * 0.63)) * 0.004

func _calibration() -> void:
	var gyro := Gyro.new()
	gyro.mode = Gyro.ALWAYS
	gyro.begin_calibration()
	_check(gyro.calibration == Gyro.Calibration.IDLE, "missing sensor started calibration")
	_check(gyro.turn(TURN, 1, 15000, true) == Vector2.ZERO, "missing sensor moved camera")
	gyro.available = true
	gyro.begin_calibration()
	var writes := 0
	for i in 120:
		var noise := _noise(i)
		# A touch on the button is allowed to shake the phone briefly.
		var sample := TURN if i < 10 else Vector3(-OFFSET.y, OFFSET.x, OFFSET.z) + noise
		if gyro.measure(sample, 1, 1.0 / 60):
			writes += 1
	_check(writes == 1 and gyro.calibration == Gyro.Calibration.DONE, "calibration did not complete once")
	_check(gyro.bias.distance_to(OFFSET) < 0.0007 and gyro.progress() == 1.0, "calibration in wrong frame")
	var saved := gyro.bias
	gyro.begin_calibration()
	for i in 100:
		gyro.measure(Vector3(0.055 if i % 2 else -0.055, 0, 0), 1, 0.02)
	_check(gyro.calibration == Gyro.Calibration.MOVED and gyro.bias == saved, "motion replaced stored bias")
	gyro.begin_calibration()
	for i in 100:
		gyro.measure(TURN, 1, 0.02)
	_check(gyro.calibration == Gyro.Calibration.MOVED and gyro.bias == saved, "steady turn mistaken for bias")
	gyro.begin_calibration()
	gyro.measure(OFFSET, 1, 0.02)
	gyro.measure(OFFSET, 3, 0.02)
	_check(gyro.calibration == Gyro.Calibration.INTERRUPTED and gyro.bias == saved, "flip while calibrating")
	gyro.begin_calibration()
	gyro.measure(OFFSET, 1, 0.15)
	_check(gyro.calibration == Gyro.Calibration.INTERRUPTED, "calibration ran over a gap")
	gyro.begin_calibration()
	gyro.cancel_calibration()
	_check(not gyro.measure(OFFSET, 1, 0.02) and gyro.bias == saved, "canceled calibration changed bias")
	_check(not gyro.set_bias(Vector3.INF) and not gyro.set_bias(TURN) and gyro.bias == saved, "invalid saved bias")

func _trace(rotation: int, hz: int, gain: float, axes: Vector2) -> Vector2:
	var gyro := Gyro.new()
	gyro.available = true
	gyro.mode = Gyro.ALWAYS
	gyro.set_bias(OFFSET)
	gyro.sensitivity = gain
	gyro.direction = axes
	var result := Vector2.ZERO
	# These two sequences are the same screen-relative motion in opposite
	# landscape orientations. Android has already rotated the rate.
	var observed := Vector3(-OFFSET.y, OFFSET.x, OFFSET.z) if rotation == 1 else Vector3(OFFSET.y, -OFFSET.x, OFFSET.z)
	for i in hz + 1:
		result += gyro.turn(TURN + observed, rotation, roundi(1000000.0 * i / hz), false)
	return result

func _integrate() -> void:
	var reference := _trace(1, 70, 1, Vector2.ONE)
	_check(reference.distance_to(Vector2(0.6, 0.25)) < 0.02, "rad/s integration or signs")
	for hz in [30, 45, 60, 90, 120, 144]:
		for rotation in [1, 3]:
			_check(reference.distance_to(_trace(rotation, hz, 1, Vector2.ONE)) < 0.006, "orientation or frame rate")
	_check(_trace(1, 70, 1.5, Vector2(-1, 1)).is_equal_approx(reference * Vector2(-1.5, 1.5)), "horizontal inversion")
	_check(_trace(3, 70, 0.5, Vector2(1, -1)).is_equal_approx(reference * Vector2(0.5, -0.5)), "vertical inversion")
	var gyro := Gyro.new()
	gyro.available = true
	gyro.mode = Gyro.ALWAYS
	gyro.set_bias(OFFSET)
	var drift := 0.0
	for i in 4200:
		var rotation := 1 if i < 2100 else 3
		var reading := Gyro.rotated(OFFSET, rotation) + _noise(i)
		drift += gyro.turn(reading, rotation, i * 14286, false).length()
	_check(drift < 0.00001, "idle drift with both landscape orientations")
	print("Synthetic gyro: idle drift ", drift, " rad over 60 s, 1 s turn ", reference, " rad")

func _interruptions() -> void:
	var gyro := Gyro.new()
	gyro.available = true
	_check(gyro.turn(TURN, 1, 0, true) == Vector2.ZERO, "default should be off")
	gyro.mode = Gyro.SCOPED
	_check(gyro.turn(TURN, 1, 10000, false) == Vector2.ZERO, "scoped mode used outside ADS")
	_check(gyro.turn(TURN, 1, 20000, true) == Vector2.ZERO, "first scoped sample jumped")
	_check(gyro.turn(TURN, 1, 30000, true).x > 0, "scoped input missing")
	_check(gyro.turn(TURN, 1, 40000, true, false) == Vector2.ZERO, "menu moved camera")
	_check(gyro.turn(TURN, 1, 50000, true) == Vector2.ZERO, "resume jump")
	_check(gyro.turn(TURN, 1, 60000, true).x > 0, "resume ignored movement")
	_check(gyro.turn(TURN, 1, 60000, true) == Vector2.ZERO, "duplicate timestamp")
	_check(gyro.turn(TURN, 1, 5000000, true) == Vector2.ZERO, "frame gap")
	_check(gyro.turn(TURN, 3, 5010000, true) == Vector2.ZERO, "display rotation jump")
	_check(gyro.turn(Vector3(0, 0, 1), 3, 5020000, true) == Vector2.ZERO, "roll leaked into aim")
	_check(gyro.turn(Vector3(NAN, INF, 0), 3, 5030000, true) == Vector2.ZERO, "NaN propagated")
	_check(gyro.turn(TURN, 3, 5040000, true) == Vector2.ZERO, "invalid sample integrated later")
	_check(gyro.turn(Vector3(25, 0, 0), 3, 5050000, true) == Vector2.ZERO, "impossible spike")
	gyro.set_bias(OFFSET)
	gyro.turn(TURN, 3, 5060000, true)
	_check(gyro.turn(Vector3.ZERO, 3, 5070000, true) == Vector2.ZERO, "sensor outage integrated bias")
	gyro.begin_calibration()
	_check(gyro.turn(TURN, 3, 5080000, true) == Vector2.ZERO, "calibration moved camera")

func _initialize() -> void:
	_calibration()
	_integrate()
	_interruptions()
	if not failed:
		print("PASS: ", checks, " gyro calibration, drift, orientation and timing checks")
	quit(1 if failed else 0)
