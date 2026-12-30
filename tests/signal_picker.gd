extends "res://tests/team_signals.gd"
## Exercise ordinary input dispatch for offline practice and a synthetic team.
const Picker = preload("res://logic/signal_picker.gd")
const Layout = preload("res://logic/touch_layout.gd")
var sent: Array[int] = []

func _key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	run._input(event)

func _mouse(down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_MIDDLE
	event.pressed = down
	run._input(event)

func _finger(at: Vector2, down: bool, id := 1, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.pressed = down
	event.index = id
	event.position = at
	event.canceled = canceled
	run._input(event)

func _drag(at: Vector2, id := 1) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = at
	run._input(event)

func _layout() -> void:
	for size: Vector2 in [Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]:
		for safe: Rect2 in [Rect2(Vector2.ZERO, size), Rect2(Vector2(24, 5), size - Vector2(42, 12))]:
			var layout := Layout.new()
			layout.resize(size, safe)
			var point: Vector2 = layout.points.ping
			_check(layout.hit("ping", point) and layout.fits("ping", point), "available hit target on %s" % size)
			var old := (point - layout.safe.position) / layout.safe.size
			layout.read({"positions": {"jump": old}})
			layout.resize(size, safe)
			_check(layout.points.jump.distance_to(point) <= 1, "saved jump has priority")
			_check(layout.fits("ping", layout.points.ping), "new button moved to a free position")
			layout.toggle("ping")
			var copy := Layout.new()
			copy.read(layout.snapshot())
			copy.resize(size, safe)
			_check(not copy.enabled("ping") and not copy.hit("ping", copy.points.ping), "hidden after load")

func _solo() -> void:
	_key(KEY_Z)
	_key(KEY_Z, false)
	var rows := run.callouts.messages.rows
	_check(sent.is_empty() and rows.size() == 1 and rows[0].kind == Kind.HERE, "offline sighting only")
	if rows.is_empty():
		return
	var eye := run.runner.eye()
	var end := eye - run.runner.camera.global_basis.z * 90
	_check(rows[0].at.is_equal_approx(run.trace(eye, end).get("position", end)), "mark ray")
	_key(KEY_Z)
	_key(KEY_1)
	_key(KEY_1, false)
	_key(KEY_Z, false)
	_check(rows.size() == 2 and rows[0].at == Vector3(28.8, 2.4, -60.4), "local site A")
	run.change_mode(Run.Mode.MAP)
	await _capture("practice")
	run.reset()
	_check(rows.is_empty(), "practice restart clears marks")

func _desktop() -> void:
	var picker := run.callouts.picker
	var weapon := run.runner.weapon
	var yaw := run.runner.yaw
	_key(KEY_Z)
	_key(KEY_Z, false)
	_mouse(true)
	_mouse(false)
	_check(sent == [Kind.HERE, Kind.HERE], "keyboard and middle mouse")
	_key(KEY_Z)
	picker._process(0.3)
	_key(KEY_3)
	await _capture("keys")
	_key(KEY_3, false)
	_key(KEY_Z, false)
	_check(sent.back() == Kind.COVER and run.runner.weapon == weapon, "command number does not switch weapon")
	_mouse(true)
	picker._process(0.3)
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(30, 24)
	run._input(move)
	_mouse(false)
	_check(sent.back() == Kind.HELP and run.runner.yaw == yaw, "mouse release")
	var before := sent.size()
	_key(KEY_Z)
	picker._process(0.3)
	_key(KEY_Z, false)
	_key(KEY_Z)
	_key(KEY_ESCAPE)
	_key(KEY_Z, false)
	_key(KEY_Z)
	picker._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_key(KEY_Z, false)
	_check(sent.size() == before and run.mode == Run.Mode.PLAY, "empty hold, Esc and focus loss cancel commands")

func _mobile() -> void:
	var picker := run.callouts.picker
	var pad = run.touch
	var home: Vector2 = pad.touch_layout.points.ping
	var before := sent.size()
	await _capture("button")
	_finger(home, true)
	_finger(home, false)
	_check(sent.size() == before + 1 and sent.back() == Kind.HERE, "short press")
	_finger(pad.stick_home + Vector2.UP * 30, true, 5)
	for k in range(1, 5):
		_finger(home, true)
		picker._process(0.30)
		_check(pad.touch_layout.safe.encloses(picker._panel), "safe touch panel")
		_check(not pad.touch_layout.toolbar.intersects(picker._panel), "scoreboard remains visible")
		var pos := picker.option(k).get_center()
		_drag(pos)
		if k == Kind.HELP:
			await _capture("commands")
		_finger(pos, false)
		_check(sent.back() == k, "drag release %d" % k)
		var cmd := run.take_command()
		_check(cmd.move.x > 0.9 and not cmd.shoot and cmd.look.is_zero_approx(), "second finger keeps moving")
	_finger(pad.stick_home, false, 5)
	before = sent.size()
	_finger(home, true)
	_finger(home, false, 1, true)
	_finger(home, true)
	picker._process(0.30)
	_finger(home, false)
	_finger(home, true)
	run.runner.hp = 0
	picker._process(0.01)
	run.runner.hp = 100
	_finger(home, false)
	_check(before == sent.size(), "canceled, idle and dead release")
	pad.touch_layout.toggle("ping")
	run.callouts.sync()
	_check(not picker.visible, "hidden control")
	_finger(home, true)
	_finger(home, false)
	_check(before == sent.size(), "no invisible touch target")
	pad.touch_layout.toggle("ping")
	var moved: Vector2 = pad.touch_layout._nearest_free("ping", Vector2(412, 68))
	pad.touch_layout.move("ping", moved)
	run.callouts.sync()
	_finger(moved, true)
	picker._process(0.30)
	_check(moved != home and pad.touch_layout.safe.encloses(picker._panel), "panel from right edge")
	var target := picker.option(Kind.B).get_center()
	_drag(target)
	await _capture("mirrored")
	_finger(target, false)
	_check(sent.size() == before + 1 and sent.back() == Kind.B, "moved hit region")
	pad.touch_layout.reset()

func _limits() -> void:
	var before := sent.size()
	var picker := run.callouts.picker
	_key(KEY_Z)
	run.life += 1
	_key(KEY_Z, false)
	_key(KEY_Z)
	run.change_mode(Run.Mode.MAP)
	run.change_mode(Run.Mode.PLAY)
	_key(KEY_Z, false)
	_key(KEY_Z)
	run.spectator.active = true
	picker._process(0.05)
	_key(KEY_Z, false)
	run.spectator.active = false
	run.local_team = -1
	run.arena.room_state.rules.mode = Rules.FFA
	run.callouts.sync()
	_key(KEY_Z)
	_key(KEY_Z, false)
	_check(sent.size() == before and not picker.visible, "respawn, menu, spectator and free-for-all")
	_check(run.callouts.messages.rows.is_empty(), "await authoritative response")

func _drive() -> void:
	_layout()
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	await physics_frame
	run.callouts.requested.connect(func(k): sent.append(k))
	await _solo()
	_room()
	await _desktop()
	if run.mobile:
		await _mobile()
	_limits()
	run.free()
	if not failed:
		print("PASS signal picker: ", checks, " checks, practice, hold, drag, keyboard, mouse, touch=", "--touch" in OS.get_cmdline_user_args())
	quit(1 if failed else 0)
