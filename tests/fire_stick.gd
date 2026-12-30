extends SceneTree
## Touch events use the same command path as the arena. No network or OS input.
const Run = preload("res://logic/dust_run.gd")
const Pad = preload("res://logic/touch_panel.gd")
const HZ := 70
var game: Run
var pad: Pad
var photos := ""
var failures := 0
var draws := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--touch" not in args:
		printerr("FAIL use -- --touch --mute")
		quit(1)
		return
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_test.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL fire swipe: ", message)
		failures += 1

func _touch(id: int, pos: Vector2, down := true, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = pos
	event.pressed = down
	event.canceled = canceled
	game._input(event)

func _drag(id: int, pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = pos
	game._input(event)

func _capture(label: String) -> void:
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("fire_" + label + ".png")) == OK, "capture " + label)

func _pictures() -> void:
	await _capture("rest")
	_touch(1, pad.fire)
	await _capture("center")
	_drag(1, pad.fire + Vector2(21, -16))
	await _capture("diagonal")
	_drag(1, pad.fire + Vector2.LEFT * 40)
	await _capture("left")
	_touch(1, pad.fire, false)
	pad.release_all()

func _idle(message: String) -> void:
	var cmd := game.take_command()
	_check(not cmd.shoot and cmd.move == Vector2.ZERO and cmd.look == Vector2.ZERO, message)

func _angles() -> void:
	var at := pad.fire
	_touch(0, at)
	_touch(0, at, false)
	var tap := game.take_command()
	_check(tap.shoot and tap.look == Vector2.ZERO, "quick tap missed or turned")
	_idle("tap repeated")
	_touch(0, at)
	_drag(0, at + Vector2.LEFT * 30)
	_touch(0, at, false, true)
	_idle("canceled tap fired")
	for dir: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var origin := at + dir * 31
		for speed in Pad.AIM_SPEEDS.size():
			pad.set_look_index(speed)
			var offset := Vector2(-14, -8)
			_touch(1, pad.center)
			_drag(1, pad.center + offset)
			var normal := game.take_command().look
			_touch(1, pad.center + offset, false)
			_touch(0, origin)
			var held := game.take_command()
			_check(held.shoot and held.look == Vector2.ZERO, "rim press turned " + str(dir))
			_drag(0, origin + offset)
			var moved := game.take_command()
			_check(normal.length() > 0 and moved.look.is_equal_approx(normal) and moved.shoot, "match ordinary look")
			var last := origin + offset
			for point: Vector2 in [pad.jump, pad.aim_button, pad.pause, pad.stick_home, pad.fire + Vector2(70, 0)]:
				_drag(0, point)
				var delta := point - last
				var expected := Vector2(delta.x, -delta.y * Pad.PITCH_SCALE) * (270.0 / pad.size.y * 0.0105 * float(Pad.AIM_SPEEDS[speed]))
				var cmd := game.take_command()
				_check(cmd.shoot and cmd.look.is_equal_approx(expected) and not cmd.aim and not cmd.jump \
						and cmd.move == Vector2.ZERO and game.mode == Run.Mode.PLAY, "cross control " + str(point))
				last = point
			for tick in HZ:
				var still := game.take_command()
				_check(still.shoot and still.look == Vector2.ZERO, "stationary finger drift")
			_drag(0, last + offset * 0.25)
			_drag(0, last + offset)
			_touch(0, last + offset, false)
			var up := game.take_command()
			_check(not up.shoot and up.look.is_equal_approx(normal), "preserve motion before release")
			_drag(0, origin)
			_idle("release retained steering")
	pad.set_look_index(1)

func _sensitivity() -> void:
	for factor: float in [0.2, 0.6, 1.0, 1.5]:
		pad.fire_sensitivity = factor
		_touch(0, pad.fire)
		_drag(0, pad.fire + Vector2.RIGHT * 0.5)
		_check(is_equal_approx(game.take_command().look.x, 0.00525 * factor), "fine aim " + str(factor))
		_touch(0, pad.fire, false)
	pad.fire_sensitivity = 1.0
	var previous := 0.0
	for factor in [0.5, 1.0, 1.5]:
		pad.move_sensitivity = factor
		var at := pad.stick_home
		_touch(1, at)
		_drag(1, at + Vector2.UP * 3)
		_check(game.take_command().move == Vector2.ZERO, "movement dead zone")
		_drag(1, at + Vector2.UP * 15)
		var strength := game.take_command().move.x
		_check(strength > previous, "move sensitivity " + str(factor))
		if factor == 1.0:
			_check(is_equal_approx(strength, 12.0 / 25.0), "changed default movement")
		previous = strength
		_drag(1, at + Vector2.UP * 38)
		var sprint := game.take_command()
		_check(sprint.sprint and sprint.move == Vector2.RIGHT, "full run " + str(factor))
		_drag(1, at + Vector2(80, -60))
		_check(game.take_command().move.is_equal_approx(Vector2(0.6, 0.8)), "uncapped diagonal move")
		_touch(1, at, false)
	pad.move_sensitivity = 1.0

func _inversion() -> void:
	var prefs := game.options
	var offset := Vector2(32, -24)
	var normal := Vector2(32, 24 * 0.77) * 0.0105 * 270.0 / pad.size.y
	for mask in 4:
		prefs.change(game, "swipe_invert_x", mask & 1)
		prefs.change(game, "swipe_invert_y", (mask >> 1) & 1)
		var axes := Vector2(-1 if mask & 1 else 1, -1 if mask & 2 else 1)
		_touch(1, pad.stick_home + Vector2.UP * 32)
		_touch(2, pad.fire)
		_drag(2, pad.fire + offset)
		var cmd := game.take_command()
		_check(cmd.look.is_equal_approx(normal * axes) and cmd.shoot and cmd.move == Vector2.RIGHT, "fire direction %d" % mask)
		_drag(2, pad.fire + offset * 2)
		_touch(3, pad.center)
		_drag(3, pad.center + Vector2(10, -5))
		var swipe := Vector2(10, 5 * 0.77) * 0.0105 * 270.0 / pad.size.y
		_check(game.take_command().look.is_equal_approx(normal * axes + swipe), "inversion changed free look")
		_touch(3, pad.center, false)
		_touch(4, pad.aim_button)
		game.runner.aim_blend = 1.0
		game.invert_y = true
		_drag(2, pad.fire + offset * 3)
		var ads := game.take_command()
		var scoped := normal * axes * Vector2(1, -1) / game.runner.magnification()
		_check(ads.shoot and ads.aim and ads.look.is_equal_approx(scoped), "global inversion and ADS %d" % mask)
		game.invert_y = false
		game.runner.clear_aim()
		_drag(2, pad.fire)
		cmd = game.take_command()
		_check(cmd.look.is_equal_approx(-normal * axes * 3) and cmd.shoot, "return drag")
		pad.release_all()
		_idle("inverted stick retained input")
	prefs.reset_page(game, Run.Options.STICKS_TAB)
	_check(pad.fire_direction == Vector2.ONE, "inversion reset")

func _fingers() -> void:
	_touch(1, pad.stick_home + Vector2.UP * 32)
	_touch(2, pad.fire)
	_drag(2, pad.fire + Vector2(16, -12))
	var held := game.take_command()
	_check(held.shoot and held.move.x == 1.0 and held.look.x > 0 and held.look.y > 0, "run and aim")
	_touch(3, pad.fire)
	_drag(3, pad.jump)
	_touch(3, pad.jump, false)
	_check(game.take_command().look == Vector2.ZERO, "second fire finger took over view")
	_touch(3, pad.center)
	_drag(3, pad.center + Vector2(-10, 0))
	_drag(2, pad.fire + Vector2(32, -24))
	var both := game.take_command()
	_check(both.look.is_equal_approx(held.look + Vector2(-0.105, 0)), "simultaneous swipes did not add")
	pad.set_look_index(3)
	_check(game.take_command().look == Vector2.ZERO, "swipe persisted or changed fire sensitivity")
	_touch(3, pad.center, false)
	pad.set_look_index(1)
	_touch(4, pad.aim_button)
	game.invert_y = true
	game.ads_sensitivity = 0.65
	game.runner.aim_blend = 1.0
	_drag(2, pad.fire + Vector2(48, -36))
	var ads := game.take_command()
	var expected := held.look * Vector2(1, -1) * 0.65 / game.runner.magnification()
	_check(ads.aim and ads.shoot and ads.look.is_equal_approx(expected), "ADS gain or inversion")
	game.invert_y = false
	game.ads_sensitivity = 1.0
	game.runner.clear_aim()
	_touch(2, pad.fire, false, true)
	var after := game.take_command()
	_check(not after.shoot and after.look == Vector2.ZERO and after.move.x == 1.0 and after.aim,
			"cancel leaked steering or dropped unrelated fingers")
	pad.release_all()

func _interruptions() -> void:
	var old := pad.fire
	_touch(1, old)
	_drag(1, pad.jump)
	_touch(2, pad.pause)
	_check(game.mode == Run.Mode.PAUSE, "pause")
	game.change_mode(Run.Mode.PLAY)
	_drag(1, pad.jump)
	_idle("pause kept a finger")
	_touch(1, old)
	_drag(1, pad.jump)
	pad.begin_layout_edit()
	_touch(2, old)
	_idle("editor retained fire")
	var moved := Vector2(72, 96)
	pad.touch_layout.move("fire", moved)
	pad.sync_controls()
	_check(pad.end_layout_edit(true) and pad.fire == moved, "fire placement")
	_check(pad.touch_layout.fits("ping", pad.touch_layout.points.ping) and pad.touch_layout.fits("fire", pad.fire), "auto move free mark")
	_touch(0, old)
	_touch(0, old, false)
	_idle("old button after relocation")
	_touch(1, moved + Vector2.LEFT * 30)
	_drag(1, pad.aim_button)
	var cmd := game.take_command()
	_check(cmd.shoot and not cmd.aim and cmd.look.x > 0 and cmd.move == Vector2.ZERO, "left-hand stick")
	pad.layout_controls()
	_idle("resize retained steering")
	pad.begin_layout_edit()
	pad.touch_layout.toggle("fire")
	pad.end_layout_edit(true)
	_touch(1, moved)
	_check(not game.take_command().shoot, "hidden button fired")
	pad.release_all()

func _cache() -> void:
	pad.draw.connect(func(): draws += 1)
	_touch(1, pad.fire)
	await process_frame
	await process_frame
	_check(draws == 1, "press did not highlight")
	draws = 0
	_drag(1, pad.fire + Vector2.LEFT * 2)
	game.take_command()
	await process_frame
	_check(draws == 0, "dead zone redrew")
	_drag(1, pad.fire + Vector2.RIGHT * 40)
	await process_frame
	await process_frame
	_check(draws == 0, "fixed button moved")
	draws = 0
	for tick in 8:
		_drag(1, pad.fire + Vector2.RIGHT * (40 + tick))
		_check(game.take_command().look.x > 0, "stationary aim")
		await process_frame
	_check(draws == 0, "saturated stick redrew")
	_touch(1, pad.fire, false)
	await process_frame
	await process_frame
	_check(draws == 1, "release did not reset drawing")

func _test() -> void:
	game = load("res://scenes/dust_run.tscn").instantiate()
	game.automated = true
	root.add_child(game)
	game.reset()
	pad = game.touch
	_check(Engine.physics_ticks_per_second == HZ, "simulation frequency")
	_check(pad.move_sensitivity == 1.0 and pad.fire_sensitivity == 1.0, "stick defaults")
	if not photos.is_empty():
		await _pictures()
	pad.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	for size: Vector2 in [Vector2(585, 270), Vector2(480, 360), Vector2(480, 270)]:
		pad.size = size
		pad.layout_controls()
		_angles()
		_inversion()
	_sensitivity()
	_fingers()
	await _cache()
	_interruptions()
	print("PASS" if failures == 0 else "FAIL", " fire button with free drag, three layouts, both inversion axes, edge starts, ADS, movement, editing and cache")
	quit(1 if failures else 0)
