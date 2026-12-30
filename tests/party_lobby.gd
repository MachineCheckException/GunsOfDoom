extends SceneTree
## Exercise lobby input and the real draw list without any network sockets.
const Lobby = preload("res://logic/party_lobby.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const SIZES := [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]
const NAMES := ["Нидарин", "Ворон", "Заря", "Роман", "Лис", "Комета"]
class TestLobby extends Lobby:
	# Keep both headless and GPU runs independent of the user's clipboard.
	var copies: Array[String] = []
	var clipboard_enabled := true
	func _write_clipboard(text: String) -> bool:
		if clipboard_enabled:
			copies.append(text)
		return clipboard_enabled

var panel := TestLobby.new()
var mobile := false
var photos := ""
var events: Array[Dictionary] = []
var failed := false
var checks := 0
var draws := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	mobile = "--touch" in args
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL party lobby: ", message)
		failed = true

func _fixture(count: int, you := 1, solo := false) -> Dictionary:
	var rows: Array[Dictionary] = []
	var rules := Rules.defaults()
	if solo:
		rules.mode = Rules.FFA
		rules.size = 12
		rules.bots = false
	elif count > 6:
		rules.size = 30
	for i in count:
		var name: String = NAMES[i] if i < NAMES.size() else "Игрок %d" % (i + 1)
		var slot := i if solo else (i % 2) * Wire.TEAM_SIZE + i / 2
		rows.append({"id": i + 1, "slot": slot, "name": name, "ready": i % 3 != 1,
			"kills": 0, "deaths": 0, "damage": 0, "assists": 0})
	return {"phase": Rules.LOBBY, "round_id": 1, "tick": 100, "host": 1, "you": you,
			"rules": rules, "seconds": 0, "red": 0, "yellow": 0, "winner": -1, "reason": Rules.NONE,
			"players": rows, "can_start": false, "hint": "Ждём готовности игроков", "start_tick": 0}

func _key(code: Key, echo := false) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	e.echo = echo
	panel.handle(e)

func _press(at: Vector2, down: bool, id := 0, canceled := false) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if mobile else InputEventMouseButton.new()
	if mobile:
		event.index = id
	else:
		event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.pressed = down
	event.canceled = canceled
	panel.handle(event)

func _tap(key: String, reverse := false) -> void:
	var box := panel.button(key)
	_check(box.has_area(), "missing button " + key)
	var point := box.get_center()
	if reverse:
		point.x = box.end.x - 128 * panel._scale
	_press(point, true)
	_press(point, false)

func _expect(what: String, args: Dictionary) -> void:
	_check(events == [{"what": what, "args": args}], "expected %s %s, got %s" % [what, args, events])
	events.clear()

func _layout(view: Control) -> void:
	for size: Vector2 in SIZES:
		view.size = size
		var frame := Rect2(Vector2.ZERO, size)
		for solo in [false, true]:
			panel.update_state(_fixture(12 if solo else 60, 1, solo))
			_check(panel.size == size, "anchor size")
			_check(frame.encloses(Rect2(panel._origin, panel.PANEL * panel._scale)), "clipped background")
			var seen: Array[Rect2] = []
			for key: String in Lobby.KEYS:
				var box := panel.button(key)
				if solo and key in ["red", "yellow", "bots"]:
					_check(not box.has_area(), "teams-only option visible in FFA")
					continue
				_check(frame.encloses(box), "clipped " + key)
				_check(minf(box.size.x, box.size.y) >= 27.99, "small touch zone " + key)
				for old in seen:
					_check(not box.intersects(old), "overlap %s and %s" % [old, box])
				seen.append(box)
				_check(panel._target(box.get_center()) == Lobby.KEYS.find(key), "wrong tap target " + key)
			_tap("next")
			_check(panel._page == 1, "page turn")
			_tap("prev")
			_check(panel._page == 0, "page return")
			_check(events.is_empty(), "paging is local")
			_tap("presets")
			seen.clear()
			for key: String in Lobby.PICKER:
				var box := panel.button(key)
				if not box.has_area():
					continue
				_check(frame.encloses(box), "clipped preset " + key)
				_check(minf(box.size.x, box.size.y) >= 27.99, "small preset " + key)
				_check(panel._target(box.get_center()) == Lobby.PICKER.find(key), "wrong preset target " + key)
				for old in seen:
					_check(not box.intersects(old), "overlapping presets")
				seen.append(box)
			_tap("back")
	view.size = SIZES[1]

func _text() -> void:
	# Check the actual font metrics at the densest settings and roster rows.
	for label: String in Lobby.LABELS.values():
		_check(panel.measure(label, 12) <= 79, "label touches left arrow " + label)
	for value in ["Каждый за себя", "Команды", "30 на 30", "Без лимита", "1000"]:
		_check(panel.measure(value, 12, true) <= 100, "value between arrows " + value)
	for side: String in Lobby.SIDE:
		var width := panel.measure(side, 12, true) + panel.measure("30/30", 10, true)
		_check(width <= 73, "team count touching label " + side)
	for c in ["Ж", "Щ", "W"]:
		_check(panel.measure(c.repeat(Rules.MAX_NAME) + " (вы)", 9, true) <= 132, "name touching status " + c)
	for status in ["Ведущий", "Не готов", "Готов"]:
		_check(panel.measure(status, 11, true) <= 51, "status touching name " + status)
	_check(panel.measure("Снять готовность", 14, true) <= 124, "primary label")
	_check(panel.measure("Нужен игрок в каждой команде", 12) <= 210, "long start hint")
	for id in Rules.presets():
		_check(panel.measure(Rules.title(id), 18, true) < 198, "preset heading overflow")
		_check(panel.measure(Rules.summary(id), 13, true) < 198, "preset summary overflow")
		var line := panel.measure(Rules.summary(id), 12) + panel.measure(panel._details(Rules.preset(id)), 12)
		_check(line <= 386, "equipment overlaps match details " + Rules.title(id))
	_check(panel.measure("Игроков в комнате  60", 12) <= 124, "preset page arrows touch room count")

func _gestures() -> void:
	var state := _fixture(3, 2)
	panel.update_state(state)
	var start := panel.button("primary").get_center()
	_press(start, true)
	if mobile:
		_press(panel.button("leave").get_center(), true, 1)
		_press(panel.button("leave").get_center(), false, 1)
	var drag: InputEvent = InputEventScreenDrag.new() if mobile else InputEventMouseMotion.new()
	drag.position = panel.button("leave").get_center()
	panel.handle(drag)
	drag.position = start
	panel.handle(drag)
	_press(start, false)
	_press(start, true)
	_press(start, false, 0, true)
	_press(start, true)
	_press(panel.button("red").get_center(), false)
	_key(KEY_ENTER, true)
	_check(events.is_empty(), "drag, second finger, cancel or key repeat committed")
	_press(start, true)
	state.tick += 1
	panel.update_state(state)
	_press(start, false)
	_expect("ready", {"ready": true})
	# A host departure between press and release changes the button's
	# meaning. Never start the match using a stale readiness gesture.
	_press(start, true)
	state.players.remove_at(0)
	state.host = 2
	state.can_start = true
	state.hint = ""
	panel.update_state(state)
	_press(start, false)
	_check(events.is_empty(), "migration changed readiness into start")
	_tap("primary")
	_expect("start", {})
	_key(KEY_ESCAPE)
	_expect("leave", {})
	panel.hide()
	_key(KEY_ENTER)
	_tap("primary")
	_check(events.is_empty(), "hidden input leak")
	panel.show()

func _members() -> void:
	var state := _fixture(3, 2)
	panel.update_state(state)
	for field: String in Lobby.FIELDS:
		_tap(field)
	_check(events.is_empty(), "guest changed rules")
	_tap("primary")
	_expect("ready", {"ready": true})
	_check(not state.players[1].ready and not panel._me.ready, "optimistic guest change")
	state.players[1].ready = true
	panel.update_state(state)
	_tap("primary")
	_expect("ready", {"ready": false})
	_tap("red")
	_expect("team", {"team": 0})
	_key(KEY_R)
	_expect("team", {"team": 0})
	_tap("yellow")
	_check(events.is_empty(), "requested current side")
	_tap("leave")
	_expect("leave", {})
	panel.update_state(_fixture(60, 60))
	_tap("red")
	_check(events.is_empty() and not panel._notice.is_empty(), "full side accepted")
	_check(panel._me.id == 60 and panel._pages() > 1, "pinned self or pages")
	var players := {60: true}
	for page in panel._pages():
		_check(panel._page == page, "wrong roster page")
		var first := page * panel._per_page()
		for i in range(first, mini(first + panel._per_page(), panel._others.size())):
			var id: int = panel._others[i].id
			_check(not players.has(id), "duplicate member")
			players[id] = true
		_key(KEY_PAGEDOWN)
	_check(players.size() == 60 and panel._page == 0, "incomplete roster")
	_key(KEY_PAGEUP)
	if not mobile:
		var wheel := InputEventMouseButton.new()
		wheel.pressed = true
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		panel.handle(wheel)
		_check(panel._page == 0, "scroll down")
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		panel.handle(wheel)
		_check(panel._page == panel._pages() - 1, "scroll up")
	panel.update_state(_fixture(4, 2))
	_check(panel._page == 0 and not panel.button("next").has_area(), "did not shrink roster")
	var solo := _fixture(12, 4, true)
	panel.update_state(solo)
	_key(KEY_R)
	_key(KEY_Y)
	_check(events.is_empty(), "FFA side change")

func _config() -> void:
	var state := _fixture(2)
	panel.update_state(state)
	_tap("primary")
	_check(events.is_empty(), "start while locked")
	_tap("yellow")
	_expect("team", {"team": 1})
	var box := panel.button("size")
	var left := Vector2(box.end.x - 128 * panel._scale, box.get_center().y)
	_press(left, true)
	_press(box.get_center(), false)
	_check(events.is_empty(), "press left and release right committed")
	for field: String in Lobby.FIELDS:
		for reverse in [false, true]:
			var original: Dictionary = state.rules.duplicate()
			_tap(field, reverse)
			_check(events.size() == 1 and events[0].what == "config", "config action " + field)
			if events.is_empty():
				continue
			var proposed: Dictionary = events.pop_front().args
			_check(Rules.valid(proposed) and proposed[field] != original[field], "valid " + field)
			_check(state.rules == original and panel._state.rules == original, "mutated server rules")
			if field == "mode":
				_check(proposed.mode == Rules.FFA and not proposed.bots and proposed.size == 6, "preserve total seats")
			elif field != "bots":
				var options: Array = {"size": Rules.TEAM_SIZES, "cash": Rules.CASH,
					"minutes": Rules.MINUTES, "limit": Rules.LIMITS}[field]
				var next := posmod(options.find(original[field]) + (-1 if reverse else 1), options.size())
				_check(proposed[field] == options[next], "arrow direction " + field)
	state.rules.limit = 0
	state.rules.minutes = 15
	panel.update_state(state)
	_tap("minutes")
	_check(events.size() == 1 and events[0].args.minutes == 3, "invalid unlimited match")
	events.clear()
	state = _fixture(60)
	panel.update_state(state)
	_tap("size")
	_tap("mode")
	_check(events.is_empty(), "rules would evict players")
	state = _fixture(12, 1, true)
	panel.update_state(state)
	_tap("mode")
	_check(events.size() == 1 and events[0].args.mode == Rules.TEAMS and events[0].args.size == 6,
			"FFA to teams")
	events.clear()
	state = _fixture(2)
	state.players[1].ready = true
	state.can_start = true
	state.hint = ""
	# Reopening the lobby should clear the last mouse selection.
	panel.hide()
	panel.update_state(state)
	panel.show()
	_key(KEY_ENTER)
	_expect("start", {})
	_key(KEY_TAB)
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_RIGHT)
	_check(events.size() == 1 and events[0].args.mode == Rules.FFA, "keyboard settings")
	events.clear()

func _presets() -> void:
	var duel := Rules.preset(Rules.LONG_DUEL)
	var state := _fixture(2)
	panel.update_state(state)
	_tap("presets")
	_check(panel._choosing and not panel.button("primary").has_area(), "picker shares start button")
	_tap("choice0")
	_check(not panel._choosing and events.is_empty(), "selecting current rules reset readiness")
	_key(KEY_P)
	_key(KEY_ESCAPE)
	_check(not panel._choosing and events.is_empty(), "Escape left the room")
	_key(KEY_P)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_expect("config", duel)
	_check(not panel._choosing and panel._state.rules == Rules.defaults(), "optimistic scenario change")
	_tap("presets")
	var point := panel.button("choice1").get_center()
	_press(point, true)
	state.tick += 1
	panel.update_state(state)
	_press(point, false)
	_expect("config", duel)
	state.rules = duel
	panel.update_state(state)
	for field: String in Lobby.FIELDS:
		_check(not panel.button(field).has_area(), "manual control on a fixed preset " + field)
		panel._activate(field)
	_check(events.is_empty(), "fixed settings accepted a change")
	_tap("presets")
	_check(panel._focused("choice1"), "selected preset focus")
	_key(KEY_1)
	_expect("config", Rules.defaults())
	state.you = 2
	panel.update_state(state)
	_key(KEY_P)
	_check(not panel.button("presets").has_area() and not panel._choosing, "guest opened picker")
	_tap("primary")
	_expect("ready", {"ready": true})
	state = _fixture(2)
	panel.update_state(state)
	_tap("presets")
	_press(point, true)
	panel.update_state(_fixture(3))
	_press(point, false)
	_check(panel._choosing and events.is_empty(), "late arrival committed a stale choice")
	_tap("choice1")
	_check(panel._choosing and events.is_empty() and "3" in panel._notice and "2" in panel._notice,
			"undersized room should explain both counts and reject the change")
	_check(panel.close_presets() and not panel.close_presets(), "Android back did not close once")
	_tap("presets")
	_press(point, true)
	state.host = 2
	panel.update_state(state)
	_press(point, false)
	_check(not panel._choosing and events.is_empty(), "former host sent a stale change")
	state = _fixture(2)
	panel.update_state(state)
	_key(KEY_P)
	panel.hide()
	panel.show()
	_check(not panel._choosing, "picker persisted into another room")

func _preset_paging() -> void:
	# Force a partial last page even when only two scenarios are published.
	var saved := panel._catalog
	panel._catalog = [0, 1, 0, 1, 0, 1, 1]
	panel.update_state(_fixture(2))
	_tap("presets")
	_check(panel._preset_pages() == 3, "missing card pages")
	_tap("next")
	_check(panel._preset_page == 1 and panel._choice(0) == 1, "wrong middle card")
	_key(KEY_RIGHT)
	_check(panel._preset_page == 2 and not panel.button("choice1").has_area(), "phantom card")
	_key(KEY_2)
	_check(panel._choosing and events.is_empty(), "hidden card activated")
	_key(KEY_PAGEDOWN)
	_check(panel._preset_page == 0 and panel._page == 0, "card pagination affected roster")
	_tap("prev")
	_tap("choice0")
	_expect("config", Rules.preset(Rules.LONG_DUEL))
	panel._catalog = saved
	# All published cards must be reachable, including solo games on later pages.
	for i in saved.size():
		panel.update_state(_fixture(2))
		_tap("presets")
		for p in i / Lobby.CHOICES.size():
			_tap("next")
		var key: String = Lobby.CHOICES[i % Lobby.CHOICES.size()]
		_tap(key)
		if saved[i] == Rules.CLASSIC:
			_check(events.is_empty(), "reapplying Full sent a change")
			continue
		var rules := Rules.preset(saved[i])
		_expect("config", rules)
		var state := _fixture(2, 1, rules.mode == Rules.FFA)
		state.rules = rules
		panel.update_state(state)
		_check(panel.button("red").has_area() == (rules.mode == Rules.TEAMS and not Rules.co_op(rules)), "side choice must match the team rules")
		_tap("presets")
		_check(panel._focused(key) and panel._preset_page == i / Lobby.CHOICES.size(), "published preset focus")
		_tap("back")

func _invite(view: Control) -> void:
	panel.update_state(_fixture(2))
	for invalid: String in ["", "BADC0D", "invalid", "123", "ЯЯЯЯЯЯ"]:
		panel.set_invite(invalid)
		_key(KEY_C)
		_check(not panel.button("copy").has_area() and panel.copies.is_empty(), "unexpected invite in LAN")
	for size: Vector2 in SIZES:
		view.size = size
		for state: Dictionary in [_fixture(2), _fixture(60), _fixture(6, 2, true), _fixture(12, 12, true)]:
			panel.update_state(state)
			panel.set_invite("WWW-WWW")
			var box := panel.button("copy")
			_check(Rect2(Vector2.ZERO, size).encloses(box) and box.size.y >= 27.99, "small copy target")
			for key: String in Lobby.KEYS:
				_check(not box.intersects(panel.button(key)), "copy overlaps " + key)
			_tap("copy")
			_check(panel.copies.pop_back() == "WWWWWW" and panel._positive, "copy failed")
	view.size = SIZES[1]
	panel.update_state(_fixture(2))
	panel.set_invite("abc-234")
	var at := panel.button("copy").get_center()
	_press(at, true)
	panel.set_invite("ABC234")
	_press(at, false)
	_check(panel.copies == ["ABC234"], "repeat code interrupted held tap")
	panel.copies.clear()
	_press(at, true)
	panel.set_invite("DEF567")
	_press(at, false)
	_press(at, true)
	_press(at, false, 0, true)
	_tap("presets")
	_key(KEY_C)
	_check(not panel.button("copy").has_area() and panel.copies.is_empty(), "stale or hidden copy")
	_tap("back")
	_key(KEY_C)
	_check(panel.copies.pop_back() == "DEF567", "keyboard copy")
	panel.clipboard_enabled = false
	_tap("copy")
	_check(not panel._positive and not panel._notice.is_empty(), "unsupported clipboard reported success")
	panel.clipboard_enabled = true
	panel.set_invite("")
	_key(KEY_C)
	_check(panel.copies.is_empty() and not panel.button("copy").has_area() and events.is_empty(), "invite leak")

func _queue() -> Array:
	return [{"id": 65535, "name": "WWWWWWWWWWWW"}, {"id": 1, "name": "Заря"},
			{"id": 4, "name": "Туча"}, {"id": 9, "name": "Ворон"}, {"id": 17, "name": "Дождь"}]

func _requests(view: Control) -> void:
	var state := _fixture(2)
	var rows := _queue()
	panel.update_state(state)
	panel.set_requests(rows)
	_key(KEY_G)
	_check(panel._requests.is_empty() and not panel.button("requests").has_area(), "LAN showed guest requests")
	panel.set_invite("ABC234")
	_tap("requests")
	_check(not panel.button("allow0").has_area() and not panel.button("copy").has_area(), "requests before approval")
	_tap("approval")
	_expect("approval", {"enabled": true})
	_check(not panel._state.approval, "approval changed without a snapshot")
	state.approval = true
	panel.update_state(state)
	panel.set_requests(rows + [null, {}, {"id": 1, "name": "Дубликат"}, {"id": -1, "name": "Ошибка"},
			{"id": 65536, "name": "Мимо"}, {"id": 0, "name": "Ноль"}, {"id": 6, "name": "!!!"},
			{"id": "8", "name": "Строка"}, {"id": 8, "name": 9}])
	_check(panel._requests == rows, "invalid or duplicate private request survived")
	for size: Vector2 in SIZES:
		view.size = size
		var seen: Array[Rect2] = []
		for key: String in Lobby.REVIEW_KEYS:
			var box := panel.button(key)
			_check(Rect2(Vector2.ZERO, size).encloses(box) and box.size.y >= 27.99, "small review control " + key)
			for old in seen:
				_check(not box.intersects(old), "overlapping review controls")
			seen.append(box)
	view.size = SIZES[1]
	var point := panel.button("allow0").get_center()
	_press(point, true)
	panel.set_requests(rows)
	_press(point, false)
	_expect("answer", {"id": 65535, "allow": true})
	_tap("deny1")
	_expect("answer", {"id": 1, "allow": false})
	_check(panel._requests == rows, "client optimistically removed request")
	_tap("next")
	_check(panel._request_page == 1 and not panel.button("allow2").has_area(), "unexpected last request page")
	_tap("allow0")
	_expect("answer", {"id": 9, "allow": true})
	_key(KEY_PAGEUP)
	_press(point, true)
	rows.pop_front()
	panel.set_requests(rows)
	_press(point, false)
	_check(events.is_empty(), "different guest accepted after reorder")
	_tap("next")
	panel.set_requests(rows.slice(0, 1))
	_check(panel._request_page == 0 and not panel.button("next").has_area(), "queue didn't shrink")
	state.rules = Rules.preset(Rules.LONG_DUEL)
	panel.update_state(state)
	_tap("allow0")
	_check(events.is_empty() and not panel._notice.is_empty(), "approval would overfill room")
	_tap("deny0")
	_expect("answer", {"id": 1, "allow": false})
	_tap("approval")
	_expect("approval", {"enabled": false})
	state.approval = false
	panel.update_state(state)
	_check(panel._requests.is_empty() and not panel.button("allow0").has_area(), "approval off kept applicants")
	_check(panel.close_overlay() and not panel.close_overlay(), "Back should only close requests once")
	_key(KEY_G)
	_key(KEY_ENTER)
	_expect("approval", {"enabled": true})
	state.approval = true
	panel.update_state(state)
	panel.set_requests(rows)
	_key(KEY_ESCAPE)
	_check(not panel._reviewing and events.is_empty(), "Escape left lobby from requests")
	_tap("requests")
	_press(panel.button("deny0").get_center(), true)
	state.host = 2
	panel.update_state(state)
	_press(panel.button("primary").get_center(), false)
	panel.set_requests(rows)
	_key(KEY_G)
	_check(events.is_empty() and panel._requests.is_empty() and not panel._reviewing, "host migration leaked applicants")
	_check(not panel.button("requests").has_area(), "guest can inspect requests")
	state.host = 1
	panel.update_state(state)
	panel.set_requests(rows)
	_tap("requests")
	panel.set_invite("ABC567")
	_check(not panel._reviewing and panel._requests.is_empty(), "applicants leaked across rooms")
	panel.set_invite("")

func _idle() -> void:
	var state := _fixture(60, 15)
	draws = 0
	panel.update_state(state)
	await process_frame
	await process_frame
	_check(draws > 0, "roster change never drawn")
	draws = 0
	for tick in 8:
		state.tick += 70
		panel.update_state(state)
		await process_frame
	_check(draws == 0, "heartbeat rebuilt unchanged lobby")
	panel.notice("Комната заполнена")
	_check(not panel._notice.is_empty(), "notice lost")
	panel._process(3.1)
	_check(panel._notice.is_empty() and not panel.is_processing(), "notice never retired")
	state.phase = Rules.COUNTDOWN
	panel.update_state(state)
	_key(KEY_ENTER)
	_check(events.is_empty(), "countdown accepted input")

func _capture(label: String, state: Dictionary, note := "") -> void:
	panel.update_state(state)
	if not note.is_empty():
		panel.notice(note)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("lobby_" + label + ".png")) == OK, "screenshot")

func _pictures(view: Control) -> void:
	var game = load("res://scenes/dust_run.tscn").instantiate()
	game.automated = true
	root.add_child(game)
	game.front.hide()
	panel.reparent(game.get_node("Interface"), false)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.free()
	var state := _fixture(4)
	await _capture("host", state)
	panel.set_invite("ABC234")
	await _capture("invite", state)
	_tap("copy")
	await _capture("copied", state)
	_tap("requests")
	await _capture("requests-off", state)
	state.approval = true
	panel.update_state(state)
	panel.set_requests(_queue())
	await _capture("requests", state)
	_tap("back")
	await _capture("pending", state)
	panel.set_invite("WWWWWW")
	await _capture("invite-full", _fixture(60, 2))
	panel.set_invite("")
	panel.update_state(state)
	_tap("presets")
	_tap("choice1")
	await _capture("capacity", state)
	_tap("back")
	state = _fixture(2)
	panel.update_state(state)
	_tap("presets")
	await _capture("presets", state)
	if panel._preset_pages() > 1:
		_tap("next")
		await _capture("presets-more", state)
		_tap("prev")
	_tap("choice1")
	_expect("config", Rules.preset(Rules.LONG_DUEL))
	state.rules = Rules.preset(Rules.LONG_DUEL)
	await _capture("long-host", state)
	state.you = 2
	await _capture("long-guest", state)
	await _capture("dense", _fixture(6))
	state = _fixture(4)
	state.you = 2
	await _capture("guest", state)
	state.players[1].ready = true
	state.can_start = true
	state.hint = ""
	await _capture("ready", state)
	state.you = 1
	await _capture("start", state)
	state = _fixture(5, 1, true)
	state.rules.cash = 1000
	state.rules.limit = 0
	await _capture("ffa", state)
	state = _fixture(60, 60)
	state.players[59].name = "ЖЖЖЖЖЖЖЖЖЖЖЖ"
	state.players[0].name = "WWWWWWWWWWWW"
	await _capture("full", state)
	_key(KEY_PAGEUP)
	await _capture("last", state, "В этой команде нет мест")
	await _capture("notice", state, "Нет свободных мест. Дождитесь, пока ведущий изменит размер команд.")
	state = _fixture(1)
	state.can_start = true
	state.hint = ""
	await _capture("alone", state)

func _run() -> void:
	var view := Control.new()
	root.add_child(view)
	view.add_child(panel)
	panel.action.connect(func(what, args): events.append({"what": what, "args": args}))
	panel.draw.connect(func(): draws += 1)
	_layout(view)
	_text()
	_gestures()
	_members()
	_config()
	_presets()
	_preset_paging()
	_invite(view)
	_requests(view)
	await _idle()
	if not photos.is_empty():
		await _pictures(view)
	if not failed:
		print("PASS: ", checks, " lobby input, authority, settings, presets, invites, requests, geometry and cache checks, touch=", mobile)
	quit(1 if failed else 0)
