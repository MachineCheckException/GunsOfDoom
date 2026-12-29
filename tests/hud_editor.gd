extends SceneTree
## Exercise the same editor and controls as the match, offline and without
## reading or writing user preferences.
const Run = preload("res://logic/dust_run.gd")
const Pad = preload("res://logic/touch_panel.gd")
const Editor = preload("res://logic/hud_editor.gd")
const Layout = preload("res://logic/touch_layout.gd")
const SIZES := [Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]
const TARGET := Vector2(126, 91)
var run: Run
var pad: Pad
var editor: Editor
var failures := 0
var draws := 0

func _initialize() -> void:
	if "--touch" not in OS.get_cmdline_user_args():
		printerr("FAIL use -- --touch --mute")
		quit(1)
		return
	_test.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL hud editor: ", why)

func _press(pos: Vector2, down := true, id := 0, canceled := false) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = id
	ev.position = pos
	ev.pressed = down
	ev.canceled = canceled
	run._input(ev)

func _tap(pos: Vector2, id := 0) -> void:
	_press(pos, true, id)
	_press(pos, false, id)

func _button(key: String) -> void:
	_tap(editor.button(key).get_center())

func _drag(pos: Vector2, id := 0) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = id
	ev.position = pos
	run._input(ev)

func _mouse_drag(start: Vector2, finish: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.position = start
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	run._input(ev)
	var move := InputEventMouseMotion.new()
	move.position = finish
	run._input(move)
	ev.pressed = false
	ev.position = finish
	run._input(ev)

func _open() -> void:
	if run.mode == Run.Mode.PLAY:
		_tap(pad.pause)
	if run.mode == Run.Mode.PAUSE:
		_tap(pad.settings_button().get_center())
	_check(run.mode == Run.Mode.SETTINGS, "missing settings in pause")
	_tap(run.settings._origin() + run.settings.rect(run.settings.EDIT).get_center())
	_check(run.mode == Run.Mode.HUD_EDIT and editor.visible and pad.visible, "missing preview")

func _resume() -> void:
	_check(run.mode == Run.Mode.SETTINGS and not editor.visible, "editor did not close")
	run.navigate_back()
	_check(run.mode == Run.Mode.PAUSE, "lost pause after edit")
	_tap(pad._area(0).get_center())
	_check(run.mode == Run.Mode.PLAY, "resume")

func _validate(layout: Layout) -> void:
	var pause := layout.points.pause
	_check(layout.hit("pause", pause) and not layout.toggle("pause"), "pause can be hidden")
	for key: String in layout.points:
		var point := layout.points[key]
		_check(layout.hit(key, point) == layout.enabled(key), "hit test " + key)
		if not layout.enabled(key):
			continue
		var half := layout.half_size(key)
		_check(layout.safe.encloses(Rect2(point - half, 2 * half)), "clipped " + key)
		_check(layout.fits(key, point), "overlap " + key + " at " + str(layout.safe))

func _check_settings() -> void:
	var file := ConfigFile.new()
	_check(file.parse(pad._settings.encode_to_text()) == OK, "config serialization")
	_check(file.get_value("touch", "look_speed", -1) == 2, "HUD save erased look speed")
	var model := Layout.new()
	model.read(file.get_value("hud", "v1", {}))
	var normalized := (TARGET - Vector2.ONE) / (SIZES[0] - Vector2(2, 2))
	for size: Vector2 in SIZES:
		for usable in [Rect2(Vector2.ZERO, size), Rect2(Vector2(24, 5), size - Vector2(42, 12))]:
			model.resize(size, usable)
			_validate(model)
			var expected := model.safe.position + normalized * model.safe.size
			_check(model.points.jump.distance_to(expected) < 1.0, "jump drift on " + str(size))
	model.read({"positions": {"jump": Vector2.INF, "fire": "bad", "move": Vector2(-1, 2)},
		"hidden": ["pause", "unknown", "crouch"]})
	model.resize(SIZES[0], Rect2(Vector2.ZERO, SIZES[0]))
	_validate(model)
	_check(not model.enabled("crouch") and model.snapshot().positions.size() == 1, "bad config data")

func _draft() -> void:
	var original := pad.jump
	_open()
	_press(original)
	_drag(pad.pause)
	_press(pad.pause, false)
	_check(pad.jump == original, "drag covered pause")
	_press(original)
	_drag(TARGET)
	_tap(editor.button("save").get_center(), 2)
	_check(run.mode == Run.Mode.HUD_EDIT and pad.jump == TARGET, "second finger stole draft")
	_press(TARGET, false, 0, true)
	_check(pad.jump == original, "canceled drag moved jump")
	_press(original)
	_press(Vector2(-5, 96), false)
	_check(pad.jump.x == pad.touch_layout.safe.position.x + Layout.RADIUS.jump, "safe edge")
	_button("hide")
	_check(not pad.touch_layout.enabled("jump"), "could not hide jump")
	_button("buttons")
	_button("jump")
	_button("done")
	_check(pad.touch_layout.enabled("jump"), "could not restore jump")
	_button("cancel")
	_check(pad.jump == original and not has_meta("dust_hud"), "cancel committed draft")
	_open()
	_mouse_drag(original, TARGET)
	_button("save")
	_check(pad.jump == TARGET, "mouse drag")
	_check(pad.look_index() == 2 and not pad._use_settings(), "changed look speed or disk config")
	_check_settings()
	pad.set_look_index(1)
	_check(pad._settings.get_value("hud", "v1") == get_meta("dust_hud"), "look speed erased layout")
	_resume()
	_tap(original)
	_check(not run.take_command().jump, "old hit target")
	_tap(TARGET)
	_check(run.take_command().jump, "moved hit target")

func _all_hidden() -> void:
	_open()
	_button("buttons")
	await process_frame
	for key: String in Layout.BUTTONS:
		_button(key)
	_button("done")
	_button("save")
	_resume()
	for key: String in Layout.BUTTONS:
		_check(not pad.touch_layout.enabled(key), "still enabled " + key)
		_tap(pad.touch_layout.points[key])
		var cmd := run.take_command()
		_check(not cmd.jump and not cmd.shoot and not cmd.crouch and not cmd.aim and not cmd.reload
			and cmd.switch_to == 0 and cmd.move.is_zero_approx() and run.mode == Run.Mode.PLAY,
			"hidden control consumed input " + key)
	_open()
	_button("reset")
	run.navigate_back()
	_check(not pad.touch_layout.enabled("jump"), "back committed reset")
	_open()
	_button("buttons")
	_button("move")
	_button("done")
	_mouse_drag(pad.stick_home, Vector2(400, 180))
	_button("buttons")
	_button("fire")
	_button("done")
	_validate(pad.touch_layout)
	_check(pad.fire.distance_to(pad.stick_home) > 76, "restored fire under stick")
	_button("save")
	_resume()
	_press(pad.stick_home + Vector2.UP * 30)
	_press(Vector2(60, 110), true, 1)
	_drag(Vector2(95, 110), 1)
	var cmd := run.take_command()
	_check(cmd.look.x > 0 and cmd.move.x > 0.9 and not cmd.shoot, "right stick and left camera")
	_press(pad.stick_home, false)
	_press(Vector2(95, 110), false, 1)
	_open()
	_button("buttons")
	_button("reset")
	_button("save")
	_resume()
	_validate(pad.touch_layout)
	_check(pad.touch_layout.snapshot() == Layout.new().snapshot(), "reset did not clear overrides")

func _test() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.change_mode(Run.Mode.PLAY)
	pad = run.touch
	editor = run.editor
	pad.set_look_index(2)
	run.runner.weapon = 5
	run.runner.armor = 50
	for control: Control in [pad, editor, run.settings]:
		control.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
		control.size = SIZES[0]
	pad.layout_controls()
	_draft()
	await _all_hidden()
	_open()
	_mouse_drag(pad.jump, TARGET)
	await process_frame
	await process_frame
	editor.draw.connect(func(): draws += 1)
	for i in 4:
		await process_frame
	_check(draws == 0, "idle editor repaints")
	run.change_mode(Run.Mode.PAUSE)
	_check(pad.jump != TARGET and not pad._before_edit, "interrupted edit kept draft")
	print("PASS" if failures == 0 else "FAIL", " HUD editor, 8 safe areas, preview, move, hide, restore, reset, save, cancel")
	quit(1 if failures else 0)
