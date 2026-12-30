extends "res://tests/party_client.gd"
## Two complete clients and a real ENet authority on loopback. Only round
## completion is accelerated. Discovery, inputs and all 15 s of voting are real.

func _option(key: String, reverse := false) -> void:
	var picker := a.party.lobby.options
	var rect := picker.button(key)
	if key in picker._fields:
		var x := rect.end.x - (164 if reverse else 16) * picker.scale.x
		rect = Rect2(x - 1, rect.get_center().y - 1, 2, 2)
	_tap(a, rect)

func _vote(client: Run, index: int) -> void:
	_tap(client, client.party.board.series.button("vote%d" % index))
	await _wait(12)

func _end_round(side: int) -> void:
	var room := server.party
	room.scores[side] = room.rules.limit
	await _wait()
	for client: Run in [a, b]:
		var state := client.arena.room_state
		_check(not client.online and state.phase == Rules.RESULTS and client.party.board.is_visible_in_tree(), "results")
		_check(state.winner == side and state.red == room.scores[0] and state.yellow == room.scores[1], "round score")
		_check(state.get("series") == room.state().get("series"), "series propagation")

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a, "Пламя")
	await _enter(b, "Стриж")
	await _lobby(a, "options")
	_option("size", true)
	_option("size", true)
	_option("bots_page")
	_option("bots")
	_option("rounds")
	_option("series")
	await _capture("series_setup")
	_option("apply")
	await _wait()
	var room := server.party
	var rules := room.rules
	_check(rules.get("series") == 2 and rules.size == 1 and not rules.bots, "duel rules")
	_check(a.arena.room_state.rules == rules and b.arena.room_state.rules == rules, "different rules")
	await _lobby(b, "options")
	var read_only := b.party.lobby.options
	_tap(b, read_only.button("rounds"))
	_check(not read_only._editing and not read_only.button("apply").has_area() and read_only._draft.series == 2, "guest view")
	_tap(b, read_only.button("back"))
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(228)
	_check(a.online and b.online and room.fighters.size() == 2 and a.team_mode and b.team_mode, "first match")
	var initial := room.round_id
	var life := a.life
	await _end_round(0)
	if failed:
		return
	_check(a.arena.room_state.series.red == 1 and not a.arena.room_state.series.finished, "first win")
	await _capture("first_result")
	await _board(a, "series")
	_check(a.party.board.series.visible, "series totals")
	await _capture("first_series")
	a.navigate_back()
	_check(a.party.board.visible and not a.party.board.series.visible, "back to standings")
	_check(a.party.board.button("poll").has_area() and not b.party.board.button("poll").has_area(), "vote authority")
	await _board(a, "poll")
	var ballot: Dictionary = a.arena.room_state.get("poll", {})
	_check(ballot.get("seconds") == 15 and b.arena.room_state.get("poll") == ballot, "shared clock")
	if failed:
		return
	var choice: int = ballot.arenas[1]
	_check(choice != Rules.arena(rules) and ballot.arenas.size() == 3, "alternatives")
	_check(a.party.board.series.visible and b.party.board.series.visible, "automatic map dialog")
	await _vote(a, 1)
	await _vote(b, 2)
	_check(a.arena.room_state.poll.votes == [0, 1, 1], "opposing votes")
	await _vote(b, 1)
	_check(b.arena.room_state.poll.votes == [0, 2, 0] and a.arena.room_state.poll == b.arena.room_state.poll, "vote replacement")
	var clock: int = a.arena.room_state.poll.seconds
	await _wait(73)
	_check(a.arena.room_state.poll.seconds < clock and not a.party.board.available("again"), "timer and disabled rematch")
	await _capture("ballot")
	for i in 15 * int(Server.Wire.HZ):
		await physics_frame
		if not a.arena.room_state.has("poll") and not b.arena.room_state.has("poll"):
			break
	await _wait()
	for client: Run in [a, b]:
		_check(not client.party.board.series.visible and client.arena.room_state.get("poll", {}).is_empty(), "poll closed")
		_check(Rules.arena(client.arena.room_state.rules) == choice and client.party.board._next_arena == Rules.arena_title(choice),
				"selected map did not reach both clients")
		_check(client.arena.room_state.series.red == 1, "map vote erased result")
	await _capture("next_map")
	await _board(b, "again")
	_check(a.party.board.available("again"), "rematch ready")
	await _board(a, "again")
	await _wait(230)
	_check(a.online and b.online and room.round_id == initial + 1 and a.life > life, "new match and life")
	_check(a.layout.arena == choice and b.layout.arena == choice and room.layout.arena == choice, "wrong map loaded")
	_check(room.scores == [0, 0], "match score carried over")
	await _capture("rematch")
	await _end_round(0)
	if failed:
		return
	_check(a.arena.room_state.series.red == 2 and b.arena.room_state.series.finished, "series winner")
	await _board(a, "series")
	await _capture("winner")
	a.navigate_back()
	await _board(a, "lobby")
	_check(a.party.lobby.is_visible_in_tree() and b.party.lobby.is_visible_in_tree(), "return to lobby")
	await _lobby(a, "series")
	_check(a.party.lobby.series.visible and a.party.lobby.series._series.finished, "lobby series retained")
	await _capture("lobby_series")
	a.navigate_back()
	_check(not a.party.lobby.series.visible and a.friends, "back from series should not leave room")
	a.leave_match()
	b.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS two clients, series, real 15 s ballot, rematch on ", Rules.arena_title(choice), ", touch=", a.mobile)
	quit(int(failed))
