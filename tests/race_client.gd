extends "res://tests/party_client.gd"
## Promotion while a real client is still holding the old gun's trigger.
func _command(held: bool, frames: int) -> void:
	for i in frames:
		var cmd := Run.Command.new()
		cmd.shoot = held
		a.step(cmd, 1.0 / 70.0)
		await physics_frame

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a, "Лютик")
	await _lobby(a, "presets")
	await _lobby(a, "next")
	await _lobby(a, "choice1")
	await _enter(b, "Сокол")
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(230)
	var room := server.party
	_check(a.online and Rules.scenario(room.rules) == Rules.QUICK_RACE, "quick race")
	if failed:
		return
	var f = room.fighters[a.arena._peer.get_unique_id()]
	var g = room.fighters[b.arena._peer.get_unique_id()]
	_check(not a.team_mode and a.layout.arena == Run.Layout.MID and b.layout.arena == Run.Layout.MID, "FFA on Mid")
	a.set_physics_process(false)
	await _command(true, 23)
	_check(f.body.ammo() < 30 and f.body.weapon == 1, "input reaches server")
	room._die(g, f)
	await _command(true, 43)
	_check(f.body.weapon == 3 and a.runner.weapon == 3 and f.body.ammo() == 30 and a.runner.ammo() == 30, "no held shot after promotion")
	_check(a.arena.release_required and room.race.blocked.has(f.slot), "local and remote locks")
	await _command(false, 10)
	_check(not a.arena.release_required and not room.race.blocked.has(f.slot), "release")
	await _command(true, 10)
	_check(a.runner.ammo() < 30 and f.body.ammo() < 30, "fresh press fires")
	a.set_physics_process(true)
	await _wait(12)
	_check(a.race_step == 1 and a.race_points == 1 and b.race_position == 2, "HUD stage and position")
	await _capture("race")
	_score(a)
	await _capture("race_board")
	await _board(a, "close")
	for i in range(2, 7):
		room._spawn(g)
		room._die(g, f)
		await _wait(14)
		if i < 6:
			_check(a.runner.weapon == room.race.weapon(f.slot), "next weapon")
			_check(Rules.by_slot(b.arena.room_state, f.slot).progress == i, "other client sees stage")
	_check(a.party.board.visible and a.arena.room_state.winner == f.slot, "winner reaches board")
	await _capture("race_results")
	await _board(b, "again")
	await _board(a, "again")
	await _wait(225)
	_check(a.online and b.online and a.runner.weapon == 1 and a.kills == 0, "back to PULSE")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS: real race, release guard, six client weapons, guest progress, result, rematch, touch=", a.mobile)
	quit(int(failed))
