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
	await _enter(b, "Стриж")
	await _card(a, Rules.SURVIVAL)
	_check(room.rules.size == 5 and not a.party.lobby.button("yellow").has_area(), "one squad")
	var b_id: int = b.arena._peer.get_unique_id()
	_check(not room.act(b_id, "team", {"team": 1}).is_empty(), "cannot join wave")
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(234)
	if not a.online or not b.online:
		_check(false, "co-op launch")
		return
	_check(a.local_team == 0 and b.local_team == 0 and a.shop_enabled() and a.runner.credits == 150, "budget and allies")
	await _capture("ready")
	a.open_armory()
	_check(a.mode == Run.Mode.ARMORY, "buy window")
	room.set_smoke_test(func(_p, _q): return true)
	var v = room.variant
	v._until = room.tick + 2
	await _wait(25)
	_check(not a.shop_enabled() and a.mode == Run.Mode.PLAY and v.sent > 0 and a.peers.size() > 2, "wave locks shop")
	var helper = room.fighters[a.arena._peer.get_unique_id()]
	var downed = room.fighters[b_id]
	downed.body.position = helper.body.position + Vector3.RIGHT
	downed.body.magazines[Run.Ballistics.PISTOL - 1] = 4
	room._die(downed, null)
	await _wait(20)
	_check(b.runner.hp == 1 and a.action.visible and a.action.item == b.local_slot, "aid prompt")
	_check(not b.hands.visible and a.avatars[b.local_slot].wounded and downed.body.crouched, "downed pose hands=%s remote=%s low=%s" % [b.hands.visible, a.avatars[b.local_slot].wounded, downed.body.crouched])
	if failed:
		return
	_hold(a, true)
	await _wait(75)
	_check(v.interacting(helper) and a.action.progress > 0.1 and b.runner.hp == 1, "partial aid")
	await _capture("help")
	_hold(a, false)
	await _wait(12)
	_check(not v.interacting(helper) and not a.action.progress, "released")
	_hold(a, true)
	await _wait(187)
	_hold(a, false)
	_check(b.runner.hp == 40 and b.runner.ammo() == 4 and not a.action.visible, "return with magazine")
	_check(b.hands.visible and not a.avatars[b.local_slot].wounded, "standing after rescue")
	_check(a.arena.room_state.objective.revives.get(a.local_slot) == 1, "revive stats")
	room._die(downed, null)
	await _wait(16)
	_check(b.runner.hp == 0 and b._eliminated() and not a.action.visible, "second wound lethal")
	room._die(helper, null)
	await _wait(18)
	_check(a.party.board.is_visible_in_tree() and a.party.board._title().contains("Отряд пал"), "wipe")
	await _capture("results")
	b.leave_match()
	await _wait(26)
	await _board(a, "again")
	await _wait(236)
	v = room.variant
	v._until = room.tick + 1
	await _wait(8)
	helper = room.fighters[a.arena._peer.get_unique_id()]
	room._die(helper, null)
	await _wait(20)
	_check(a.action.visible and a.action.title == "Подняться", "solo help")
	_hold(a, true)
	await _wait(188)
	_hold(a, false)
	_check(a.runner.hp == 40 and not v._solo, "single solo save")
	a.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS survival_client, live clients, touch=", a.mobile)
	quit(int(failed))
