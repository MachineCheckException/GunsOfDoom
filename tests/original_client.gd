extends "res://tests/party_client.gd"
## Switch between authored worlds and the static LAN map without restarting.
func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a, "Шлюз")
	await _enter(b, "Кран")
	var old_env := a.get_world_3d().environment
	for card in [Rules.TERMINAL_BRAWL, Rules.SHIFT, Rules.ROOF_KNIVES, Rules.LONG_DUEL]:
		await _card(a, card)
		await _lobby(b, "primary")
		await _lobby(a, "primary")
		await _wait(225)
		var room := server.party
		var original: bool = card != Rules.LONG_DUEL
		_check(a.online and b.online and room.layout.arena == Rules.arena(Rules.preset(card)), "map handshake")
		_check(not room.layout.overview and room.layout.contains(a.runner.position), "server physics only")
		_check(a.get_node("DustII").visible != original and b.get_node("DustII").visible != original, "world visibility")
		_check(a.runner.collision_mask == Run.Layout.mask(room.layout.arena), "isolated physics")
		if card == Rules.ROOF_KNIVES:
			_check(a.runner.weapon == Run.Ballistics.BLADE and not a.shop_enabled(), "melee kit")
		if original:
			_check(a.layout.overview != null and a.get_world_3d().environment != old_env, "authored lighting")
			_check(a.hud._location(a.runner.position) == a.layout.zone(a.runner.position), "zone")
			_check(Rect2(128, 26, 224, 220).has_point(a.hud._project(a.runner.position)), "projected position")
			await _capture("world%d" % card)
			a.change_mode(Run.Mode.MAP)
			await _wait(3)
			await _capture("overview%d" % card)
			a.change_mode(Run.Mode.PLAY)
		if room.rules.mode == Rules.FFA:
			room.fighters[a.arena._peer.get_unique_id()].kills = room.rules.limit
		else:
			room.scores[0] = room.rules.limit
		await _wait()
		_check(a.party.board.visible and not a.layout.overview and a.get_world_3d().environment == old_env, "unload")
		await _board(a, "lobby")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS: original maps, spawns, map overlay and restoration of Dust II, touch=", a.mobile)
	quit(int(failed))
