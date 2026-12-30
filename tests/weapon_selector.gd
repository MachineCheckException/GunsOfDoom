extends SceneTree
## Arena touch input, including stale inventory and interrupted gestures.
const Run = preload("res://logic/dust_run.gd")
const Pad = preload("res://logic/touch_panel.gd")
const Guns = preload("res://logic/ballistics.gd")
const Selector = preload("res://logic/weapon_selector.gd")
const FINGER := 3
var run: Run
var pad: Pad
var picker: Selector
var failures := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--touch" not in args:
		printerr("use -- --touch --mute")
		quit(1)
		return
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _capture(label: String) -> void:
	if not photos.is_empty():
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		_check(frame.save_png(photos.path_join(label + ".png")) == OK, "capture " + label)

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL selector: ", message)
		failures += 1

func _layout() -> void:
	var menu := Selector.new()
	for extent: Vector2 in [Vector2(480, 270), Vector2(585, 270), Vector2(853, 384)]:
		var safe := Rect2(Vector2(19, 3), extent - Vector2(32, 7))
		var low := safe.position + Vector2(52, 21)
		var high := safe.end - Vector2(52, 21)
		for count in range(1, 16):
			for x: float in [low.x, safe.get_center().x, high.x]:
				for y: float in [low.y, safe.get_center().y, high.y]:
					var anchor := Rect2(Vector2(x - 47, y - 15.5).round(), Vector2(94, 31))
					menu.begin(1, anchor.get_center(), (1 << count) - 1, 1, 1, 0)
					_check(not menu.track(anchor.get_center(), Selector.HOLD_MS - 1, anchor, safe), "early open")
					_check(menu.track(anchor.get_center(), Selector.HOLD_MS, anchor, safe), "hold threshold")
					_check(menu.cells.size() == count and safe.encloses(menu.panel.grow(3)), "clipped grid")
					_check(not anchor.grow(5).intersects(menu.panel.grow(3)), "button covered")
					for which: int in menu.cells:
						var cell := menu.cells[which]
						_check(menu.panel.encloses(cell) and cell.size.x >= 44 and cell.size.y >= 30, "tiny slot")
						_check(menu.hit(cell.get_center()) == which, "wrong target")
					menu.clear()

func _press(pos: Vector2, down := true, id := FINGER, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.pressed = down
	event.canceled = canceled
	event.position = pos
	run._input(event)

func _drag(pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = FINGER
	event.position = pos
	run._input(event)

func _hold() -> void:
	_press(pad.weapon.get_center())
	_check(picker.pointer == FINGER and picker.cells.is_empty(), "press opened before hold")
	picker.start_ms -= Selector.HOLD_MS
	_check(run.take_command().switch_to == 0 and not picker.cells.is_empty(), "hold made a selection")

func _tap() -> void:
	var at := pad.weapon.get_center()
	run.runner.owned_mask = 1 | (1 << (Guns.PISTOL - 1))
	_press(at)
	_check(run.take_command().switch_to == 0, "selection sent on press")
	_press(at + Vector2(2, 1), false)
	_check(run.take_command().switch_to == Guns.PISTOL and run.take_command().switch_to == 0, "quick swap")
	_press(at)
	_drag(at + Vector2(20, 0))
	_drag(at)
	_press(at, false)
	_check(run.take_command().switch_to == 0, "accidental tap after drag")
	_press(at)
	_press(at, false, FINGER, true)
	_check(run.take_command().switch_to == 0, "canceled press")
	_hold()
	_check(picker.cells.keys() == [1, Guns.PISTOL], "unowned weapon offered")
	_press(at, false)
	_check(run.take_command().switch_to == 0, "release at origin")
	run.runner.owned_mask = Guns.ALL_WEAPONS

func _choose() -> void:
	_press(pad.stick_home + Vector2.UP * 30, true, 1)
	_press(pad.fire, true, 2)
	_hold()
	_check(picker.cells.size() == Guns.WEAPON_COUNT, "free roam inventory")
	await _capture("selector")
	var target := picker.cells[Guns.RIVET].get_center()
	_drag(target)
	var cmd := run.take_command()
	_check(cmd.switch_to == 0 and picker.hovered == Guns.RIVET, "selection before release")
	_check(cmd.sprint and cmd.shoot and cmd.look.is_zero_approx(), "other fingers or camera disturbed")
	_press(pad.fire, false, 2)
	_press(pad.stick_home, false, 1)
	_press(target, true, 4)
	_press(target, false, 4)
	cmd = run.take_command()
	_check(picker.pointer == FINGER and not cmd.shoot and not cmd.reload and not cmd.aim and cmd.switch_to == 0,
			"second finger took ownership or activated an obscured control")
	_check(not picker.track(target, Time.get_ticks_msec(), pad.weapon, pad.touch_layout.safe), "idle redraw")
	await _capture("selected")
	_press(target, false)
	cmd = run.take_command()
	_check(cmd.switch_to == Guns.RIVET and picker.pointer == -1 and picker.cells.is_empty(), "release on RIVET")
	_check(run.runner.weapon == 1 and run.take_command().switch_to == 0, "duplicate or local equip")
	_hold()
	_drag(picker.cells[Guns.RIVET].get_center())
	_press(Vector2.ZERO, false)
	_check(run.take_command().switch_to == 0, "release outside")
	_hold()
	_press(picker.cells[1].get_center(), false)
	_check(run.take_command().switch_to == 0, "reselect current weapon")

func _interrupt() -> void:
	for reason: String in ["cancel", "pause", "layout", "death", "spawn", "changed", "lost", "hidden"]:
		_hold()
		var target := picker.cells[2].get_center()
		_drag(target)
		match reason:
			"pause":
				run.change_mode(Run.Mode.PAUSE)
				run.change_mode(Run.Mode.PLAY)
			"layout":
				pad.layout_controls()
			"death":
				run.runner.hp = 0
			"spawn":
				run.life += 1
			"changed":
				run.runner.weapon = 3
			"lost":
				run.runner.owned_mask = 1
			"hidden":
				pad.touch_layout.toggle("weapon")
		_press(target, false, FINGER, reason == "cancel")
		_check(run.take_command().switch_to == 0 and run.mode == Run.Mode.PLAY and picker.pointer == -1, reason)
		run.runner.hp = 100
		run.runner.weapon = 1
		run.runner.owned_mask = Guns.ALL_WEAPONS
		if reason == "hidden":
			_press(pad.weapon.get_center())
			_check(picker.pointer == -1, "hidden control")
			_press(pad.weapon.get_center(), false)
			pad.touch_layout.toggle("weapon")
	_hold()
	run.runner.owned_mask = 1
	run.take_command()
	_check(picker.cells.is_empty(), "stale choices remained visible")
	_press(pad.weapon.get_center(), false)

func _run() -> void:
	_layout()
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	pad = run.touch
	picker = pad._selector
	_tap()
	await _choose()
	_interrupt()
	var layout := pad.touch_layout
	var mirrored := {}
	for key: String in ["move", "weapon", "fire", "jump", "crouch", "armory", "aim", "reload"]:
		var point := (layout.points[key] - layout.safe.position) / layout.safe.size
		mirrored[key] = Vector2(1.0 - point.x, point.y)
	layout.read({"positions": mirrored})
	pad.layout_controls()
	_check(pad.stick_home.x > pad.center.x and pad.weapon.end.x < pad.center.x, "mirrored controls")
	run.runner.owned_mask = 1 | (1 << (Guns.PISTOL - 1))
	_hold()
	var sidearm := picker.cells[Guns.PISTOL].get_center()
	_drag(sidearm)
	await _capture("left")
	_press(sidearm, false)
	_check(run.take_command().switch_to == Guns.PISTOL, "left-side drag")
	print("PASS" if failures == 0 else "FAIL", " touch weapon selector, ", Guns.WEAPON_COUNT, " weapons")
	quit(1 if failures else 0)
