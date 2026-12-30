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
	await _card(a, Rules.MOVING)
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(230)
	var mode = room.variant
	_check(a.online and b.online and room.fighters.size() == 6 and a.control_ring.visible and b.control_ring.visible, "point on both screens")
	_check(a.control_ring.mesh.get_surface_count() == 1 and a.callouts.targets.rows.size() == 1, "server site and client ring")
	# Let the server move the deadline closer without skipping client ticks.
	mode.rotate_at = room.tick + 357
	await _wait(17)
	_check(a.callouts.targets.rows.size() == 2 and b.callouts.targets.rows.size() == 2, "both clients see next")
	await _capture("preview")
	a.change_mode(Run.Mode.MAP)
	await _wait(8)
	await _capture("route")
	a.change_mode(Run.Mode.PLAY)
	await _wait(351)
	_check(a.control_ring.position.is_equal_approx(mode.sites[1]) and b.control_ring.position.is_equal_approx(mode.sites[1]) and a.callouts.targets.rows.size() == 1, "switch")
	mode.stop_at = room.tick + 2
	for f in room.fighters.values():
		f.body.position = Vector3(0, 60, 0)
	await _wait(16)
	_check(not a.control_ring.visible and a.arena.room_state.phase == Rules.RESULTS and a.arena.room_state.players[0].has("objective"), "scores and teardown")
	await _capture("results")
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS point_client, live clients, touch=", a.mobile)
	quit(int(failed))
