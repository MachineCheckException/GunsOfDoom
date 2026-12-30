extends "res://tests/party_client.gd"

func _run() -> void:
	var r := Run.ReturnWindow.new()
	r.start(PackedByteArray([1]), 20)
	_check(r.due(20) and not r.due(90) and r.due(520), "backoff")
	r.start(PackedByteArray(), 11920)
	_check(r.packet == PackedByteArray([1]) and r.remaining(12020) == 8 and r.remaining(20020) == 0, "fixed window")
	_check(not r.due(20020), "never retry expired seat")
	r.clear()
	_check(r.packet.is_empty() and not r.active(), "no stored proof")

	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a, "Север")
	await _enter(b, "Юг")
	var setup := Rules.defaults()
	setup.size = 1
	setup.bots = false
	setup.cash = 400
	a.arena.room_action("config", setup)
	await _wait()
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(225)
	var id := a.arena._member
	var old := a.arena._peer.get_unique_id()
	var body = server.party.fighters[old].body
	body.hp = 63
	body.magazines[4] = 9
	var life := a.life
	a.open_armory()
	a._awaiting_weapon = 6
	a._pending.shoot = true
	a.arena._fail("SERVER TIMED OUT")
	_check(a.mode == Run.Mode.FRIENDS and a.recovery.active() and a.party.gate._waiting and not a.online, "retry panel")
	_check(not a._awaiting_weapon and not a._pending.shoot and a.avatars.is_empty(), "old controls cleared")
	await _capture("recovering")
	await _wait(40)
	_check(a.online and not a.recovery.active() and a.mode == Run.Mode.PLAY, "automatic reconnect")
	_check(a.arena._member == id and a.arena._peer.get_unique_id() != old, "stable membership, new peer")
	_check(a.runner.hp == 63 and a.runner.ammo() == 9 and a.life == life and a.runner.credits == 400, "same equipment")
	_check(server.party.fighters.size() == 2 and a.peers.size() == 2, "no bots or duplicates")
	b.open_settings()
	b.edit_controls()
	b.arena._fail("SERVER DISCONNECTED")
	await _wait(40)
	_check(b.online and not b.editor.visible and b.mode == Run.Mode.PLAY, "layout interruption")
	# Point the retry at an unused loopback port to exercise cancel.
	a.server_port = PORT + 8
	a.arena._fail("SERVER DISCONNECTED")
	a.navigate_back()
	await _wait()
	_check(not a.friends and not a.recovery.active() and a.mode == Run.Mode.TITLE and not a.arena._peer, "cancel prevents late return")
	b.server_port = PORT + 8
	b.arena._fail("SERVER DISCONNECTED")
	b._wait_to_return(b.recovery.deadline)
	await _wait()
	_check(not b.recovery.active() and not b.connecting and "истекло" in b.party.gate._message, "deadline message")
	server.party.expire_reservations(Time.get_ticks_msec() + 25000)
	_check(server.party.members.is_empty(), "reservation cleanup")
	if not failed:
		print("PASS: automatic room return, interrupted HUD edit and purchase, no input replay, cancellation and timeout, touch=", a.mobile)
	quit(int(failed))
