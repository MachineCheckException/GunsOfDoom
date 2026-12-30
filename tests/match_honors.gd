extends "res://tests/party_board.gd"
const Honors = preload("res://logic/match_honors.gd")
const Screen = preload("res://logic/party_screen.gd")

func _scores() -> void:
	var state := _round()
	_check(Honors.evaluate(state).is_empty(), "no live award")
	state.phase = Rules.RESULTS
	state.players[4].kills = 97
	state.players[0].left = true
	var result := Honors.evaluate(state)
	_check(result.players.size() == 1 and result.players[0].slot == 0, "human lead even when departed")
	_check(result.bots.size() == 1 and result.bots[0].slot == 4 and result.bots[0].id == 0, "separate bot contribution")
	_check(result.me.id == state.you and result.reason.contains("убийства"), "personal recap")
	state.players[1].kills = state.players[0].kills
	_check(Honors.evaluate(state).players[0].slot == 1, "assist priority")
	state.players[1].assists = state.players[0].assists
	_check(Honors.evaluate(state).players[0].slot == 0, "damage tiebreaker")
	state.players[1].damage = state.players[0].damage
	state.players.reverse()
	_check(Honors.evaluate(state).players.size() == 2, "shared distinction")
	var arena := _round(true, 4)
	arena.phase = Rules.RESULTS
	for row in arena.players:
		for key in Board.STATS:
			row[key] = 0
	_check(Honors.evaluate(arena).players.is_empty(), "skip meaningless award")
	arena.players[0].kills = 38
	arena.players[1].progress = 9
	arena.rules = Rules.preset(Rules.GUN_GAME)
	result = Honors.evaluate(arena)
	_check(result.players[0].slot == 1 and result.reason.contains("гонке"), "actual stage over kill count")
	arena.rules = Rules.preset(Rules.CHAMBER)
	arena.players[0].deaths = 3
	arena.players[1].deaths = 2
	arena.players[2].deaths = 1
	result = Honors.evaluate(arena)
	_check(result.players[0].slot == 3 and result.reason.contains("жизни"), "one bullet remaining lives")
	arena.rules = Rules.defaults()
	arena.players[2].objective = 37
	_check(Honors.evaluate(arena).players[0].slot == 2, "objective before kills")
	arena.players[1].revives = 3
	_check(Honors.evaluate(arena).players[0].slot == 1, "revival before kills")

func _run() -> void:
	_scores()
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(480, 270)
	var view := Control.new()
	root.add_child(view)
	view.add_child(board)
	board.free()
	var screen := Screen.new()
	view.add_child(screen)
	board = screen.board
	var recap := board.moments
	var state := _round()
	state.players[0].name = "ЩЩЩЩЩЩЩЩЩЩЩЩ"
	state.players[0].kills = 1001
	state.players[0].assists = 1234
	state.players[0].damage = 999998
	screen.show_room(state, true)
	_check(not board.button("moments").has_area(), "no button in live standings")
	state.phase = Rules.RESULTS
	state.winner = 0
	state.reason = Rules.LIMIT
	screen.show_room(state, false)
	_layout(view)
	_check(board.available("moments"), "host and guests")
	await _capture("results")
	_tap("moments")
	_check(recap.visible and recap._result.players[0].kills == 1001, "open with touch")
	for bounds: Vector2 in SIZES:
		view.size = bounds
		_check(Rect2(Vector2.ZERO, bounds).encloses(recap.button("back")), "back visible")
	state.players[1].ready = true
	screen.show_room(state, false)
	_check(recap.visible, "ready changes do not close details")
	await _capture("honors")
	screen.back(false)
	_check(not recap.visible and board.visible, "Android back")
	_key(KEY_H)
	_check(recap.visible, "keyboard")
	_key(KEY_ESCAPE)
	_check(not recap.visible, "keyboard back")
	_mouse("moments")
	_check(recap.visible, "mouse")
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = recap.button("back").get_center()
		touch.pressed = down
		screen.handle(touch)
	_check(not recap.visible, "touch back")
	state.host = state.you
	state.series = {"red": 1, "yellow": 1, "wins": {}, "finished": false, "changed": false, "played": 2}
	state.rules.series = 2
	screen.show_room(state, false)
	_layout(view)
	await _capture("series_actions")
	_tap("moments")
	state.poll = {"seconds": 15, "votes": [0, 0, 0], "ballots": {}, "arenas": [1, 2, 3]}
	screen.show_room(state, false)
	_check(not recap.visible and board.series.visible, "poll priority")
	state.erase("poll")
	state.rules.arena = 1
	screen.show_room(state, false)
	_tap("moments")
	_check(recap.visible and recap._title == Rules.arena_title(0), "next map does not relabel result")
	state.phase = Rules.LIVE
	screen.show_room(state, true)
	_check(not recap.visible, "next match drops details")
	if not failures:
		print("PASS match honors, MVP, team and bot separation, vote priority, all inputs")
	quit(int(failures > 0))
