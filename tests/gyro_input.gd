extends SceneTree
## Exercise the same touch, settings and local command path as an Android
## player. Only the sensor values, hardware flag and sample clock are synthetic.
const Run = preload("res://logic/dust_run.gd")
const Gyro = preload("res://logic/gyro_aim.gd")
const Scene = preload("res://scenes/dust_run.tscn")
const RATE := Vector3(0.30, -0.5, 0)
const DT := 1.0 / 70

class ClockedGyro extends Gyro:
	var tick := 0
	func turn(rate: Vector3, rotation: int, _now_us: int, aiming: bool, playing := true) -> Vector2:
		tick += 1
		return super.turn(rate, rotation, roundi(tick * 1000000.0 / 70.0), aiming, playing)

var game: Run
var gyro := ClockedGyro.new()
var checks := 0
var failed := false

func _initialize() -> void:
	if "--touch" not in OS.get_cmdline_user_args():
		printerr("FAIL use -- --touch --mute")
		quit(1)
		return
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL gyro input: ", why)
		failed = true

func _touch(at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.pressed = down
	event.position = at
	game._input(event)

func _fire() -> void:
	var pad = game.touch
	game.options.change(game, "gyro_mode", Gyro.ALWAYS)
	game.invert_y = true
	_check(game.take_command().look == Vector2.ZERO, "enabling moved camera")
	_touch(pad.fire, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 3
	drag.position = pad.fire + Vector2(26, 0)
	game._input(drag)
	var command := game.take_command()
	var stick: float = 26.0 * 0.0105 * 270.0 / pad.size.y
	_check(command.shoot and command.look.x > stick and command.look.y > 0, "sensor replaced stick or inherited touch inversion")
	var ammo := game.runner.ammo()
	game.step(command, DT)
	_check(game.runner.ammo() == ammo - 1, "gyro blocked live shot")
	game.options.change(game, "swipe_invert_x", 1)
	drag.position.x += 26
	game._input(drag)
	command = game.take_command()
	_check(command.shoot and command.look.x < 0 and command.look.x > -stick, "fire inversion reversed gyro")
	_touch(pad.fire, false)
	game.options.change(game, "gyro_invert_y", 1)
	command = game.take_command()
	_check(not command.shoot and command.look.y < 0 and command.look.x > 0, "independent gyro inversion")
	game.options.change(game, "gyro_invert_y", 0)
	game.invert_y = false

func _scope() -> void:
	game.options.change(game, "gyro_mode", Gyro.SCOPED)
	_check(game.take_command().look == Vector2.ZERO, "hip-fire leak")
	_touch(game.touch.aim_button, true)
	_touch(game.touch.aim_button, false)
	var command := game.take_command()
	_check(command.aim and command.look == Vector2.ZERO, "ADS started with stale movement")
	command = game.take_command()
	_check(command.aim and command.look.x > 0, "active scope ignored sensor")
	game.runner.aim_blend = 1.0
	game.options.change(game, "ads", 0)
	for i in 20:
		command = game.take_command()
	var expected := Vector2(-RATE.y, RATE.x) * DT / game.runner.magnification()
	_check(command.look.distance_to(expected) < 0.00001, "zoom or unrelated stick sensitivity scaled sensor")
	game.runner.reload_ticks = 10
	command = game.take_command()
	_check(not command.aim and command.look == Vector2.ZERO, "gyro kept steering through ADS reload")
	game.runner.reload_ticks = 0
	_check(game.take_command().look == Vector2.ZERO, "restoring aim jumped")
	_check(game.take_command().look.x > 0, "restoring aim lost sensor")
	game.runner.swap = 0.1
	_check(game.take_command().look == Vector2.ZERO, "gun unavailable but sensor remained scoped")
	game.runner.swap = 0
	game.runner.clear_aim()
	game.touch.cancel_aim()

func _interruptions() -> void:
	game.options.change(game, "gyro_mode", Gyro.ALWAYS)
	game.take_command()
	_check(game.take_command().look.x > 0, "always mode requires aim")
	for mode in [Run.Mode.MAP, Run.Mode.PAUSE, Run.Mode.ARMORY, Run.Mode.SETTINGS, Run.Mode.STANDINGS]:
		game.change_mode(mode)
		_check(game.take_command().look == Vector2.ZERO, "menu steering")
		game.change_mode(Run.Mode.PLAY)
		var fresh := game.take_command()
		_check(fresh.look == Vector2.ZERO and not fresh.shoot and not fresh.aim, "menu resume spike")
		_check(game.take_command().look.x > 0, "gyro remained blocked")
	game._focus_lost()
	_check(game.mode == Run.Mode.PAUSE and game.take_command().look == Vector2.ZERO, "background input")
	game.navigate_back()
	_check(game.take_command().look == Vector2.ZERO, "background resume spike")
	game.open_settings()
	game.settings._activate(Run.Options.GYRO_TAB)
	game.settings._activate(game.settings.CALIBRATE)
	_check(gyro.calibration == Gyro.Calibration.SAMPLING and game.settings.is_processing(), "settings did not start calibration")
	game._focus_lost()
	_check(gyro.calibration == Gyro.Calibration.IDLE and not game.settings.is_processing(), "background persisted partial calibration")
	game.navigate_back()
	_check(game.mode == Run.Mode.PLAY and game.take_command().look == Vector2.ZERO, "interrupted calibration moved aim")
	game.runner.hp = 0
	_check(game.take_command().look == Vector2.ZERO, "dead camera moved")
	game.runner.hp = 100
	_check(game.take_command().look == Vector2.ZERO, "respawn spike")
	_check(game.take_command().look.x > 0, "respawn sensor stayed blocked")
	game.options.change(game, "gyro_mode", Gyro.OFF)
	_check(game.take_command().look == Vector2.ZERO, "disabled sensor kept integrating")

func _run() -> void:
	game = Scene.instantiate()
	game.automated = true
	root.add_child(game)
	await physics_frame
	game.reset()
	game.runner.swap = 0
	var original := Input.get_gyroscope()
	Input.set_gyroscope(RATE)
	game.touch.gyro = gyro
	game.options.change(game, "gyro_mode", Gyro.ALWAYS)
	_check(game.take_command().look == Vector2.ZERO and gyro.tick == 0, "absent sensor was sampled")
	gyro.available = true
	_fire()
	_scope()
	_interruptions()
	Input.set_gyroscope(original)
	if not failed:
		print("PASS: ", checks, " combined gyro, trigger, zoom, reload, focus and respawn checks")
	quit(1 if failed else 0)
