extends SceneTree
## Exercise the same physical pointer paths used by DustRun, without a network.
const Board = preload("res://logic/party_board.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const SIZES := [Vector2(420, 240), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360), Vector2(480, 270)]
const NAMES := ["Лис", "Волчок", "Штурман", "Melody", "Horizon", "Бастион", "Рыжий", "Туман", "Leo", "Ртуть", "Ласточка", "Луна"]
var board := Board.new()
var actions: Array[String] = []
var failures := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL party board ", label)
		failures += 1

func _round(ffa := false, count := 30) -> Dictionary:
	var players: Array[Dictionary] = []
	for n in count * (1 if ffa else 2):
		var place := n % count
		var second := n >= count
		var slot := place + (Wire.TEAM_SIZE if second else 0)
		var bot := place > 3 and not ffa
		var kills := maxi(0, 16 - place * 2 - int(second))
		players.append({"name": "БОТ-%02d" % (slot + 1) if bot else NAMES[n % NAMES.size()],
				"slot": slot, "id": 0 if bot else slot + 1, "ready": place % 2 == 0,
				"kills": kills, "deaths": place + 2, "assists": (place * 3 + 4) % 12,
				"damage": kills * 113 + 72 - place})
	var rules := Rules.defaults()
	rules.merge({"mode": Rules.FFA if ffa else Rules.TEAMS, "size": count, "bots": not ffa, "limit": 100}, true)
	return {"you": 2, "host": 1, "round_id": 1, "tick": 100, "start_tick": 80,
			"phase": Rules.LIVE, "rules": rules, "seconds": 136, "red": 72, "yellow": 64,
			"winner": -1, "reason": Rules.NONE, "players": players, "hint": "", "can_start": false}

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	board.handle(e)

func _press(what: String, down: bool, finger := 0, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.position = board.button(what).get_center()
	e.index = finger
	e.pressed = down
	e.canceled = canceled
	board.handle(e)

func _tap(what: String) -> void:
	_press(what, true)
	_press(what, false)

func _mouse(what: String) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.pressed = down
		e.position = board.button(what).get_center()
		e.button_index = MOUSE_BUTTON_LEFT
		board.handle(e)

func _layout(view: Control) -> void:
	for bounds: Vector2 in SIZES:
		view.size = bounds
		_check(board.size == bounds, "frame resize")
		var frame := Rect2(Vector2.ZERO, bounds)
		_check(frame.encloses(Rect2(board._origin, Vector2(board._width, board._height) * board._scale)), "clipped card")
		var seen: Array[Rect2] = []
		for key in board._items:
			var box := board.button(key)
			_check(frame.encloses(box) and box.size.x >= 32 and box.size.y >= 31.99, "small " + key)
			for other in seen:
				_check(not other.intersects(box), "overlapping buttons")
			seen.append(box)
			for pos: Vector2 in [box.position + Vector2.ONE, box.end - Vector2.ONE]:
				_check(board._target(pos) == (board._items.find(key) if board.available(key) else -1), "target " + key)

func _capture(label: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	# A hidden macOS window does not always receive a display refresh.
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.save_png(photos.path_join(label + ".png")) == OK, "capture")

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(480, 270)
	var view := Control.new()
	root.add_child(view)
	view.add_child(board)
	board.action.connect(func(what: String, args: Dictionary):
		_check(args.is_empty(), "unexpected action args")
		actions.append(what))
	board.update_state({})
	_key(KEY_ESCAPE)
	_check(actions.is_empty(), "empty board")
	var state := _round()
	state.players.reverse()
	board.update_state(state)
	_layout(view)
	_check(board.pages == 5 and board._my_index == 1, "thirty players per side")
	_check(board._groups[0][0].slot == 0 and board._groups[1][0].slot == 30, "side and order")
	_check(board._humans == 8 and board._ready_count == 4, "bots counted")
	await _capture("live")
	for n in 5:
		_tap("next")
		_check(board.page == mini(n + 1, 4), "next")
	_check(not board.available("next") and board._my_index == 1, "last page")
	_key(KEY_PAGEUP)
	_key(KEY_LEFT)
	_check(board.page == 2, "keyboard paging")
	_mouse("prev")
	_check(board.page == 1, "mouse paging")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	board.handle(wheel)
	_check(board.page == 0, "wheel")
	_press("close", true)
	state.tick += 70
	board.update_state(state)
	state.seconds -= 1
	board.update_state(state)
	_press("close", false)
	_key(KEY_ESCAPE)
	_check(actions == ["close", "close"], "heartbeat, timer or escape")
	actions.clear()
	_press("close", true)
	state.phase = Rules.RESULTS
	state.winner = 0
	state.reason = Rules.TIME
	state.host = state.you
	board.update_state(state)
	_press("again", false)
	_layout(view)
	_check(board.page == 0 and board._title() == "Победили красные", "team winner")
	_check(board.available("lobby") and not board.available("again"), "unready players")
	_tap("again")
	_key(KEY_1)
	_key(KEY_ESCAPE)
	_check(actions.is_empty(), "accidental exit or early rematch")
	_tap("next")
	await _capture("host_waiting")
	_press("again", true)
	for player: Dictionary in state.players:
		player.ready = true
	state.can_start = true
	board.update_state(state)
	_press("again", false)
	_check(actions.is_empty(), "disabled press armed after refresh")
	_check(board.page == 1 and board.available("again"), "ready refresh")
	_tap("prev")
	await _capture("results")
	var stress := state.duplicate(true)
	stress.red = 1397
	stress.yellow = 100
	stress.rules.limit = 0
	var top := Rules.player(stress, 1)
	top.name = "ШШШШШШШШШШШШ"
	top.kills = 1219
	top.deaths = 199
	top.assists = 1234
	top.damage = 123456
	stress.hint = "НУЖЕН ИГРОК В КАЖДОЙ КОМАНДЕ"
	stress.can_start = false
	board.update_state(stress)
	await _capture("long")
	board.update_state(state)
	_press("leave", true)
	_press("leave", false, 0, true)
	_press("leave", false)
	_press("leave", true, 1)
	_tap("again")
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = board.button("lobby").get_center()
	board.handle(drag)
	_press("leave", false, 1)
	_check(actions.is_empty(), "canceled press or second touch")
	_tap("lobby")
	_mouse("again")
	_tap("leave")
	_check(actions == ["lobby", "again", "leave"], "host controls")
	actions.clear()
	state = _round(true, 12)
	state.round_id = 2
	state.rules.minutes = 0
	state.you = 11
	board.update_state(state)
	_layout(view)
	_check(board.pages == 2 and board._my_index == 10 and not board.button("again").has_area(), "FFA")
	_check(board._place(board._my_index) == 9, "FFA equal kills")
	await _capture("ffa")
	state.phase = Rules.RESULTS
	state.reason = Rules.LIMIT
	state.winner = 0
	state.players[0].kills = 100
	state.players[0].damage = 13531
	state.players[0].left = true
	state.host = 2
	state.you = 4
	board.update_state(state)
	_layout(view)
	_check(board._title().ends_with(state.players[0].name) and board._humans == 11, "departed winner")
	_check(not board.button("lobby").has_area(), "guest settings")
	await _capture("ffa_results")
	state.players[0].name = "ШШШШШШШШШШШШ"
	board.update_state(state)
	await _capture("long_winner")
	_key(KEY_TAB)
	_check(board._items[board._buttons.focus] == "again", "keyboard focus")
	_key(KEY_ENTER)
	state.players[3].ready = true
	board.update_state(state)
	_tap("again")
	_check(actions == ["again"] and not board.available("again"), "repeat vote")
	actions.clear()
	state.players[3].ready = false
	board.update_state(state)
	_press("again", true)
	state.host = state.you
	state.can_start = true
	board.update_state(state)
	_press("again", false)
	_check(actions.is_empty() and board.available("lobby"), "host migration")
	state.winner = -1
	state.reason = Rules.TIME
	state.players[1].kills = state.players[0].kills
	board.update_state(state)
	_check(board._title() == "Ничья" and board._place(1) == 1, "FFA tied lead")
	state = _round(false, 3)
	state.phase = Rules.RESULTS
	state.winner = -1
	state.reason = Rules.TIME
	state.red = 42
	state.yellow = 42
	state.players[3].kills = 18
	board.update_state(state)
	_check(board.pages == 1 and board._title() == "Ничья" and not board.button("prev").has_area(), "draw")
	await _capture("small")
	state.reason = Rules.LEFT
	board.update_state(state)
	_check(board._reason() == "Соперник вышел", "left reason")
	board.notice("СОСТАВ КОМНАТЫ ИЗМЕНИЛСЯ")
	_check(board._message == "Состав комнаты изменился", "message case")
	board._process(3.1)
	_check(board._message.is_empty() and not board.is_processing(), "message timeout")
	board.notice("Состав комнаты изменился")
	_check(not board._message.is_empty(), "message")
	board.hide()
	_key(KEY_ENTER)
	board.show()
	board.update_state({"phase": Rules.LOBBY})
	_check(actions.is_empty() and board._message == "" and board._items.is_empty(), "reset")
	view.free()
	if failures == 0:
		print("PASS party board 30v30, FFA, results, paging, host migration, touch, mouse, keyboard, 5 layouts")
	quit(0 if failures == 0 else 1)
