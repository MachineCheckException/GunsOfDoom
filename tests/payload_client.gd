extends "res://tests/party_client.gd"


func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	var room := server.party
	a = _client(true)
	await _wait(5)
	await _enter(a, "Пламя")
	b = _client()
	await _enter(b, "Стриж")
	await _card(a, Rules.PAYLOAD)
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(232)
	var mode = room.variant
	_check(a.online and b.online and room.fighters.size() == 6 and not a.shop_enabled(), "escort starts")
	_check(a.arena.room_state.objective.stage == 1 and a.callouts.targets.rows[0].cargo, "cart marker")
	var f = room.fighters[a.arena._peer.get_unique_id()]
	for actor in room.fighters.values():
		actor.body.position = Vector3(0, 60, 0)
		actor.body.velocity = Vector3.ZERO
	f.body.position = mode.cargo
	await _wait(46)
	var state: Dictionary = a.arena.room_state.objective
	_check(state.progress > 0 and state.total > state.progress and b.arena.room_state.objective.progress == state.progress, "both clients see motion")
	a.change_mode(Run.Mode.MAP)
	await _wait(4)
	await _capture("lane")
	a.change_mode(Run.Mode.PLAY)
	mode.status.until = room.tick + 1
	await _wait(18)
	_check(mode.changing and a.arena.room_state.objective.stage == 2 and a.arena.room_state.objective.frozen, "change sides")
	_check(a.runner.hp == 100 and not a.runner.reload_ticks, "fresh life")
	await _capture("swap")
	await _wait(353)
	_check(not mode.changing and not b.arena.room_state.objective.frozen, "second attempt")
	mode.status.until = room.tick + 1
	await _wait(20)
	_check(a.arena.room_state.phase == Rules.RESULTS and b.arena.room_state.phase == Rules.RESULTS and not a.arena.room_state.objective.reason.is_empty(), "standings")
	await _capture("results")
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS payload_client, live clients, touch=", a.mobile)
	quit(int(failed))
