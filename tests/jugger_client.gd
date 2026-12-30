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
	await _card(a, Rules.JUGGER)
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _lobby(a, "primary")
	await _wait(235)
	var owner: Run
	var others := []
	for client: Run in [a, b, c]:
		_check(client.online and client.team_mode and not client.shop_enabled(), "started")
		if client.local_team == 1:
			owner = client
		else:
			others.append(client)
	_check(owner != null and others.size() == 2, "one active heavy")
	if failed:
		return
	_check(owner.runner.hp == 300 and owner.runner.weapon == Run.Ballistics.RIVET and owner.runner.steps.heavy, "kit")
	for client: Run in others:
		var actor = client.avatars[owner.local_slot]
		_check(actor.heavy and actor.plates.visible and client._steps[owner.local_slot].heavy, "shoulders and footsteps")
	await _capture("owner")
	var next: Run = others[0]
	var candidate = room.variant.by_slot(next.local_slot)
	var heavy = room.variant.by_slot(owner.local_slot)
	room._apply_hit(candidate, heavy, 18, 0, candidate.body.eye())
	await _wait(8)
	_check(next.review.dealt == 18 and owner.review.taken == 18, "damage against a dynamic enemy")
	room._die(heavy, candidate)
	await _wait(116)
	_check(next.local_team == 1 and next.runner.hp == 300 and next.runner.steps.heavy, "new owner")
	_check(owner.local_team == 0 and not owner.runner.steps.heavy, "hunter restored")
	await _wait(265)
	_check(owner.runner.hp == 100 and not owner.runner.has_weapon(Run.Ballistics.RIVET), "normal respawn")
	_check(not next.avatars[owner.local_slot].heavy and owner.avatars[next.local_slot].plates.visible, "transferred silhouette")
	await _capture("changed")
	var champion := next.local_slot
	room.variant.status.points[champion] = 11
	room.variant.progress = 349
	await _wait()
	_check(a.party.board.is_visible_in_tree() and not a.party.board._teams, "individual standings")
	_check(a.arena.room_state.winner == champion, "announced owner")
	await _capture("winner")
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS jugger_client, live clients, touch=", a.mobile)
	quit(int(failed))
