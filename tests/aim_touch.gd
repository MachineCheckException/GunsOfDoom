extends SceneTree
## Touch-only test. Route events through Dust II without sockets or OS input.
const Run = preload("res://logic/dust_run.gd")
const Pad = preload("res://logic/touch_panel.gd")
const Command = preload("res://logic/controls.gd")
const SIZES := [Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]
var run: Run
var pad: Pad
var failures := 0
var draws := 0

func _initialize() -> void:
	if "--touch" not in OS.get_cmdline_user_args():
		printerr("FAIL use -- --touch --mute")
		quit(1)
		return
	_test.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL touch aim: ", message)

func _press(id: int, pos: Vector2, down := true, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = pos
	event.pressed = down
	event.canceled = canceled
	run._input(event)

func _drag(id: int, pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = pos
	run._input(event)

func _tap(pos: Vector2) -> void:
	_press(0, pos)
	_press(0, pos, false)

func _sample() -> Command:
	var cmd := Command.new()
	pad.sample(cmd)
	return cmd

func _layout() -> void:
	pad.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	for size: Vector2 in SIZES:
		pad.size = size
		pad.layout_controls()
		var aim := pad.aim_button
		var radius := pad.SCOPE_RADIUS
		_check(Rect2(Vector2.ZERO, size).encloses(Rect2(aim, Vector2.ZERO).grow(radius)),
			"clipped scope on %s" % size)
		_check(aim.y < pad.fire.y and aim.distance_to(pad.fire) < 80, "too far from fire")
		var circles := [pad.stick_home, pad.fire, pad.reload_button, pad.jump, pad.duck, pad.pause]
		var radii := [44, 32, 25, 25, 25, 23]
		for i in circles.size():
			_check(aim.distance_to(circles[i]) > radius + radii[i], "overlapping control %d" % i)
		for box: Rect2 in [pad.weapon.grow(5), pad.armory.grow(4), pad.health, pad.map.grow(4),
				Rect2(pad.center - Vector2(70, 50), Vector2(140, 90))]:
			_check(aim.distance_to(aim.clamp(box.position, box.end)) > radius, "covered HUD on %s" % size)
		_tap(aim + Vector2.DOWN * (radius - 1))
		var cmd := _sample()
		_check(cmd.aim and not cmd.shoot and not cmd.jump and not cmd.reload, "miss at lower rim")
		pad.release_all()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _toggle() -> void:
	var at := pad.aim_button
	_press(0, at)
	_drag(0, at + Vector2(3, -2))
	_drag(0, at + Vector2(7, 0))
	_press(0, at + Vector2(7, 0), false)
	var cmd := _sample()
	_check(cmd.aim and cmd.look.is_zero_approx(), "thumb jitter canceled a tap or moved the view")
	_tap(at)
	_check(not _sample().aim, "second tap did not turn aim off")
	_tap(at)
	_tap(at)
	_check(not _sample().aim, "double tap latched aim")
	_press(1, at)
	_press(2, at)
	_press(2, at, false)
	_check(_sample().aim, "second finger stole the scope")
	_press(1, at, false, true)
	_check(not _sample().aim, "canceled aim remained active")
	_press(0, at)
	_drag(0, at + Vector2.RIGHT * 6)
	pad._scope_start -= pad.TAP_MSEC + 1
	_drag(0, at + Vector2.RIGHT * 6.5)
	cmd = _sample()
	_check(cmd.aim and cmd.look.x > 0 and cmd.look.x < 0.01, "fine adjustment after long press")
	_press(0, at, false)
	_check(not _sample().aim, "long press became a toggle")

func _gesture() -> void:
	var at := pad.aim_button
	_press(1, pad.stick_home + Vector2.UP * 36)
	_press(2, at)
	_drag(2, pad.fire)
	var cmd := _sample()
	_check(cmd.aim and cmd.move.x > 0.9 and not cmd.shoot and cmd.look.y < 0, "drag crossed into fire")
	_press(3, pad.fire)
	_drag(2, pad.fire + Vector2(15, -12))
	cmd = _sample()
	_check(cmd.aim and cmd.move.x > 0.9 and cmd.shoot and cmd.look.x > 0 and cmd.look.y > 0, "three fingers")
	_press(2, at, false)
	cmd = _sample()
	_check(not cmd.aim and cmd.shoot and cmd.move.x > 0.9, "temporary aim release canceled move/fire")
	_press(3, pad.fire, false)
	_tap(at)
	_press(2, pad.fire)
	_drag(2, at)
	cmd = _sample()
	_check(cmd.aim and cmd.shoot and cmd.move.x > 0.9 and cmd.look.y > 0, "two thumbs")
	_press(2, at, false)
	_press(1, pad.stick_home, false)
	_press(2, at)
	_drag(2, at + Vector2.LEFT * 18)
	_press(2, at, false)
	_check(_sample().aim, "drag dropped a previous toggle")
	pad.cancel_aim()

func _interruptions() -> void:
	var at := pad.aim_button
	_press(1, at)
	pad.cancel_aim()
	_drag(1, at + Vector2.RIGHT * 18)
	_press(1, at, false)
	var cmd := _sample()
	_check(not cmd.aim and cmd.look.x > 0, "canceled drag retoggled or lost camera control")
	_tap(at)
	_tap(pad.map.get_center())
	_tap(pad.center)
	_check(run.mode == Run.Mode.PLAY and not _sample().aim, "map left aim held")
	_press(1, at)
	pad.release_all()
	_press(1, at, false)
	_check(not _sample().aim, "old release reactivated aim")
	run.runner.reload_ticks = 5
	_tap(at)
	_check(not _sample().aim and not pad.aim_requested(), "queued aim while reloading")
	run.runner.reload_ticks = 0
	pad.restore_aim()
	run.runner.reload_ticks = 5
	_check(not _sample().aim and pad.aim_requested(), "lost or sent aim during reload")
	run.runner.reload_ticks = 0
	_check(_sample().aim, "did not restore zoom")
	run.runner.reload_ticks = 5
	_tap(at)
	run.runner.reload_ticks = 0
	_check(not _sample().aim and not pad.aim_requested(), "reload tap did not cancel zoom return")
	run.runner.hp = 0
	_tap(at)
	_check(not _sample().aim, "aimed while dead")
	run.runner.hp = 100
	_tap(pad.pause)
	var speed := pad.look_index()
	pad.set_look_index((speed + 1) % Pad.AIM_SPEEDS.size())
	_check(not pad._use_settings() and pad.look_index() != speed
		and get_meta("touch_aim") == pad.look_index(), "automated session sensitivity")
	_tap(pad._area(0).get_center())

func _test() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.change_mode(Run.Mode.PLAY)
	pad = run.touch
	_layout()
	_toggle()
	_gesture()
	_interruptions()
	pad.draw.connect(func(): draws += 1)
	_tap(pad.aim_button)
	await process_frame
	await process_frame
	_check(draws == 1 and _sample().aim, "scope did not highlight")
	draws = 0
	for tick in 10:
		_sample()
		await process_frame
	_check(draws == 0, "idle scope repainted")
	pad.cancel_aim()
	await process_frame
	await process_frame
	_check(draws == 1 and not _sample().aim, "scope highlight did not clear")
	print("PASS" if failures == 0 else "FAIL", " touch aim, 4 layouts, taps, drag, multitouch, cancellation and cache")
	quit(1 if failures else 0)
