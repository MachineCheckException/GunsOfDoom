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
	var d := _client()
	await _enter(b, "Стриж")
	await _enter(c, "Беркут")
	await _enter(d, "Гром")
	await _card(a, Rules.INFECTION)
	for game: Run in [b, c, d]:
		await _lobby(game, "primary")
	await _lobby(a, "primary")
	await _wait(236)
	var party := [a, b, c, d]
	var alpha: Run
	var survivors := []
	for client: Run in party:
		_check(client.online and client.peers.size() == 4 and client.team_mode, "dynamic teams")
		_check(client.team_scores == [3, 1] and not client.shop_enabled(), "side counters")
		if client.local_team == 1:
			alpha = client
			_check(client.runner.weapon == Run.Ballistics.BLADE and client.runner.hp == 200, "alpha kit")
		else:
			survivors.append(client)
		_check(client.avatars.size() == 3, "visible roster")
	_check(alpha != null and survivors.size() == 3, "one hunter")
	if failed:
		return
	await _capture("start")
	# Keep the actual unsigned clock on the wire through the head start.
	await _wait(8 * 70)
	var hunter = room.variant.by_slot(alpha.local_slot)
	var first: Run = survivors.pop_front()
	var foe = room.variant.by_slot(first.local_slot)
	room._apply_hit(foe, hunter, 16, 0, foe.body.eye())
	await _wait(8)
	_check(first.review.dealt == 16 and alpha.review.taken == 16, "role sides override numeric slots")
	room._die(foe, hunter)
	await _wait(155)
	_check(first.online and first.local_team == 1 and first.runner.hp == 125 and first.runner.weapon == Run.Ballistics.BLADE, "conversion in place")
	for client: Run in party:
		_check(client.team_scores == [2, 2], "count after turn")
		if client != first:
			_check(client.avatars[first.local_slot].team == 1, "opponent color updated")
	await _capture("turned")
	for client: Run in survivors:
		room._die(room.variant.by_slot(client.local_slot), hunter)
	await _wait(18)
	for client: Run in party:
		_check(client.party.board.is_visible_in_tree() and client.party.board._title() == "Победили заражённые", "result grouped by current side")
	await _capture("results")
	d.leave_match()
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS infection_client, live clients, touch=", a.mobile)
	quit(int(failed))
