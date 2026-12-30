extends "res://tests/highlights.gd"
const Evening = preload("res://logic/evening.gd")

func _model() -> void:
	var book := Evening.new()
	var state := {"phase": Rules.LIVE, "rules": Rules.defaults(), "round_id": 1, "tick": 100, "start_tick": 100}
	var event := {"tick": 110, "streak": 7, "rapid": 3, "span": 40, "zone": Zones.HEAD,
			"weapon": 1, "killer": {"id": 0, "name": "БОТ"}}
	book.update(state)
	book.record(event)
	_check(book.best.is_empty(), "bots do not receive awards")
	event.killer = {"id": 1, "name": "Свет"}
	book.record(event)
	event.killer.name = "Ветер"
	_check(book.best.streak.name == "Свет" and book.best.opening.tick == 10, "frozen event")
	state.rules.arsenal = 3
	state.round_id += 1
	book.update(state)
	event.streak = 13
	book.record(event)
	_check(book.matches == 1 and book.best.streak.value == 7, "training excluded")
	state.rules.erase("arsenal")
	state.round_id += 1
	state.start_tick = 200
	state.tick = 238
	book.update(state)
	event.tick = 240
	event.span = 0
	book.record(event)
	_check(book.matches == 2 and book.best.streak.value == 13, "later better run")
	_check(book.best.triple.value == 0 and book.score("triple") == "Мгновенно", "instant multi")
	_check(book.best.head.value == 1 and book.best.head.name == "Свет", "per-match headshots")
	book.clear()
	book.update(state)
	book.record(event)
	_check(not book.best.has("opening"), "late client cannot claim the first kill")

func _run() -> void:
	_model()
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a, NICK)
	await _enter(b, NAME)
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(225)
	var room := server.party
	var panel := a.party.board.moments
	var book := panel.evening
	var guest := b.party.board.moments.evening
	var slot := b.local_slot
	var at := room.tick
	_hit(-1 - slot - 1, Zones.HEAD)
	await _wait(25)
	_hit(-1 - slot - 2, Zones.BODY)
	await _wait(35)
	_hit(b.arena._peer.get_unique_id(), Zones.HEAD)
	await _wait(8)
	_check(book.matches == 1 and book.best.size() == 5 and book.best == guest.best, "five public records")
	if failed:
		return
	_check(book.best.opening.tick == at - room.start_tick and book.best.head.value == 2, "server tick and headshots")
	_check(book.best.double.value == 25 and book.best.triple.value == 60, "precise times")
	b.arena._fail("SERVER TIMED OUT")
	await _wait(40)
	_check(b.online and guest.best == book.best and guest.matches == 1, "reconnect keeps the room")
	room.scores[0] = room.rules.limit
	await _wait()
	await _board(a, "moments")
	_tap(a, panel.button("records"))
	_check(panel._records and panel.visible, "records button")
	await _capture("evening")
	_key(a, KEY_R)
	_check(not panel._records and panel.visible, "keyboard switch")
	a.navigate_back()
	await _board(b, "again")
	await _board(a, "again")
	await _wait(227)
	_check(a.online and b.online and book.matches == 2 and guest.matches == 2, "second round")
	_hit(-1 - slot - 1, Zones.LEGS)
	_hit(-1 - slot - 2, Zones.HEAD)
	await _wait()
	_check(book.best.double.match == 2 and book.best.double.value == 0 and book.best.triple.match == 1, "only new records replace old")
	room.scores[0] = room.rules.limit
	await _wait()
	await _board(b, "moments")
	_key(b, KEY_R)
	_check(b.party.board.moments._records and book.best == guest.best, "guest records")
	await _board(a, "moments")
	_key(a, KEY_R)
	await _capture("second")
	a.navigate_back()
	a.leave_match()
	b.leave_match()
	await _wait()
	_check(book.matches == 0 and book.best.is_empty() and guest.best.is_empty(), "leaving clears local record")
	if not failed:
		print("PASS evening records, timing, rematch, reconnect, guest, forget on exit, touch=", a.mobile)
	quit(int(failed))
