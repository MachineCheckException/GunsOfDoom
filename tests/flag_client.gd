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
	c = _client()
	await _enter(b, "Стриж")
	await _enter(c, "Беркут")
	await _card(a, Rules.FLAGS)
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _lobby(a, "primary")
	await _wait(234)
	var mode = room.variant
	_check(a.online and b.online and c.online and a.local_team == 0 and b.local_team == 1 and c.local_team == 0, "red red yellow")
	var f = room.fighters[a.arena._peer.get_unique_id()]
	# Move the carrier and keep the lane clear for this deterministic fixture.
	for actor in room.fighters.values():
		if actor != f:
			actor.body.position = Vector3(0, 60, 0)
			actor.body.velocity = Vector3.ZERO
	f.body.position = mode.home[1]
	f.body.velocity = Vector3.ZERO
	await _wait(10)
	_check(a.arena.room_state.objective.carrier == a.local_slot and c.arena.room_state.objective.carrier == a.local_slot, "team sees our carrier")
	_check(b.arena.room_state.objective.carrier == -1 and b.arena.room_state.objective.stage == 2, "other team sees only event")
	var point: Vector3 = Run.Layout.objectives(room.layout.arena).center
	f.body.position = point
	await _wait(23)
	_check(a.callouts.targets.rows[0].name == "Домой" and c.callouts.targets.rows[0].name == "Прикрыть", "role specific")
	_check(b.arena.room_state.objective.marks[1].distance_to(mode.home[1]) < 0.02 and c.arena.room_state.objective.marks[1].distance_to(point) < 0.25, "per-team packet locations")
	await _capture("return")
	f.body.position = mode.home[0]
	await _wait(14)
	_check(room.scores[0] == 1 and a.arena.room_state.red == 1 and b.arena.room_state.red == 1 and c.arena.room_state.red == 1, "shared score")
	_check(a.arena.room_state.objective.carrier == -1 and c.arena.room_state.objective.stage == 0, "flags reset")
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS flag_client, live clients, touch=", a.mobile)
	quit(int(failed))
