extends SceneTree
## Exercise settings through real arena events and a disposable config.
const Run = preload("res://logic/dust_run.gd")
const Options = preload("res://logic/arena_options.gd")
const Gyro = preload("res://logic/gyro_aim.gd")
const SettingsPanel = preload("res://logic/settings_panel.gd")
var run: Run
var menu: SettingsPanel
var failed := false
var checks := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_start.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL settings: ", why)
		failed = true

func _capture(id: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	# Hidden windows may not receive a display refresh on macOS.
	RenderingServer.force_draw(false)
	var file := photos.path_join("settings_" + id + ".png")
	_check(root.get_texture().get_image().save_png(file) == OK, "save " + id)

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	run._input(event)

func _point(pos: Vector2, down: bool, canceled := false, finger := 0) -> void:
	if run.mobile:
		var touch := InputEventScreenTouch.new()
		touch.index = finger
		touch.pressed = down
		touch.canceled = canceled
		touch.position = pos
		run._input(touch)
	else:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.canceled = canceled
		mouse.position = pos
		mouse.pressed = down
		run._input(mouse)

func _drag(pos: Vector2) -> void:
	var event: InputEvent = InputEventScreenDrag.new() if run.mobile else InputEventMouseMotion.new()
	event.position = pos
	run._input(event)

func _tap(pos: Vector2) -> void:
	_point(pos, true)
	_point(pos, false)

func _choose(id: int, prev := false) -> void:
	var pos := menu.rect(id).get_center()
	if prev:
		pos.x = 288
	_tap(menu._origin() + pos)

func _graphics() -> void:
	var prefs := run.options
	var track := menu.rect(SettingsPanel.SLIDER)
	var middle := menu._origin() + track.get_center()
	var low := middle - Vector2(58, 0)
	var high := middle + Vector2(58, 0)
	var expected := Options.Quality.MEDIUM if run.mobile else Options.Quality.HIGH
	_check(prefs.values.quality == expected and prefs.values.scale == Options.PRESET_SCALE[expected], "platform graphics default")
	_tap(low)
	_check(prefs.display("quality") == "LOW" and prefs.display("scale") == "60%", "lowest quality")
	_point(low, true)
	_drag(high)
	_check(menu._thumb == 2.0 and prefs.values.quality == 0 and prefs.values.scale == 0, "drag only previews")
	if run.mobile:
		_point(middle, true, false, 1)
		_point(middle, false, false, 1)
		_check(menu._thumb == 2.0 and prefs.values.quality == 0, "ignore second finger")
	_point(high, false, true)
	_check(prefs.values.quality == 0 and menu._pressed == SettingsPanel.NONE, "system canceled drag")
	_point(low, true)
	_drag(high + Vector2(0, 40))
	_drag(high)
	_point(high, false)
	_check(prefs.values.quality == 0, "drag out then back cancels")
	_point(low, true)
	_drag(middle)
	_drag(high)
	_point(high, false)
	_check(prefs.display("quality") == "HIGH" and prefs.display("scale") == "100%", "release commits drag")
	_choose(SettingsPanel.SCALE_DOWN)
	_check(prefs.values.scale == 3 and prefs.values.quality == 2, "independent scale adjustment")
	_key(KEY_RIGHT)
	_check(prefs.values.scale == 3 and prefs.values.quality == 2, "no wrap at slider end")
	_key(KEY_LEFT)
	_check(prefs.display("quality") == "MEDIUM" and prefs.values.scale == 2, "keyboard preset")
	_key(KEY_MINUS)
	_check(prefs.values.scale == 1 and prefs.values.quality == 1, "keyboard sharpness")
	_choose(SettingsPanel.SCALE_UP)
	_check(prefs.values.scale == 2 and prefs.values.quality == 1, "increase sharpness")
	_key(KEY_LEFT)
	_key(KEY_LEFT)
	_check(prefs.values.quality == 0, "no wrap at slider start")
	_tap(middle)
	_check(prefs.values.quality == 1 and prefs.values.scale == 2, "tap middle")
	_choose(SettingsPanel.RESET)
	_choose(SettingsPanel.RESET)
	_check(prefs.values.quality == expected and prefs.values.scale == Options.PRESET_SCALE[expected], "reset graphics")

func _stick_layout() -> void:
	var view := Control.new()
	view.hide()
	root.add_child(view)
	var panel := SettingsPanel.new()
	view.add_child(panel)
	panel.begin(run)
	panel._activate(Options.STICKS_TAB)
	var ids := range(panel._tabs.size()) + [panel.EDIT, panel.RESET, panel.DONE]
	for base in [panel.STICK_DOWN, panel.ROW, panel.STICK_UP]:
		ids.append_array([base, base + 1])
	ids.append_array([panel.ROW + 2, panel.ROW + 3])
	for size: Vector2 in [Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]:
		view.size = size
		var bounds := Rect2(-panel._origin(), size)
		var boxes: Array[Rect2] = []
		for id: int in ids:
			var box := panel.rect(id)
			_check(bounds.encloses(box) and box.size.x >= 32 and box.size.y >= 32, "stick target %d %s" % [id, size])
			_check(panel._target(box.get_center()) == id and panel._target(box.end - Vector2.ONE) == id, "stick hit test")
			for previous in boxes:
				_check(not previous.intersects(box), "overlapping stick targets")
			boxes.append(box)
			if id < panel._tabs.size():
				_check(panel.measure(panel._tabs[id], 13, true) < box.size.x - 6, "tab text fits")
			elif id in [panel.ROW + 2, panel.ROW + 3]:
				var label: String = panel.LABELS[panel._key(id - panel.ROW)]
				_check(panel.measure(label, 12) < box.size.x - 46, "inversion label fits")
	view.free()

func _sticks() -> void:
	var prefs := run.options
	if not run.mobile:
		_key(KEY_5)
		_check(menu.page == 3 and not menu.rect(Options.STICKS_TAB).has_area(), "desktop has no sticks tab")
		_key(KEY_TAB)
		_check(menu.page == 0 and prefs.rows(Options.STICKS_TAB).is_empty(), "desktop cycles four tabs")
		_key(KEY_4)
		return
	_choose(Options.STICKS_TAB)
	_check(menu.page == Options.STICKS_TAB and prefs.rows(menu.page) == ["move_stick", "fire_swipe", "swipe_invert_x", "swipe_invert_y"], "touch sticks tab")
	_check(prefs.display("move_stick") == "100%" and prefs.display("fire_swipe") == "100%", "stick defaults")
	_check(run.touch.fire_direction == Vector2.ONE, "inversion off by default")
	await _capture("sticks")
	_stick_layout()
	var global_invert := run.invert_y
	var horizontal := menu.ROW + 2
	var vertical := menu.ROW + 3
	var pos := menu._origin() + menu.rect(horizontal).get_center()
	_point(pos, true)
	_point(pos, false, true)
	_check(run.touch.fire_direction == Vector2.ONE, "canceled inversion")
	_choose(horizontal)
	_check(run.touch.fire_direction == Vector2(-1, 1), "horizontal only")
	_choose(vertical)
	_check(run.touch.fire_direction == -Vector2.ONE, "invert both fire axes")
	_choose(horizontal)
	_check(run.touch.fire_direction == Vector2(1, -1) and run.invert_y == global_invert, "vertical independent of main camera")
	await _capture("inverted")
	var look: int = prefs.values.touch
	var ads: int = prefs.values.ads
	prefs.change(run, "touch", 2)
	prefs.change(run, "ads", 1)
	for row in 2:
		var key := menu._key(row)
		var span := 10 if row == 0 else 13
		var track := menu.rect(menu.ROW + row)
		var low := menu._origin() + Vector2(track.position.x + menu.STICK_INSET, track.get_center().y)
		var high := low + Vector2(track.size.x - menu.STICK_INSET * 2, 0)
		for i in span + 1:
			_tap(low.lerp(high, float(i) / span))
			var percent := 150 - 10 * (span - i)
			var speed: float = run.touch.move_sensitivity if row == 0 else run.touch.fire_sensitivity
			_check(prefs.display(key) == "%d%%" % percent and is_equal_approx(speed, percent / 100.0), "stick step %s %d" % [key, i])
		_choose(menu.STICK_UP + row)
		_check(prefs.values[key] == span, "no wrap at maximum")
		_choose(menu.STICK_DOWN + row)
		_check(prefs.values[key] == span - 1, "fine decrement")
		_point(high, true)
		_drag(low)
		_point(high, true, false, 1)
		_point(high, false, false, 1)
		_check(menu._thumb == 0 and prefs.values[key] == span - 1, "drag previews, second pointer ignored")
		_point(low, false, true)
		_check(prefs.values[key] == span - 1 and menu._pressed == menu.NONE, "system canceled stick")
		_point(high, true)
		_drag(low + Vector2(0, 70 if row == 0 else -70))
		_drag(low)
		_point(low, false)
		_check(prefs.values[key] == span - 1, "cross-row drag canceled")
		_point(high, true)
		_drag(low - Vector2(25, 0))
		_point(low - Vector2(25, 0), false)
		_choose(menu.STICK_DOWN + row)
		_check(prefs.values[key] == 0, "overshoot clamps, no wrap at minimum")
		_choose(menu.STICK_UP + row)
		_check(prefs.values[key] == 1, "fine increment")
	_key(KEY_5)
	_key(KEY_DOWN)
	_key(KEY_PLUS)
	_key(KEY_UP)
	_key(KEY_LEFT)
	_check(prefs.values.fire_swipe == 2 and prefs.values.move_stick == 0, "independent keyboard adjustments")
	_choose(menu.RESET)
	_check(prefs.values.move_stick == 0, "stick reset asks twice")
	_choose(menu.RESET)
	_check(run.touch.move_sensitivity == 1.0 and run.touch.fire_sensitivity == 1.0, "reset both sticks")
	_check(run.touch.fire_direction == Vector2.ONE and run.invert_y == global_invert, "reset inversion on sticks tab only")
	_check(run.touch.look_index() == 2 and run.ads_sensitivity == Options.ZOOM_SPEED[1], "stick adjustment independent from aim and look")
	prefs.change(run, "touch", look)
	prefs.change(run, "ads", ads)
	_key(KEY_TAB)
	_check(menu.page == Options.GYRO_TAB, "gyro follows sticks")
	await _gyro()
	_key(KEY_TAB)
	_check(menu.page == 0, "mobile cycles six tabs")
	_key(KEY_4)

func _gyro() -> void:
	var gyro: Gyro = run.touch.gyro
	var prefs := run.options
	_check(not gyro.available and gyro.mode == Gyro.OFF, "no synthetic sensor by default")
	_choose(menu.GYRO_MODE + Gyro.ALWAYS)
	_key(KEY_K)
	_key(KEY_RIGHT)
	_check(gyro.mode == Gyro.OFF and not menu.is_processing(), "missing sensor accepted input")
	await _capture("gyro-unavailable")
	gyro.available = true
	var ids := range(menu._tabs.size()) + [menu.EDIT, menu.RESET, menu.DONE, menu.CALIBRATE,
			menu.GYRO_MODE, menu.GYRO_MODE + 1, menu.GYRO_MODE + 2, menu.ROW + 1,
			menu.STICK_DOWN + 1, menu.STICK_UP + 1, menu.ROW + 2, menu.ROW + 3]
	var boxes: Array[Rect2] = []
	for id: int in ids:
		var box := menu.rect(id)
		_check(Rect2(Vector2.ZERO, menu.PANEL).encloses(box) and box.size.x >= 32 and box.size.y >= 32, "gyro control size")
		_check(menu._target(box.get_center()) == id and menu._target(box.end - Vector2.ONE) == id, "gyro hit test")
		for previous in boxes:
			_check(not previous.intersects(box), "overlapping gyro targets")
		boxes.append(box)
	_choose(menu.GYRO_MODE + Gyro.SCOPED)
	_check(gyro.mode == Gyro.SCOPED and gyro.sensitivity == 1.0, "scoped mode and default sensitivity")
	_key(KEY_RIGHT)
	_check(gyro.mode == Gyro.ALWAYS, "gyro keyboard mode")
	_choose(menu.GYRO_MODE + Gyro.SCOPED)
	var track := menu.rect(menu.ROW + 1)
	var low := menu._origin() + Vector2(track.position.x + menu.STICK_INSET, track.get_center().y)
	var high := low + Vector2(track.size.x - menu.STICK_INSET * 2, 0)
	_point(low, true)
	_drag(high)
	_point(high, false, true)
	_check(gyro.sensitivity == 1.0, "canceled gyro drag")
	for i in Options.GYRO_SPEED.size():
		_tap(low.lerp(high, float(i) / (Options.GYRO_SPEED.size() - 1)))
		_check(is_equal_approx(gyro.sensitivity, Options.GYRO_SPEED[i]), "gyro speed step")
	_choose(menu.STICK_UP + 1)
	_check(gyro.sensitivity == 3.0, "gyro max wrap")
	_choose(menu.STICK_DOWN + 1)
	_check(gyro.sensitivity == 2.5, "gyro decrement")
	_choose(menu.ROW + 2)
	_choose(menu.ROW + 3)
	_check(gyro.direction == -Vector2.ONE and run.touch.fire_direction == Vector2.ONE, "inversion leaked to fire")
	_choose(menu.ROW + 2)
	await _capture("gyro")
	var original := Input.get_gyroscope()
	var bias := Vector3(0.022, -0.035, 0.008)
	Input.set_gyroscope(bias)
	_choose(menu.CALIBRATE)
	for i in 35:
		menu._process(0.02)
	_check(menu.is_processing() and gyro.progress() > 0.5 and gyro.bias.is_zero_approx(), "calibration progress")
	await _capture("gyro-sampling")
	for i in 40:
		menu._process(0.02)
	_check(gyro.bias.is_equal_approx(bias) and not menu.is_processing(), "calibration applies offset")
	await _capture("gyro-ready")
	_key(KEY_K)
	Input.set_gyroscope(Vector3.ONE)
	for i in 18:
		menu._process(0.02)
	_check(gyro.calibration == Gyro.Calibration.MOVED and gyro.bias.is_equal_approx(bias), "shaking changed bias")
	_key(KEY_K)
	_key(KEY_K)
	_check(gyro.calibration == Gyro.Calibration.IDLE and not menu.is_processing(), "keyboard cancel")
	_choose(menu.CALIBRATE)
	_choose(Options.STICKS_TAB)
	_check(not menu.is_processing() and gyro.calibration == Gyro.Calibration.IDLE, "hidden page kept measuring")
	_key(KEY_6)
	_choose(menu.RESET)
	_check(gyro.mode == Gyro.SCOPED and gyro.bias == bias, "gyro reset needs confirmation")
	_choose(menu.RESET)
	_check(gyro.mode == Gyro.OFF and gyro.sensitivity == 1 and gyro.direction == Vector2.ONE and gyro.bias.is_zero_approx(), "reset gyro only")
	_check(prefs.values.fire_swipe == 8 and run.touch.fire_direction == Vector2.ONE, "reset touched fire settings")
	gyro.available = false
	Input.set_gyroscope(original)

func _gamepad() -> void:
	var pad := run.gamepad
	var prefs := run.options
	var old_touch: float = run.touch.move_sensitivity
	var old_mouse := run.sensitivity
	_choose(menu.PAD)
	_check(menu.page == Options.PAD_TAB and menu._focus == 0, "controller tuning from settings")
	_check(pad.speed == 1.0 and pad.move_dead == 0.18 and pad.look_dead == 0.16, "pad defaults")
	var ids := [menu.PAD, menu.EDIT, menu.DONE, menu.RESET]
	for base in [menu.ROW, menu.STICK_UP, menu.STICK_DOWN]:
		for row in 3:
			ids.append(base + row)
	var seen: Array[Rect2] = []
	for id: int in ids:
		var box := menu.rect(id)
		_check(box.size.y >= 32 and box.size.x >= 32 and Rect2(Vector2.ZERO, menu.PANEL).encloses(box), "pad targets inside settings")
		_check(menu._target(box.get_center()) == id and menu._target(box.end - Vector2.ONE) == id, "pad hit areas")
		for previous in seen:
			_check(not previous.intersects(box), "pad controls do not overlap")
		seen.append(box)
	for key: String in prefs.rows(Options.PAD_TAB):
		_check(menu.measure(menu.LABELS[key], 12, true) < 121, "pad text fits")
	_check(menu.measure("Раскладка HUD", 12, true) < menu.rect(menu.EDIT).size.x - 6, "HUD button still fits")
	await _capture("gamepad")
	var center := menu._origin() + menu.rect(menu.ROW).get_center()
	var right := center + Vector2(100, 0)
	_point(center, true)
	_drag(right)
	_check(pad.speed == 1.0, "speed changes on release")
	_point(right, false, true)
	_check(pad.speed == 1.0, "dismissed speed drag")
	_tap(right)
	_key(KEY_RIGHT)
	_check(pad.speed == 2.0, "upper sensitivity bound")
	_choose(menu.STICK_DOWN)
	_check(pad.speed == 1.9, "decrease sensitivity")
	_choose(menu.STICK_UP + 1)
	_choose(menu.STICK_DOWN + 2)
	_check(pad.move_dead == 0.2 and pad.look_dead == 0.14, "independent stick thresholds")
	_check(prefs.display("pad_move_dead") == "20%" and prefs.display("pad_look_dead") == "14%", "threshold percentages")
	_key(KEY_LEFT)
	_check(pad.look_dead == 0.12, "last adjusted slider kept focus")
	_choose(menu.RESET)
	_check(pad.speed == 1.9, "pad reset requires confirmation")
	_choose(menu.RESET)
	_check(pad.speed == 1.0 and pad.move_dead == 0.18 and pad.look_dead == 0.16, "pad reset")
	_check(run.touch.move_sensitivity == old_touch and run.sensitivity == old_mouse, "pad tuning is separate")
	_key(KEY_G)
	_check(menu.page == 0, "return to regular settings")
	_key(KEY_G)
	_key(KEY_TAB)
	_check(menu.page == 1, "leave pad page by tab")
	_choose(0)

func _persistence() -> void:
	var file := "user://arena-settings-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
	var prefs := Options.new()
	prefs.read(file, run.mobile)
	_check(prefs.change(run, "restore", 0) and prefs.change(run, "gun", 2), "save preferences")
	_check(not prefs.change(run, "gun", -1) and not prefs.change(run, "credits", 1), "invalid index and game data")
	var legacy := ConfigFile.new()
	_check(legacy.load(file) == OK, "open legacy controls")
	legacy.set_value("arena", "fire_stick", 1)
	legacy.set_value("arena", "fire_invert_x", 1)
	legacy.set_value("arena", "fire_invert_y", 1)
	_check(legacy.save(file) == OK, "store former velocity settings")
	var copy := Options.new()
	copy.read(file, run.mobile)
	_check(copy.values.restore == 0 and copy.values.gun == 2, "fresh instance restores settings")
	_check(copy.values.move_stick == 5 and copy.values.fire_swipe == 8, "legacy file gets stick defaults")
	_check(copy.values.swipe_invert_x == 0 and copy.values.swipe_invert_y == 0, "legacy camera direction")
	_check(copy.values.gyro_mode == Gyro.OFF and copy.values.gyro_speed == 5, "legacy saves start gyro off")
	_check(copy.multiplier("pad_look") == 1.0 and copy.multiplier("pad_move_dead") == 0.18
			and copy.multiplier("pad_look_dead") == 0.16, "gamepad defaults for legacy users")
	_check(copy.change(run, "pad_look", 3) and copy.change(run, "pad_move_dead", 5)
			and copy.change(run, "pad_look_dead", 7), "save gamepad tuning")
	var gyro := Gyro.new()
	gyro.set_bias(Vector3(0.02, -0.03, 0.001))
	_check(copy.change(run, "gyro_speed", 8) and copy.change(run, "gyro_mode", Gyro.SCOPED)
			and copy.change(run, "gyro_invert_y", 1) and copy.save_calibration(gyro), "save gyro settings")
	_check(copy.change(run, "swipe_invert_x", 1) and copy.change(run, "swipe_invert_y", 1), "save fire direction")
	_check(copy.change(run, "move_stick", 1) and copy.change(run, "fire_swipe", 13), "save both sticks")
	_check(not copy.change(run, "move_stick", 11) and not copy.change(run, "fire_swipe", -1), "reject invalid stick changes")
	prefs.read(file, run.mobile)
	var restored := Gyro.new()
	prefs.load_calibration(restored)
	_check(prefs.multiplier("pad_look") == 0.7 and prefs.multiplier("pad_move_dead") == 0.10
			and prefs.multiplier("pad_look_dead") == 0.14, "restore gamepad independently")
	_check(restored.bias.is_equal_approx(gyro.bias) and prefs.values.gyro_mode == Gyro.SCOPED and
			prefs.values.gyro_speed == 8 and prefs.values.gyro_invert_y == 1, "restore gyro and bias")
	_check(prefs.values.move_stick == 1 and prefs.values.fire_swipe == 13 and prefs.values.gun == 2 and prefs.values.restore == 0, "stick persistence preserves other choices")
	_check(prefs.values.swipe_invert_x == 1 and prefs.values.swipe_invert_y == 1, "both axes persist")
	prefs.apply(run, "move_stick")
	prefs.apply(run, "fire_swipe")
	_check(run.touch.move_sensitivity == 0.6 and run.touch.fire_sensitivity == 1.5, "restored stick multipliers")
	var cfg := ConfigFile.new()
	_check(cfg.load(file) == OK, "read settings file")
	cfg.set_value("arena", "gun", 99)
	cfg.set_value("arena", "pad_look_dead", -2)
	cfg.set_value("arena", "pad_move_dead", "bad")
	cfg.set_value("arena", "step", "oops")
	cfg.set_value("arena", "ads", -5)
	cfg.set_value("arena", "weapon", 4)
	cfg.set_value("arena", "move_stick", 11)
	cfg.set_value("arena", "fire_swipe", "4")
	cfg.set_value("arena", "swipe_invert_x", 2)
	cfg.set_value("arena", "gyro_mode", 3)
	cfg.set_value("arena", "gyro_bias", Vector3.ONE)
	_check(cfg.save(file) == OK, "write test settings")
	copy.read(file, run.mobile)
	copy.load_calibration(restored)
	_check(copy.multiplier("pad_look") == 0.7 and copy.multiplier("pad_look_dead") == 0.16
			and copy.multiplier("pad_move_dead") == 0.18, "malformed gamepad values reset separately")
	_check(restored.bias.is_zero_approx() and copy.values.gyro_mode == Gyro.OFF and copy.values.gyro_speed == 8,
			"bad gyro data reset independently")
	_check(copy.values.gun == 5 and copy.values.step == 5 and copy.values.ads == 4 and copy.values.restore == 0, "bad choices reset independently")
	_check(not copy.values.has("weapon"), "no local authority over gear")
	_check(copy.values.move_stick == 5 and copy.values.fire_swipe == 8, "malformed stick data resets independently")
	_check(copy.values.swipe_invert_x == 0 and copy.values.swipe_invert_y == 1, "bad horizontal value preserves vertical")
	for old in Options.SCALE.size():
		cfg.set_value("arena", "scale", old)
		_check(cfg.save(file) == OK, "legacy file")
		copy.read(file, run.mobile)
		_check(copy.values.scale == old and copy.values.quality == [0, 0, 1, 1, 2][old], "preserve legacy scale")
	_check(copy.change(run, "quality", 0) and copy.change(run, "scale", 3), "write custom sharpness")
	prefs.read(file, run.mobile)
	_check(prefs.values.quality == 0 and prefs.values.scale == 3, "custom sharpness survives restart")
	_check(prefs.change(run, "quality", 1), "write medium profile")
	copy.read(file, run.mobile)
	_check(copy.values.quality == 1 and copy.values.scale == 2, "profile replaces custom scale")
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(file)) == OK, "remove temporary file")

func _start() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	menu = run.settings
	await physics_frame
	var prefs := run.options
	_check(run.mode == Run.Mode.TITLE and not run.hands.visible and prefs._path.is_empty(), "clean launch")
	_tap(run.front.button("settings").get_center())
	_check(run.mode == Run.Mode.SETTINGS and menu.visible and run.restore_aim, "title opens controls")
	await _capture("controls")
	await _gamepad()
	_choose(SettingsPanel.HELP)
	_check(menu.page == Options.HELP_TAB and prefs.values.assist == 0, "assistance opt in")
	_choose(SettingsPanel.ROW)
	_check(prefs.values.assist == 1, "ADS assistance")
	await _capture("assist")
	_choose(SettingsPanel.RESET)
	_choose(SettingsPanel.RESET)
	_check(prefs.values.assist == 0, "no assistance after reset")
	_choose(SettingsPanel.COMFORT)
	_check(menu.page == Options.COMFORT_TAB, "comfort controls")
	var start := run.runner.shot_origin()
	var ray := run.runner.shot_directions()
	for i in 4:
		_choose(SettingsPanel.ROW + i)
	_check(run.runner.stable_view and run.runner.soft_flash and not prefs.values.awards and not prefs.values.replay, "reduce effects")
	_check(run.runner.shot_origin() == start and run.runner.shot_directions() == ray, "unchanged shooting geometry")
	await _capture("comfort")
	_choose(SettingsPanel.RESET)
	_choose(SettingsPanel.RESET)
	_check(not run.runner.stable_view and not run.runner.soft_flash and prefs.values.awards and prefs.values.replay, "restore effects")
	_choose(0)
	var center := menu._origin() + menu.rect(SettingsPanel.ROW).get_center()
	_point(center, true)
	_point(center + Vector2(130, 0), false)
	_check(run.restore_aim, "drag does not toggle")
	_choose(SettingsPanel.ROW)
	_check(not run.restore_aim, "restore aim opt out")
	var base := run.sensitivity
	_choose(SettingsPanel.ROW + 1)
	_check(run.touch.look_index() == 2 if run.mobile else is_equal_approx(run.sensitivity, base * 1.35), "sensitivity")
	_choose(SettingsPanel.ROW + 2, true)
	_choose(SettingsPanel.ROW + 3)
	_check(run.invert_y and is_equal_approx(run.ads_sensitivity, 0.9), "invert and aim modifiers")
	_choose(SettingsPanel.RESET)
	_check(not run.restore_aim, "reset asks twice")
	_choose(SettingsPanel.RESET)
	_check(run.restore_aim and not run.invert_y and run.touch.look_index() == 1 and is_equal_approx(run.sensitivity, base), "reset tab")
	_key(KEY_TAB)
	_check(menu.page == 1, "tab navigation")
	await _capture("hud")
	for i in 4:
		_choose(SettingsPanel.ROW + i)
	_check(not run.show_damage and not run.show_direction and run.hud.stats_enabled and run.hud._dot_color == Options.TINT[1], "HUD options")
	_choose(2)
	await _capture("display")
	_graphics()
	var limit: int = prefs.values.fps
	for i in 4:
		_choose(SettingsPanel.ROW + i, true)
	_check(prefs.values.fps == limit - 1 and prefs.values.quality == 0 and run.palette.visible, "display settings")
	_check((prefs.values.opacity == 3 if run.mobile else prefs.values.fullscreen == 1), "platform preference")
	_choose(SettingsPanel.ROW + 2)
	_choose(3)
	_choose(SettingsPanel.ROW)
	_check(not run.sound.muted, "audio master")
	for i in range(1, 4):
		for step in i:
			_choose(SettingsPanel.ROW + i, true)
	_check(is_equal_approx(run.sound.gun_level, 0.8) and is_equal_approx(run.sound.step_level, 0.6) and is_equal_approx(run.sound.effect_level, 0.4), "independent channels")
	await _capture("audio")
	_choose(SettingsPanel.ROW)
	_check(run.sound.muted, "mute")
	await _sticks()
	_choose(SettingsPanel.EDIT)
	_check(run.mode == Run.Mode.HUD_EDIT and run.editor.visible, "HUD editor from title")
	await _capture("layout")
	_tap(run.editor.button("buttons").get_center())
	_tap(run.editor.button("jump").get_center())
	await _capture("buttons")
	_check(not run.touch.touch_layout.enabled("jump"), "hide jump")
	run._focus_lost()
	_check(run.mode == Run.Mode.TITLE and not run.hands.visible and run.touch.touch_layout.enabled("jump"), "background cancels draft without entering game")
	_key(KEY_F1)
	_choose(SettingsPanel.DONE)
	_check(run.mode == Run.Mode.TITLE and run.ticks == 0 and not run.online, "done does not deploy")
	run.reset()
	_check(run.hands.visible and run.runner.camera.current, "first person camera")
	if run.mobile:
		_check(is_equal_approx(run.touch.modulate.a, 0.85), "control opacity in game")
		_tap(run.touch.pause)
		_tap(run.touch.settings_button().get_center())
	else:
		_key(KEY_ESCAPE)
		_tap(run.hud.settings_button.get_center())
	_check(run.mode == Run.Mode.SETTINGS, "settings in pause")
	_key(KEY_1)
	_key(KEY_ENTER)
	_check(not run.restore_aim and not run.show_damage and run.sound.muted, "values survive menu transitions")
	run.navigate_back()
	_check(run.mode == Run.Mode.PAUSE, "return to pause")
	run.navigate_back()
	_key(KEY_F1)
	_key(KEY_ESCAPE)
	var cmd := run.take_command()
	_check(run.mode == Run.Mode.PLAY and not cmd.shoot and not cmd.jump and not cmd.reload and not cmd.aim, "settings did not fire or move")
	_persistence()
	if not failed:
		print("PASS: ", checks, " settings, persistence, HUD editor, focus and navigation checks, touch=", run.mobile)
	quit(1 if failed else 0)
