extends SceneTree
## Exercise lobby drafts with real pointer events. No online room or socket.
const Lobby = preload("res://logic/party_lobby.gd")
const Options = preload("res://logic/party_options.gd")
const Rules = preload("res://logic/party_rules.gd")
const Guns = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
var menu := Lobby.new()
var view := Control.new()
var options := menu.options
var touch := false
var events: Array = []
var failures := 0
var checks := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	touch = "--touch" in args
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _capture(label: String) -> void:
	if not photos.is_empty():
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		_check(frame.save_png(photos.path_join(label + ".png")) == OK, "capture " + label)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL room settings: ", why)

func _fixture(count := 4, host := true) -> Dictionary:
	var players: Array[Dictionary] = []
	for i in count:
		players.append({"name": "Игрок %d" % (i + 1), "id": i + 1, "slot": (i % 2) * Wire.TEAM_SIZE + i / 2,
				"ready": i % 2 == 0})
	return {"phase": Rules.LOBBY, "rules": Rules.defaults(), "players": players, "host": 1 if host else 2,
			"you": 1, "can_start": true, "hint": "", "round_id": 1}

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	menu.handle(event)

func _press(at: Vector2, down: bool, canceled := false) -> void:
	var e: InputEvent = InputEventScreenTouch.new() if touch else InputEventMouseButton.new()
	if touch:
		e.index = 3
	else:
		e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.canceled = canceled
	menu.handle(e)

func _tap(key: String, reverse := false) -> void:
	var rect := options.button(key) if options.visible else menu.button(key)
	_check(rect.has_area(), "missing " + key)
	var at := rect.get_center()
	if key in options._fields:
		at.x = rect.end.x - (164 if reverse else 16) * menu._scale
	_press(at, true)
	_press(at, false)

func _boxes() -> void:
	var seen: Array[Rect2] = []
	for key: String in options._boxes:
		var b := options.button(key)
		_check(Rect2(Vector2.ZERO, view.size).encloses(b), "clipped " + key)
		_check(b.size.x >= 28 and b.size.y >= 28, "small " + key)
		for other in seen:
			_check(not other.intersects(b), "overlap " + key)
		seen.append(b)
		var hit := options._target(b.get_center())
		_check((hit >= 0) == (key in options._keys), "target " + key)
		if hit >= 0:
			_check(options._keys[hit % options._keys.size()] == key, "wrong target " + key)

func _geometry() -> void:
	for size: Vector2 in [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270), Vector2(480, 360)]:
		view.size = size
		for host: bool in [true, false]:
			menu.update_state(_fixture(4, host))
			_tap("options")
			for key: String in options._tabs.duplicate():
				_tap(key)
				_check(options._page == key, "tab missed")
				_boxes()
			_tap("back")
			_check(not options.visible, "back")
	_check(events.is_empty(), "navigation emitted server command")

func _access() -> void:
	var state := _fixture()
	menu.update_state(state)
	_key(KEY_O)
	_check(options.visible and options._editing and not menu.button("primary").has_area(), "opening via keyboard")
	_key(KEY_TAB)
	_key(KEY_PAGEDOWN)
	_check(options._page == "bots_page", "keyboard next page")
	_key(KEY_PAGEUP)
	_tap("minutes")
	_check(options._draft.minutes != state.rules.minutes and events.is_empty(), "draft leaked")
	var point := options.button("apply").get_center()
	_press(point, true)
	menu.update_state(_fixture(4, false))
	_press(point, false)
	_check(not options._editing and options._draft == state.rules and events.is_empty(), "host change")
	_tap("minutes")
	_check(options._draft == state.rules and events.is_empty(), "guest changed rules")
	_key(KEY_ESCAPE)
	_check(not options.visible and events.is_empty(), "Escape left lobby")
	for id: int in Rules.presets():
		if id == Rules.CLASSIC:
			continue
		state.rules = Rules.preset(id)
		menu.update_state(state)
		_tap("options")
		_check(not options._editing and not options.button("apply").has_area(), "preset editable")
		_tap("minutes")
		_check(options._draft == state.rules, "preset changed")
		_check(menu.close_overlay(), "system back")
	_check(events.is_empty(), "fixed settings emitted action")

func _settings() -> void:
	var state := _fixture()
	menu.update_state(state)
	_tap("options")
	if "arena" in Rules.OPTIONS:
		_tap("arena")
		if Rules.arena_capacity(Rules.arena(options._draft)) < Rules.capacity(options._draft):
			_check(options.button("full").has_area() and not options._issue().is_empty(), "missing alternative")
			await _capture("capacity")
			_tap("full")
			_check(Rules.arena(options._draft) == 0, "return to full")
		else:
			_tap("arena", true)
	_tap("size", true)
	_check(options._draft.size == 2, "wrong direction")
	menu.update_state(_fixture(5))
	_check(not options._issue().is_empty() and "apply" not in options._keys, "new guest displaces draft seat")
	_tap("apply")
	_check(events.is_empty(), "capacity ignored")
	menu.update_state(state)
	if "arena" in Rules.OPTIONS:
		_tap("arena")
		if options.button("full").has_area():
			_tap("full")
	_tap("bots_page")
	if "skill" in Rules.OPTIONS:
		_tap("skill")
	if "bot_limit" in Rules.OPTIONS:
		_tap("bot_limit")
	await _capture("bots")
	_tap("bots")
	_check(not options._draft.bots and not options._draft.has("skill") and not options._draft.has("bot_limit"),
			"hidden bot options persisted")
	_tap("guns")
	if "single_primary" in Rules.OPTIONS:
		_tap("single_primary")
	if "shields" in Rules.OPTIONS:
		_tap("shields")
	if "arsenal" in Rules.OPTIONS and "kit" in Rules.OPTIONS:
		_tap("arsenal")
		_tap("kit")
		_check(options._draft.kit == 2 and not options.button("cash").has_area(), "fixed loadout")
		if "allowed_mask" in Rules.OPTIONS:
			_tap("arsenal")
			_tap("allowed_mask")
			_tap("Пистолеты")
			_check(options._draft.allowed_mask & (1 << (Guns.PISTOL - 1)), "pistol filter")
			_tap("1")
			_check(bool(options._draft.allowed_mask & 1), "individual gun")
			_boxes()
			await _capture("weapons")
			_key(KEY_ESCAPE)
			_check(options.visible and not options._choosing and not options._draft.has("allowed_mask"), "cancel group")
			_tap("allowed_mask")
			_tap("Пистолеты")
			_tap("done")
			_check(options._draft.has("allowed_mask"), "commit group")
		await _capture("guns")
		for i in 4:
			if not options._draft.has("arsenal"):
				break
			_tap("arsenal")
	if "combat" in options._tabs:
		_tap("combat")
		for key: String in options._fields.duplicate():
			_tap(key)
		await _capture("combat")
	if "series" in Rules.OPTIONS:
		_tap("rounds")
		_tap("series", true)
		_check(options._draft.series == 4 and options._issue().is_empty(), "partner rotation")
		await _capture("series")
	var changed := options._draft.duplicate()
	_check(changed != state.rules and Rules.valid(changed), "invalid draft")
	_check(menu._state.rules == state.rules, "changed before acceptance")
	var point := options.button("apply").get_center()
	_press(point, true)
	_press(point, false, true)
	_check(events.is_empty(), "canceled press")
	_press(point, true)
	state.extra = "heartbeat"
	menu.update_state(state)
	_press(point, false)
	_check(events == [["config", changed]] and not options.visible and menu._state.rules != changed, "apply intent")
	events.clear()
	state.rules = changed
	menu.update_state(state)
	await _capture("host")
	state.host = 2
	menu.update_state(state)
	await _capture("guest")
	_tap("options")
	_check(not options._editing and options._draft == changed, "guest did not see rules")
	_tap("back")

func _run() -> void:
	root.add_child(view)
	view.add_child(menu)
	menu.action.connect(func(what: String, args: Dictionary): events.append([what, args]))
	_geometry()
	view.size = root.get_visible_rect().size
	menu.set_invite("ABC234")
	_access()
	await _settings()
	if failures == 0:
		print("PASS ", checks, " party settings checks, touch=", touch)
	quit(1 if failures else 0)
