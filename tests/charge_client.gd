extends "res://tests/party_client.gd"


func _hold(client: Run, pressed: bool) -> void:
	var event: InputEvent
	if client.mobile:
		event = InputEventScreenTouch.new()
		event.index = 4
		event.position = client.action.button.get_center()
	else:
		event = InputEventKey.new()
		event.physical_keycode = KEY_E
	event.pressed = pressed
	client._input(event)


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
	await _enter(d, "Грач")
	await _card(a, Rules.CHARGE_ONE)
	for game: Run in [b, c, d, a]:
		await _lobby(game, "primary")
	await _wait(234)
	var mode = room.variant
	var carrier = room.fighters[a.arena._peer.get_unique_id()]
	var guard = room.fighters[b.arena._peer.get_unique_id()]
	_check(a.online and d.online and a.shop_enabled() and a.runner.credits == 250 and a.local_slot == mode.status.carrier, "buy, credits and carrier")
	_check(c.arena.room_state.objective.carrier == a.local_slot and b.arena.room_state.objective.carrier == -1, "hidden from defenders")
	_check(a.callouts.targets.rows.size() == 1 and a.callouts.targets.rows.front().badge == "A", "A only")
	a.open_armory()
	var box := a.armory.weapon_button(1)
	box.position += (a.armory.size / 2.0).round()
	_tap(a, box)
	await _wait(25)
	_check(a.runner.has_weapon(1) and a.runner.credits == 100, "weapon in buy time")
	a.open_armory()
	_key(a, KEY_TAB)
	_key(a, KEY_1)
	await _wait(18)
	_check(a.equipment.kind == 17 and a.runner.credits == 50, "equipment during buy")
	mode.status.until = room.tick + 1
	await _wait(23)
	_check(not a.shop_enabled() and a.equipment.slot.usable, "shop closes at fight")
	carrier.body.position = mode.sites[0]
	await _wait(34)
	_check(a.action.kind == &"objective" and a.action.title == "Установить на A", "plant prompt")
	_hold(a, true)
	await _wait(77)
	_check(a.action.progress > 0.1 and b.arena.room_state.objective.stage == 1 and not b.arena.room_state.objective.progress, "partial plant hidden")
	await _capture("plant")
	_hold(a, false)
	await _wait(24)
	_check(mode.status.stage == 1 and not a.action.progress, "cancel")
	_hold(a, true)
	await _wait(227)
	_hold(a, false)
	_check(mode.status.stage == 3 and b.arena.room_state.objective.marks.size() == 3 and not a.action.visible, "armed for both")
	guard.body.position = mode.sites[0] + Vector3.RIGHT * .45
	room._die(carrier, guard)
	await _wait(35)
	_check(a._eliminated() and a.spectator.active and a.spectator.target == c.local_slot, "spectate only teammate")
	_check(b.action.kind == &"objective" and b.action.title == "Обезвредить", "defuse prompt")
	_hold(b, true)
	await _wait(91)
	_check(b.action.progress > 0 and not d.action.held and b.arena.room_state.objective.star == b.local_slot, "single defuser")
	await _capture("spectate")
	_hold(b, false)
	await _wait(27)
	_check(not b.action.progress and mode.status.stage == 3, "defuse interruption")
	_hold(b, true)
	await _wait(368)
	_hold(b, false)
	_check(room.scores[1] == 1 and mode.status.stage == 5, "defence takes round")
	await _wait(359)
	_check(a.shop_enabled() and not a.spectator.active and not a.runner.has_weapon(1) and not a.equipment.kind and a.runner.credits >= 175, "new round after death")
	_check(a.runner.hp == 100 and room.scores[1] == 1 and mode.status.carrier == c.local_slot, "new carrier")
	await _capture("buy")
	d.leave_match()
	await _wait()
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS charge_client, live clients, touch=", a.mobile)
	quit(int(failed))
