extends SceneTree
## Host move by touch, keyboard and drag. The actual team changes only on ACK.
const Lobby = preload("res://logic/party_lobby.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
var menu := Lobby.new()
var events: Array = []
var failed := false
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL move: ", why)

func _capture(label: String) -> void:
	if not photos.is_empty():
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		_check(frame.save_png(photos.path_join(label + ".png")) == OK, "capture " + label)

func _fixture(count: int) -> Dictionary:
	var players: Array[Dictionary] = []
	for i in count:
		var id := 65535 - i
		var name := "ШШШШШШШШШШШШ" if i == 2 else "Игрок %d" % (i + 1)
		players.append({"name": name, "id": id, "slot": (i % 2) * Wire.TEAM_SIZE + i / 2, "ready": i < 3})
	var rules := Rules.defaults()
	if count > 6:
		rules.size = Wire.TEAM_SIZE
	return {"phase": Rules.LOBBY, "rules": rules, "players": players, "host": 65535, "you": 65535,
			"can_start": true, "hint": "", "round_id": 1}

func _press(key: String, down: bool, mouse := false, canceled := false) -> void:
	var e: InputEvent = InputEventMouseButton.new() if mouse else InputEventScreenTouch.new()
	if mouse:
		e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = menu.button(key).get_center()
	e.canceled = canceled
	menu.handle(e)

func _click(key: String) -> void:
	_press(key, true)
	_press(key, false)

func _drag(key: String) -> void:
	var e := InputEventMouseMotion.new()
	e.position = menu.button(key).get_center()
	menu.handle(e)

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	menu.handle(e)

func _expect(id: int, side: int) -> void:
	_check(events == [["move", {"id": id, "team": side}]], str(events))
	events.clear()

func _run() -> void:
	root.add_child(menu)
	menu.action.connect(func(what: String, args: Dictionary): events.append([what, args]))
	var state := _fixture(4)
	menu.update_state(state)
	var ours := 65533
	var theirs := 65534
	_click("guest0")
	_expect(ours, 1)
	_check(menu._others[0].slot == 1 and menu._others[0].ready, "optimistic side or readiness")
	_press("guest1", true, true)
	_drag("red")
	await _capture("drag")
	_press("red", false, true)
	_expect(theirs, 0)
	_press("guest1", true, true)
	_drag("yellow")
	_press("yellow", false, true)
	_press("guest0", true, true)
	_drag("yellow")
	_press("yellow", false, true, true)
	_press("guest0", true, true)
	_drag("yellow")
	_drag("guest0")
	_press("guest0", false, true)
	_press("guest0", true)
	_press("guest1", false)
	_check(events.is_empty(), "same team or canceled gesture")
	_press("guest0", true)
	state.tick = 123
	menu.update_state(state)
	_press("guest0", false)
	_expect(ours, 1)
	_press("guest0", true, true)
	_drag("yellow")
	state.players[2].id = 41
	menu.update_state(state)
	_press("yellow", false, true)
	_check(events.is_empty(), "stale player")
	_key(KEY_TAB)
	for i in menu._keys().size():
		if menu._focused("guest0"):
			break
		_key(KEY_TAB)
	_key(KEY_RIGHT)
	_expect(41, 1)
	_press("guest0", true)
	state.host = 41
	menu.update_state(state)
	_press("guest0", false)
	_check(events.is_empty() and not menu.button("guest0").has_area(), "host migration")
	state = _fixture(6)
	menu.update_state(state)
	_click("guest0")
	_check(events.is_empty() and not menu._notice.is_empty(), "full side")
	state = _fixture(4)
	state.players[2].away = true
	menu.update_state(state)
	_click("guest0")
	_check(events.is_empty(), "moving away player")
	state.rules = {"mode": Rules.FFA, "size": 6, "cash": 0, "minutes": 5, "limit": 25, "bots": false}
	menu.update_state(state)
	_check(not menu.button("guest0").has_area(), "move in FFA")
	state = _fixture(60)
	menu.update_state(state)
	var seen := {}
	for p in menu._pages():
		for key: String in Lobby.GUESTS:
			var r := menu.button(key)
			if not r.has_area():
				continue
			_check(not r.intersects(menu.button("presets")) and not r.intersects(menu.button("red")), "overlap")
			_check(r.size.y >= 24 and menu._target(r.get_center()) == menu._keys().find(key), "hitbox")
			var item := menu._guest(key)
			_check(not seen.has(item.id), "repeated player")
			seen[item.id] = true
		_key(KEY_PAGEDOWN)
	_check(seen.size() == 59 and events.is_empty(), "unreachable roster")
	if not failed:
		print("PASS host team move, keyboard, touch, drag, permissions, roster changes and 60 seats")
	quit(1 if failed else 0)
