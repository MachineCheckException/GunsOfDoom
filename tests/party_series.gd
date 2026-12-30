extends SceneTree
## Complete screen transitions with snapshots, no sockets or real clocks.
const Screen = preload("res://logic/party_screen.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
var screen := Screen.new()
var board := screen.board
var lobby := screen.lobby
var view := Control.new()
var events: Array = []
var failures := 0
var checks := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _capture(label: String) -> void:
	if not photos.is_empty():
		await process_frame
		RenderingServer.force_draw(false)
		var frame := root.get_texture().get_image()
		_check(frame.save_png(photos.path_join(label + ".png")) == OK, "capture " + label)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL series UI: ", why)

func _fixture(count := 4, solo := false) -> Dictionary:
	var players: Array[Dictionary] = []
	var wins := {}
	for i in count:
		var name: String = ["Гром", "Полночь", "Дрон", "Ворон"][i] if i < 4 else "Игрок %d" % (i + 1)
		var slot := i if solo else (i % 2) * Wire.TEAM_SIZE + i / 2
		players.append({"name": name, "id": i + 1, "slot": slot, "ready": true,
				"kills": 10 - (i % 10), "deaths": i, "assists": i * 2, "damage": (i + 1) * 84})
		wins[i + 1] = 2 if i < 2 else 1
	var rules := Rules.defaults()
	rules.size = count if solo else count / 2
	rules.mode = Rules.FFA if solo else Rules.TEAMS
	rules.bots = false
	rules.series = 2
	return {"phase": Rules.RESULTS, "rules": rules, "players": players, "host": 1, "you": 1,
			"can_start": true, "hint": "", "round_id": 1, "seconds": 0, "red": 25, "yellow": 14,
			"winner": 0, "reason": Rules.LIMIT, "series": {"played": 1, "red": 1, "yellow": 0,
			"changed": false, "finished": false, "wins": wins}}

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	screen.handle(e)

func _press(at: Vector2, down: bool, mouse := false, canceled := false) -> void:
	var e: InputEvent = InputEventMouseButton.new() if mouse else InputEventScreenTouch.new()
	if mouse:
		e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.canceled = canceled
	screen.handle(e)

func _tap(control: Control, name: String, mouse := false) -> void:
	var r: Rect2 = control.button(name)
	_check(r.has_area(), "missing " + name)
	_press(r.get_center(), true, mouse)
	_press(r.get_center(), false, mouse)

func _expect(what: String, args: Dictionary) -> void:
	_check(events == [[what, args]], "expected %s %s, got %s" % [what, args, events])
	events.clear()

func _boxes(control: Control, keys: Array) -> void:
	var seen: Array[Rect2] = []
	for key: String in keys:
		var r: Rect2 = control.button(key)
		_check(Rect2(Vector2.ZERO, view.size).encloses(r), "clipped " + key)
		_check(r.size.x >= 28 and r.size.y >= 28, "small " + key)
		for other in seen:
			_check(not other.intersects(r), "overlap " + key)
		seen.append(r)

func _standings() -> void:
	var state := _fixture()
	screen.show_room(state, false)
	_check(board._title() == "Победили красные" and board.series.title().contains("1  :  0"), "score separation")
	await _capture("results")
	_tap(board, "series")
	_check(board.series.visible and not board.series._personal, "team summary")
	await _capture("teams")
	screen.back(false)
	_check(not board.series.visible and events.is_empty(), "back from results overlay")
	state.rules.series = 4
	state.series.played = 3
	state.series.finished = true
	screen.show_room(state, false)
	_key(KEY_V)
	_check(board.series._personal and board.series._tally.size() == 4, "pair rotation totals")
	_check(board.series._tally[0].score == board.series._tally[1].score, "joint winners")
	await _capture("rotation")
	_key(KEY_ESCAPE)
	state = _fixture(12, true)
	screen.show_room(state, false)
	_tap(board, "series", true)
	_check(board.series._tally.size() == 12, "FFA standings")
	await _capture("ffa")
	_tap(board.series, "back")
	state = _fixture(60)
	screen.show_room(state, false)
	_check(not board.button("poll").has_area() and board.pages == 5, "no map fits")
	for extent: Vector2 in [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270)]:
		view.size = extent
		_boxes(board, board._items)
	view.size = root.get_visible_rect().size
	_tap(board, "again")
	_expect("again", {})
	_tap(board, "lobby")
	_expect("lobby", {})
	_tap(board, "leave")
	_expect("leave", {})

func _decision() -> void:
	var state := _fixture()
	state.series.changed = true
	screen.show_room(state, false)
	_check(board.series.visible and not board.available("again"), "changed roster must resolve")
	await _capture("changed")
	_tap(board.series, "keep")
	_expect("series", {"keep": true})
	_tap(board.series, "reset", true)
	_expect("series", {"keep": false})
	var at := board.series.button("keep").get_center()
	_press(at, true)
	state.host = 2
	screen.show_room(state, false)
	_press(at, false)
	_check(events.is_empty() and not board.series.visible, "lost host ownership")
	_tap(board, "series")
	_check(not board.series.button("keep").has_area() and not board.button("poll").has_area(), "guest controls")
	state.phase = Rules.LOBBY
	state.host = 1
	screen.show_room(state, false)
	_check(lobby.series.visible and not lobby._enabled("primary"), "lobby ignores roster change")
	_tap(lobby.series, "keep")
	_expect("series", {"keep": true})
	state.series.changed = false
	screen.show_room(state, false)
	_check(not lobby.series.visible and lobby._enabled("primary"), "roster change never resolved")
	await _capture("lobby")
	_tap(lobby, "series")
	screen.back(false)
	_check(not lobby.series.visible and events.is_empty(), "lobby system back")

func _poll() -> void:
	var state := _fixture()
	screen.show_room(state, false)
	_tap(board, "poll")
	_expect("poll", {})
	_check(not board.series.visible, "optimistic poll")
	state.poll = {"seconds": 15, "arenas": [0, 1, 2], "votes": [0, 1, 1], "ballots": {2: 1, 3: 2}}
	screen.show_room(state, false)
	_check(board.series.visible and not board.available("again"), "poll open")
	for extent: Vector2 in [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270)]:
		view.size = extent
		_boxes(board.series, board.series._keys)
	view.size = root.get_visible_rect().size
	var target := board.series.button("vote1").get_center()
	_press(target, true)
	state.poll.seconds -= 1
	state.poll.votes = [1, 1, 1]
	screen.show_room(state, false)
	_press(target, false)
	_expect("vote", {"arena": 1})
	_check(not board.series._poll.ballots.has(1), "optimistic vote")
	state.poll.ballots[1] = 1
	state.poll.votes = [1, 2, 1]
	screen.show_room(state, false)
	await _capture("vote")
	_tap(board.series, "vote1")
	_check(events.is_empty(), "duplicate vote")
	_key(KEY_1)
	_expect("vote", {"arena": 0})
	_key(KEY_ESCAPE)
	_check(not board.available("again") and not board.available("poll"), "poll can be restarted")
	_tap(board, "series")
	state.poll.seconds = 0
	screen.show_room(state, false)
	_tap(board.series, "vote2")
	_check(events.is_empty(), "expired poll")
	state.poll.seconds = 12
	screen.show_room(state, false)
	_press(target, true)
	state.poll.arenas = [0, 2, 1]
	screen.show_room(state, false)
	_press(target, false)
	_check(events.is_empty(), "stale map release")
	_press(target, true)
	state.erase("poll")
	state.rules.arena = 2
	screen.show_room(state, false)
	_press(target, false)
	_check(events.is_empty() and not board.series.visible and board.available("again"), "closed poll")
	_check(board._next_arena == Rules.arena_title(2), "map outcome")
	state.rules = Rules.preset(Rules.LONG_DUEL)
	state.erase("series")
	screen.show_room(state, false)
	_check(not board.button("poll").has_area() and not board.button("series").has_area(), "fixed map changed")
	board.update_state({})

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(480, 270)
	root.add_child(view)
	view.size = root.get_visible_rect().size
	view.add_child(screen)
	screen.action.connect(func(what: String, args: Dictionary): events.append([what, args]))
	await _standings()
	await _decision()
	if "poll" in Rules.OPTIONS:
		await _poll()
	if failures == 0:
		print("PASS ", checks, " party standings, rotation, roster, voting and map choice checks")
	quit(1 if failures else 0)
