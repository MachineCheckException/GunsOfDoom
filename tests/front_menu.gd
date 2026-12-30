extends SceneTree
## Exercise both overlays without loading the arena or starting a connection.
const Front = preload("res://logic/front_menu.gd")
const Sides = preload("res://logic/duel_panel.gd")
const HOME := ["play", "settings", "exit"]
const MODES := ["friends", "bot", "teams", "roam", "duel", "campaign", "range", "back"]
var front := Front.new()
var sides := Sides.new()
var events := []
var failures := 0
var touch := false

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL front menu: ", why)

func _key(panel: Control, code: Key, echo := false) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = true
	key.echo = echo
	panel.handle(key)

func _press(panel: Control, pos: Vector2, down: bool, canceled := false, finger := 0) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if touch else InputEventMouseButton.new()
	if touch:
		event.index = finger
	else:
		event.button_index = MOUSE_BUTTON_LEFT
	event.position = pos
	event.pressed = down
	event.canceled = canceled
	panel.handle(event)

func _move(panel: Control, pos: Vector2) -> void:
	var event: InputEvent = InputEventScreenDrag.new() if touch else InputEventMouseMotion.new()
	event.position = pos
	panel.handle(event)

func _tap(panel: Control, pos: Vector2) -> void:
	_press(panel, pos, true)
	_press(panel, pos, false)

func _cancel(panel: Control, first: Vector2, second: Vector2) -> void:
	events.clear()
	_press(panel, first, true)
	_check(events.is_empty(), "activated on press")
	_move(panel, second)
	_move(panel, first)
	_press(panel, first, false)
	_press(panel, first, true)
	_press(panel, second, false)
	_press(panel, first, true)
	_press(panel, first, false, true)
	_press(panel, first, true)
	panel.hide()
	panel.show()
	_press(panel, first, false)
	if touch:
		_press(panel, first, true)
		_press(panel, second, true, false, 1)
		_press(panel, second, false, false, 1)
		_press(panel, first, false, true)
	_check(events.is_empty(), "swipe, stale release or second finger submitted a choice")

func _layout(frame: Rect2, boxes: Array) -> void:
	for i in boxes.size():
		var box: Rect2 = boxes[i]
		_check(frame.encloses(box), "button outside frame")
		_check(box.size.y >= 32 and box.size.x >= 32, "small touch target")
		for j in i:
			_check(not box.intersects(boxes[j]), "buttons overlap")

func _pages() -> void:
	front.begin()
	for page in [HOME, MODES]:
		var boxes := []
		for action in page:
			boxes.append(front.button(action))
		_layout(Rect2(Vector2.ZERO, front.size), boxes)
		_cancel(front, boxes[1].get_center(), boxes[2].get_center())
		_check(front.modes == (page == MODES), "canceled press changed page")
		if not front.modes:
			_check(front.button("teams") == Rect2(), "hidden modes still clickable")
			_press(front, boxes[0].get_center(), true)
			_check(not front.modes, "play acted before release")
			_press(front, boxes[0].get_center(), false)
			_check(front.modes and events.is_empty(), "play did not open mode selection")
		else:
			for action in MODES:
				_tap(front, front.button(action).get_center())
			_check(events == ["friends", "bot", "teams", "roam", "duel", "campaign", "range"], "mode actions")
			_check(not front.modes, "back did not restore home")
	events.clear()
	_tap(front, front.button("settings").get_center())
	_tap(front, front.button("exit").get_center())
	_check(events == ["settings", "exit"], "home actions")

func _teams() -> void:
	sides.edit("команда заполнена")
	_check(sides.message == "КОМАНДА ЗАПОЛНЕНА", "missing status message")
	_layout(Sides.CARD, [Sides.RED, Sides.YELLOW, Sides.BACK])
	var center := (sides.size * 0.5).round()
	_check(Rect2(-center, sides.size).encloses(Sides.CARD), "card outside frame")
	_cancel(sides, center + Sides.RED.get_center(), center + Sides.YELLOW.get_center())
	for i in 2:
		_tap(sides, center + sides.team_button(i).get_center())
	_tap(sides, center + Sides.BACK.get_center())
	_check(events == [0, 1, "cancel"], "team actions")
	sides.edit()
	_check(sides.message.is_empty(), "stale status on reopen")

func _keyboard() -> void:
	events.clear()
	front.begin()
	_move(front, Vector2.ZERO)
	_key(front, KEY_ENTER)
	_key(front, KEY_ENTER, true)
	_check(front.modes and events.is_empty(), "Enter or echo")
	_key(front, KEY_1)
	_key(front, KEY_KP_2)
	_key(front, KEY_3)
	_key(front, KEY_4)
	_key(front, KEY_5)
	_key(front, KEY_6)
	_key(front, KEY_7)
	_key(front, KEY_ESCAPE)
	_check(not front.modes, "escape")
	_key(front, KEY_DOWN)
	_key(front, KEY_ENTER)
	_key(front, KEY_TAB)
	_key(front, KEY_SPACE)
	_check(events == ["teams", "bot", "roam", "campaign", "friends", "duel", "range", "settings", "exit"], "keyboard menu")
	events.clear()
	sides.edit()
	for key in [KEY_ENTER, KEY_R, KEY_Y, KEY_1, KEY_KP_2, KEY_ESCAPE]:
		_key(sides, key)
	_check(events == [0, 1, 0, 1, "cancel"], "team shortcuts or unintended join")

func _run() -> void:
	var frame := Control.new()
	root.add_child(frame)
	frame.add_child(front)
	frame.add_child(sides)
	front.chosen.connect(func(action): events.append(action))
	sides.team_requested.connect(func(team): events.append(team))
	sides.canceled.connect(func(): events.append("cancel"))
	for size in [Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]:
		frame.size = size
		_check(front.size == size and sides.size == size, "stale viewport")
		for use_touch in [true, false]:
			touch = use_touch
			_pages()
			_teams()
		_keyboard()
	if failures == 0:
		print("PASS front menu: home, modes, teams, keyboard, mouse and touch at four sizes")
	quit(1 if failures else 0)
