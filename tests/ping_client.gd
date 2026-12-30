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
	await _card(a, Rules.PAIRS)
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _lobby(a, "primary")
	await _wait(234)
	_check(a.online and b.online and c.online and a.local_team == c.local_team and b.local_team != c.local_team, "sides")
	var received := [0, 0, 0]
	for client: Run in [a, b, c]:
		var i := [a, b, c].find(client)
		client.arena.mark_received.connect(func(_s, _t, _k, _p): received[i] += 1)
	if a.mobile:
		var home: Vector2 = a.touch.touch_layout.points.ping
		_tap(a, Rect2(home - Vector2.ONE * 3, Vector2.ONE * 6))
	else:
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_Z
		ev.pressed = true
		a._input(ev)
		ev.pressed = false
		a._input(ev)
	await _wait()
	_check(received == [1, 0, 1], "only team receives real tap %s" % str(received))
	if failed:
		return
	_check(b.callouts.messages.rows.is_empty() and c.callouts.messages.rows.front().author == "Пламя", "author and foe")
	for ignored in 5:
		a.arena.mark(4)
	await _wait(12)
	_check(received == [1, 0, 1], "rate limit")
	a.arena.mark(1)
	await _wait(27)
	var site: Vector3 = Run.Layout.objectives(Rules.arena(room.rules)).a
	_check(c.callouts.messages.rows.front().at.is_equal_approx(site), "map-specific A")
	a.arena.mark(3)
	await _wait(28)
	a.arena.mark(3)
	await _wait(24)
	_check(c.callouts.messages.rows.size() == 2 and received == [4, 0, 4], "refresh and cap")
	await _capture("ping")
	await _wait(282)
	_check(a.callouts.messages.rows.is_empty() and c.callouts.messages.rows.is_empty(), "expiry")
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS ping_client, live clients, touch=", a.mobile)
	quit(int(failed))
