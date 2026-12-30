extends "res://tests/party_board.gd"
## Brackets on all supported board sizes, from the room and from results.
const Screen = preload("res://logic/party_screen.gd")
const Match = preload("res://logic/tournament_match.gd")
const View = preload("res://logic/tournament_view.gd")
const LEVELS := [2,3,5,8]
var view := Control.new()
var screen := Screen.new()
var checks := 0

func _check(ok: bool, label: String) -> void:
	checks += 1
	super._check(ok,label)

func _fixture(count: int) -> Dictionary:
	var state := _round(true,count)
	state.round_id = count
	state.seconds = 30
	state.rules = Rules.preset(Rules.TOURNAMENT)
	state.objective = {"stage":Match.Phase.PLAY, "title":"Финал  1 : 0" if count == 2 else "Дуэль",
			"detail":"По времени  ·  у кого больше здоровья","out":0, "points": {}}
	for i in count:
		state.players[i].name = "ЩЩЩЩЩЩЩЩЩЩЩЩ" if i == 1 else NAMES[i]
		state.players[i].objective = 0
		state.objective.points[i] = 0
	return state

func _back(canceled := false) -> void:
	for down in [true,false]:
		var ev := InputEventScreenTouch.new()
		ev.pressed = down
		ev.canceled = not down and canceled
		ev.position = board.bracket.button().get_center()
		screen.handle(ev)

func _bounds(count: int) -> void:
	var seen: Array[Rect2] = []
	for i in count:
		var area := View.card(count,i)
		_check(Rect2(Vector2.ZERO,View.PANEL).encloses(area), "card inside panel")
		_check(not area.intersects(View.BACK), "button overlap")
		for prior in seen:
			_check(not area.intersects(prior), "card overlap")
		seen.append(area)
	for bounds: Vector2 in SIZES:
		view.size = bounds
		var frame := Rect2(Vector2.ZERO,bounds)
		var back := board.bracket.button()
		_check(frame.encloses(back) and back.size.y >= 31.99, "small close")
		_check(board.bracket._hit(back.get_center()) == 0, "resized target")
		_check(frame.encloses(board.bracket.get_global_transform() * Rect2(Vector2.ZERO,View.PANEL)), "tree clipped")

func _display(count: int) -> void:
	var state := _fixture(count)
	var tree := Match.Draw.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	tree.draw(range(count),rng)
	if count == 2:
		tree.score(0)
	state.bracket = tree.snapshot()
	if count == 8:
		state.phase = Rules.LOBBY
		screen.show_room(state,false)
		await _capture("cup_lobby")
		state.phase = Rules.LIVE
	screen.show_room(state,true)
	_layout(view)
	_check(not board.bracket.visible and board.available("bracket"),"open only on request")
	_tap("bracket")
	_check(board.bracket.visible, "tap")
	_bounds(tree.games.size())
	await _capture("live_%d" % count)
	_back(true)
	_check(board.bracket.visible,"canceled")
	_back()
	_check(not board.bracket.visible and board.visible, "touch back")
	_key(KEY_T)
	_check(board.bracket.visible, "T")
	screen.back(true)
	_check(not board.bracket.visible and board.visible, "system back")
	_mouse("bracket")
	_check(board.bracket.visible, "mouse")
	if count == 8:
		var quit_slot := tree.active()[0]
		tree.depart(quit_slot, state.players[quit_slot].name)
		state.players.remove_at(quit_slot)
		state.bracket = tree.snapshot()
		screen.show_room(state,true)
		_check(board.bracket.visible and board.bracket._slot_name(quit_slot) == tree.labels[quit_slot], "departed name")
		await _capture("forfeit")
	_key(KEY_ESCAPE)
	_check(not board.bracket.visible, "keyboard back")
	while not tree.finished():
		tree.score(tree.active()[0])
	state.bracket = tree.snapshot()
	state.phase = Rules.RESULTS
	state.winner = tree.winner()
	state.reason = Rules.LIMIT
	state.objective.stage = Match.Phase.END
	state.objective.reason = "Чемпион  ·  " + Rules.by_slot(state,state.winner).name
	Rules.by_slot(state,state.winner).objective = 4
	screen.show_room(state,false)
	_check(board.bracket.visible and board.bracket._state.winner == state.winner, "champion shown first")
	_layout(view)
	await _capture("result_%d" % count)
	_key(KEY_ENTER)
	_check(not board.bracket.visible, "table after results")
	if count == 8:
		await _capture("standings")
	_check(board.button("moments").has_area() and board.available("bracket"), "review and bracket")
	_tap("moments")
	_check(board.moments.visible and not board.bracket.visible, "moments not covered")
	screen.back(false)
	_tap("bracket")
	_check(board.bracket.visible, "reread")
	screen.show_room(_round(),true)
	_check(not board.bracket.visible and not board.button("bracket").has_area(), "classic again")

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(480, 270)
	root.add_child(view)
	view.add_child(board)
	board.free()
	view.add_child(screen)
	board = screen.board
	for count in LEVELS:
		await _display(count)
	if not failures:
		print("PASS tournament UI ",checks," checks, touch, mouse, keyboard, 5 layouts")
	quit(1 if failures else 0)
