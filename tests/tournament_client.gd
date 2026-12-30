extends "res://tests/party_client.gd"
## Three complete LAN clients. Use real UI events and the host's hit handler
## to drive a bye, a semifinal, two final rounds, a rematch and departures.
const Cup = preload("res://logic/tournament_match.gd")
var cup: Cup

func _advance(phase: int) -> void:
	cup.status.until = server.party.tick + 5
	await _wait(18)
	_check(cup.status.stage == phase, "advance to %s" % Cup.Phase.keys()[phase])

func _finish_duel() -> void:
	var first = cup.by_slot(cup.pair[0])
	var second = cup.by_slot(cup.pair[1])
	server.party._apply_hit(first,second,200,0,first.body.eye())
	await _wait(18)

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	c = _client()
	await _wait(5)
	await _enter(a,"Волк")
	await _enter(b,"Беркут")
	await _enter(c,"Стриж")
	await _card(a,Rules.TOURNAMENT)
	await _lobby(b,"primary")
	await _lobby(c,"primary")
	_check(a.arena.room_state.can_start, "ready")
	await _capture("ready")
	var room := server.party
	# Pick a repeatable draw with a first-round bye for the camera.
	var random := RandomNumberGenerator.new()
	var games := Cup.Draw.new()
	for seed_value in 40:
		random.seed = seed_value
		games.draw([0,1,2],random)
		if 0 not in games.active():
			room._rng.seed = seed_value
			break
	await _lobby(a,"primary")
	await _wait(227)
	cup = room.variant
	_check(cup and cup.status.stage == Cup.Phase.READY, "started")
	if failed:
		return
	var observer: Run
	for client: Run in [a,b,c]:
		_check(client.online and client.mode == Run.Mode.PLAY, "live client")
		if client.local_slot not in cup.pair:
			observer = client
			_check(client.spectator.active and client.runner.hp <= 0, "observer")
		else:
			_check(not client.spectator.active and client.runner.hp > 0, "duellist")
	_check(observer != null, "bye")
	if failed:
		return
	await _capture("camera")
	if observer.mobile:
		_tap(observer,observer.spectator.button("board"))
	else:
		_key(observer,KEY_TAB)
	_check(observer.mode == Run.Mode.STANDINGS and observer.party.board.bracket.visible, "spectator table")
	await _capture("draw")
	observer.navigate_back()
	_check(not observer.party.board.bracket.visible and observer.mode == Run.Mode.STANDINGS, "back to standings")
	observer.navigate_back()
	_check(observer.mode == Run.Mode.PLAY, "back to observer")
	_key(a,KEY_T)
	_check(a.mode == Run.Mode.STANDINGS and a.party.board.bracket.visible, "keyboard draw")
	a.navigate_back()
	a.navigate_back()
	await _advance(Cup.Phase.PLAY)
	await _finish_duel()
	_check(cup.status.stage == Cup.Phase.BREAK, "semifinal complete")
	for client: Run in [a,b,c]:
		_check(client.mode == Run.Mode.STANDINGS and client.party.board.bracket.visible, "automatic break")
	await _capture("break")
	await _advance(Cup.Phase.READY)
	_check(observer.mode == Run.Mode.PLAY and not observer.spectator.active and observer.runner.hp > 0, "bye to finalist")
	for game in 2:
		await _advance(Cup.Phase.PLAY)
		await _finish_duel()
		if game == 0:
			_check(cup.status.stage == Cup.Phase.BREAK and a.arena.room_state.bracket.games[-1].left == 1, "one win")
			await _advance(Cup.Phase.READY)
	await _capture("winner")
	for client: Run in [a,b,c]:
		_check(client.arena.room_state.phase == Rules.RESULTS and client.party.board.bracket.is_visible_in_tree(), "trophy")
		_check(client.arena.room_state.bracket.games[-1].left == 2, "shared result")
		_tap(client,client.party.board.bracket.button())
		_check(not client.party.board.bracket.visible, "dismiss")
	await _board(b,"again")
	await _board(c,"again")
	await _board(a,"again")
	await _wait(227)
	_check(a.online and b.online and c.online and a.arena.room_state.bracket.games[-1].left == 0, "clean rematch")
	c.leave_match()
	await _wait()
	b.leave_match()
	await _wait()
	_check(a.party.board.bracket.is_visible_in_tree(), "remaining winner")
	_tap(a,a.party.board.bracket.button())
	await _board(a,"leave")
	_check(a.mode == Run.Mode.TITLE and not a.friends and room.members.is_empty(), "exit")
	if not failed:
		print("PASS: LAN tournament, observer, draw, final, rematch and exit, touch=", a.mobile)
	quit(int(failed))
