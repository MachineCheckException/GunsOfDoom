extends SceneTree
## Actual range and collision mask, with keyboard, system cancellation,
## mobile HUD draft replacement and the same preview used by a live match.
const Run = preload("res://logic/dust_run.gd")
const Slot = preload("res://logic/gear_slot.gd")
const View = preload("res://logic/ordnance_view.gd")
const Gear = Slot.Gear
const MASK := Run.RangeSession.MASK
var game: Run = preload("res://scenes/dust_run.tscn").instantiate()
var slot := Slot.new()
var authority := Gear.new()
var view := View.new()
var uses: Array[int] = []
var failures := 0
var space: PhysicsDirectSpaceState3D

func _initialize() -> void:
	game.automated = true
	root.add_child(game)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL gear slot ", why)

func _key(code: Key, down: bool, echo := false) -> bool:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = down
	key.echo = echo
	return slot.handle(key)

func _press(at: Vector2, down: bool, index := 6, canceled := false) -> bool:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = down
	event.canceled = canceled
	return slot.handle(event)

func _drag(at: Vector2, index := 6) -> bool:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	return slot.handle(event)

func _preview() -> void:
	slot.preview(game.runner.eye(),-game.runner.camera.global_basis.z,space,MASK)
	view.tick(Gear.DT)

func _use(kind: int) -> void:
	uses.append(kind)
	if kind in Slot.THROWABLE:
		authority.launch(kind,0,game.runner.eye(),-game.runner.camera.global_basis.z)

func _keyboard() -> void:
	slot.bind(false,null,view)
	_check(not slot.visible and not _key(KEY_X,true), "empty interception")
	slot.present(Gear.FRAG)
	_check(_key(KEY_X,true) and slot.preparing(), "keyboard did not hold")
	_preview()
	_check(view.trails.arc.size() > 5 and uses.is_empty(), "missing preview")
	_key(KEY_X,true,true)
	_check(_key(KEY_ESCAPE,true) and not slot.preparing(), "Esc")
	_key(KEY_X,false)
	_check(uses.is_empty() and view.trails.arc.is_empty(), "late release after Escape")
	_key(KEY_X,true)
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	_check(slot.handle(right) and not slot.preparing(), "right click cancel")
	_key(KEY_X,true)
	slot.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_key(KEY_X,false)
	_check(uses.is_empty(), "lost focus")
	_key(KEY_X,true)
	slot.present(Gear.FLASH)
	_key(KEY_X,false)
	_check(uses.is_empty(), "changed item while held")
	_key(KEY_X,true)
	_key(KEY_X,false)
	_key(KEY_X,false)
	_check(uses == [Gear.FLASH] and view.count() == 1, "duplicate keyboard use")
	view.clear()
	authority.reset()
	uses.clear()
	slot.present(Gear.MEDKIT,0,false,.33)
	_key(KEY_X,true)
	_check(slot.visible and not slot.preparing() and is_equal_approx(slot.progress,.33), "medkit busy")
	slot.present(Gear.MINE)
	_key(KEY_X,true)
	_preview()
	_check(view.trails.arc.is_empty(), "arc on placement")
	_key(KEY_X,false)
	_check(uses == [Gear.MINE], "placement")
	uses.clear()

func _touch() -> void:
	var pad = game.touch
	slot.bind(true,pad,view)
	slot.present(Gear.SMOKE)
	var start := slot.center
	_check(start == pad.touch_layout.points.gear and _press(start,true), "start")
	_preview()
	_check(not view.trails.arc.is_empty(), "no touch arc")
	_check(not _press(pad.stick_home,true,2) and not _drag(pad.stick_home,2), "stole movement")
	_press(start,false,1)
	_check(slot.preparing(), "second finger released")
	_drag(slot.cancel_area.get_center())
	_check(view.trails.arc.is_empty(), "cancel left preview")
	_press(slot.cancel_area.get_center(),false)
	_check(not slot.preparing() and uses.is_empty(), "drag cancel")
	_press(start,true)
	_press(start,false,6,true)
	_check(uses.is_empty() and not slot.preparing(), "system cancel")
	_press(start,true)
	_preview()
	slot.cancel()
	_press(start,false)
	_check(uses.is_empty() and view.trails.arc.is_empty(), "interrupted use")
	_press(start,true)
	slot.present(Gear.SMOKE,1,false)
	_press(start,false)
	_check(uses.is_empty(), "lost permission")
	slot.present(Gear.SMOKE)
	_press(start,true)
	_press(start,false)
	_check(uses == [Gear.SMOKE] and authority.active(), "missing throw")
	for i in Gear.SMOKE_FUSE:
		authority.step(space,MASK,{})
		view.tick(Gear.DT)
	_check(authority.snapshot()[0].op == Gear.FIELD and view.count() == 1, "practice smoke")
	_check(not game.online and not game.bot_match and game.range_session.drill.report.shots == 0, "range contamination")
	authority.reset()
	view.clear()
	# Saving the HUD editor replaces the touch layout object. Keep the
	# original slot binding and require it to follow the saved draft.
	game.change_mode(Run.Mode.PAUSE)
	game.open_settings()
	game.edit_controls()
	_check(game.mode == Run.Mode.HUD_EDIT, "editor")
	game.editor._apply("buttons")
	game.editor._apply("gear")
	game.editor._apply("done")
	game.editor._apply("save")
	game.navigate_back()
	game.change_mode(Run.Mode.PLAY)
	slot.present(Gear.SMOKE)
	_check(not pad.touch_layout.enabled("gear") and not slot.visible and not _press(start,true), "hidden slot still active")
	pad.touch_layout.toggle("gear")
	slot.present(Gear.FRAG)
	_check(slot.visible and slot.center == pad.touch_layout.points.gear, "restore")
	_press(slot.center,true)
	slot.present(0)
	_check(not slot.preparing() and not slot.visible, "empty while preparing")

func _run() -> void:
	await process_frame
	game.begin_range()
	await physics_frame
	space = game.get_world_3d().direct_space_state
	game.get_node("Interface").add_child(slot)
	game.add_child(view)
	view.bind(game.sound,game.runner.camera,game.get_node("Interface"))
	slot.used.connect(_use)
	authority.event.connect(view.show_event)
	_keyboard()
	if game.mobile:
		_touch()
	game.return_to_title()
	print("FAIL " if failures else "PASS ", "gear slot, touch=", game.mobile, ", errors=",failures)
	quit(1 if failures else 0)
