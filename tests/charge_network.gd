extends "res://tests/charge_client.gd"
## Six real ENet clients and the Full collision world. Only placement and
## phase deadlines use fixtures. All actions go through the control surface.

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	var room := server.party
	a = _client(true)
	await _wait(5)
	await _enter(a, "Пламя")
	var all: Array[Run] = [a]
	for i in 5:
		var game := _client()
		await _enter(game, "Гость %d" % (i + 1))
		all.append(game)
	b = all[1]
	c = all[2]
	await _card(a, Rules.CHARGE)
	for i in range(1, all.size()):
		await _lobby(all[i], "primary")
	await _lobby(a, "primary")
	await _wait(234)
	var mode = room.variant
	_check(a.online and room.fighters.size() == 6 and a.local_slot == mode.status.carrier and a.callouts.targets.rows.size() == 2, "3v3")
	var carrier = mode.by_slot(a.local_slot)
	var helper = mode.by_slot(c.local_slot)
	var defuser = mode.by_slot(b.local_slot)
	mode.status.until = room.tick + 1
	await _wait(12)
	carrier.body.position = mode.sites[0]
	await _wait(29)
	_check(a.action.title == "Установить на A", "site A")
	_hold(a, true)
	await _wait(62)
	_check(mode.status.stage == 2 and a.action.progress > 0 and b.arena.room_state.objective.stage == 1, "plant A in progress")
	var old := a.arena._peer.get_unique_id()
	var slot := a.local_slot
	a.arena._fail("SERVER TIMED OUT")
	# The phone stays offline through the very first handshake.
	a.arena.leave(false)
	a.recovery.next_try = a.recovery.deadline
	await _wait(8)
	_check(mode.status.stage == 1 and mode.dropped.is_finite() and mode.status.carrier == -1, "link lost, charge dropped")
	_check(c.arena.room_state.objective.marks.size() == 3 and b.arena.room_state.objective.marks.size() == 2, "only attackers see drop")
	helper.body.position = mode.dropped
	await _wait(4)
	a.recovery.next_try = 0
	await _wait(47)
	_check(a.online and a.arena._peer.get_unique_id() != old and a.local_slot == slot and mode.status.carrier == c.local_slot, "ally takes over and owner returns once")
	_check(not a.action.held and not a.action.visible and not mode.dropped.is_finite() and not mode.status.progress, "no stale press or duplicate")
	helper.body.position = mode.sites[1]
	await _wait(28)
	_check(c.action.title == "Установить на B", "plant B")
	_hold(c, true)
	await _wait(224)
	_hold(c, false)
	for game: Run in all:
		_check(game.arena.room_state.objective.stage == 3 and game.arena.room_state.objective.marks[2].is_equal_approx(mode.sites[1]), "agreed site B")
	defuser.body.position = mode.sites[1]
	await _wait(24)
	_hold(b, true)
	await _wait(50)
	_check(mode.status.star == b.local_slot and mode.status.stage == 4, "hold to disarm")
	b.change_mode(Run.Mode.PAUSE)
	await _wait(21)
	_check(not mode.status.progress and not b.action.held and mode.status.stage == 3, "menu cancels hold")
	b.change_mode(Run.Mode.PLAY)
	await _wait(7)
	_hold(b, true)
	await _wait(36)
	# Count remaining server frames, including this last legal tick.
	mode.status.until = room.tick + mode.status.total - mode.status.progress
	await _wait(mode.status.total - mode.status.progress + 22)
	_hold(b, false)
	for game: Run in all:
		_check(game.arena.room_state.yellow == 1 and game.arena.room_state.red == 0 and game.arena.room_state.objective.stage == 5, "defence wins exact tick")
	for game: Run in all:
		game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "clean exit")
	if not failed:
		print("PASS charge_network six clients, A drop, B plant, disconnect, cancel, last tick, touch=", a.mobile)
	quit(int(failed))
