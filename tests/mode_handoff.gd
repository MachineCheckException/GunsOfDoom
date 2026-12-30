extends "res://tests/round_replay.gd"
## Keep the same four connections through a team round, elimination FFA,
## a complete tournament, and a return to a tactical room.
const Cup = preload("res://logic/tournament_match.gd")
var d: Run

func _start_round(kind: int) -> void:
	await _card(a, kind)
	for participant in clients:
		await _lobby(participant, "primary")
	await _wait(233)
	for participant in clients:
		_check(participant.online and participant.mode == Run.Mode.PLAY, "live handoff")
		_check(Rules.scenario(participant.arena.room_state.rules) == kind, "same card")
		_check(not participant.party.board.bracket.visible and not participant.last_duel.active, "closed overlays")
		_check(not participant.last_duel.camera.current and participant.last_duel._pending.is_empty(), "no previous view")
		_check(participant.spectator.camera.current if participant.spectator.active else participant.runner.camera.current, "correct eyes")

func _lobby_again(cup := false) -> void:
	for participant in clients:
		var view := participant.last_duel
		_check(participant.arena.room_state.phase == Rules.RESULTS and participant._title_camera.current, "scoreboard")
		_check(not participant.spectator.active and not view.active and view._pending.is_empty() and view._clip.is_empty(), "discarded clips")
		_check(participant.party.board.bracket.is_visible_in_tree() == cup, "draw ownership")
	if cup:
		_tap(a, a.party.board.bracket.button())
	await _board(a, "lobby")
	for participant in clients:
		_check(participant.party.lobby.is_visible_in_tree() and participant.friends and not participant.online, "back to room")

func _tournament() -> void:
	var room := server.party
	var tournament: Cup = room.variant
	for i in 4:
		if i:
			tournament.status.until = room.tick + 3
			await _wait(14)
		_check(tournament.status.stage == Cup.Phase.READY, "fixture ready")
		for participant in clients:
			_check(participant.mode == Run.Mode.PLAY and not participant.party.board.bracket.visible, "next fixture")
			_check(participant.spectator.active == (participant.local_slot not in tournament.pair), "only pair on field")
		tournament.status.until = room.tick + 3
		await _wait(14)
		var left = tournament.by_slot(tournament.pair[0])
		var right = tournament.by_slot(tournament.pair[1])
		room._apply_hit(left, right, 200, 0, left.body.eye())
		await _wait(14)
		if i < 3:
			for participant in clients:
				_check(participant.party.board.bracket.is_visible_in_tree(), "shared bracket")
	await _lobby_again(true)

func _chamber() -> void:
	var room := server.party
	var winner := room.fighters[b.arena._peer.get_unique_id()]
	for participant: Run in [a,c,d]:
		var f := room.fighters[participant.arena._peer.get_unique_id()]
		for i in Rules.LIVES:
			room._die(f, winner)
			if i + 1 < Rules.LIVES:
				f.respawn = 0.02
			await _wait(12)
		if participant != d:
			_check(participant.spectator.active and participant.spectator.target != -1, "elimination")
			_check(not participant.last_duel.active, "no chamber camera replacement")
	await _lobby_again()

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	c = _client()
	d = _client()
	clients = [b, c, d, a]
	await _wait(5)
	for i in clients.size():
		await _enter(a if not i else clients[i-1], "Пилот %d" % i)
	await _start_round(Rules.CHARGE_ONE)
	mode = server.party.variant
	origin = Vector3(0, 0.005, 10.35)
	# Let a real shot open a pending replay during the point that wins the match.
	server.party.scores[1] = 3
	await _fight()
	await _advance(Charge.Phase.RESULT)
	_check(a.last_duel.active, "recording in deciding round")
	mode.status.until = server.party.tick + 2
	await _wait(20)
	await _lobby_again()
	await _start_round(Rules.CHAMBER)
	await _chamber()
	await _start_round(Rules.TOURNAMENT)
	await _tournament()
	await _start_round(Rules.CHARGE_ONE)
	mode = server.party.variant
	await _fight()
	var before := a.arena._peer.get_unique_id()
	a.arena._fail("SERVER TIMED OUT")
	a.arena.leave(false)
	a.recovery.next_try = a.recovery.deadline
	await _wait(10)
	_check(not a.last_duel.active and a.last_duel._pending.is_empty(), "discard on disconnect")
	a.recovery.next_try = 0
	await _wait(57)
	_check(a.online and a.arena._peer.get_unique_id() != before and a.spectator.active, "resume observation")
	await _advance(Charge.Phase.RESULT)
	_check(not a.last_duel.active and a.last_duel._pending.is_empty(), "old replay never returns")
	for participant in clients:
		participant.leave_match()
	await _wait()
	_check(server.party.members.is_empty(), "room empty")
	if not failed:
		print("PASS charge to chamber to tournament to charge, four clients, disconnect, resume and exit, touch=", a.mobile)
	quit(int(failed))
