extends "res://tests/arsenal_client.gd"
## Deliver three melee commands through ENet while the observer runs a
## separate interpolated origin and the attacker draws predicted hands.

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	await _wait(5)
	await _enter(a, "Пламя")
	b = _client()
	await _enter(b, "Стриж")
	await _card(a, Rules.PAIRS)
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(230)
	b.arena.volley.connect(func(slot: int, _at: Vector3, _ends: PackedVector3Array, weapon: int, _side: int):
		if slot == a.local_slot:
			heard.append(weapon))
	a.select_weapon(Guns.BLADE)
	await _wait(22)
	_check(a.runner.weapon == Guns.BLADE and a.hands._shown == Guns.BLADE, "selected knife")
	var fighter := server.party.fighters[a.arena._peer.get_unique_id()]
	var rival: Run.Operator = b.avatars[fighter.slot]
	_check(rival and rival.weapon == Guns.BLADE, "remote blade selected")
	await _capture("ready")
	for number in 3:
		_firing(true)
		await _wait(2)
		_firing(false)
		await _wait(7 + number * 2)
		await _capture("cut%d" % number)
		_check(a.hands._cut.style == number and a.hands._cut.counter == number + 1, "predicted knife style")
		await _wait(35 - number * 2)
		_check(rival._cut.style == number and rival._cut.counter == number + 1, "remote knife style")
		_check(heard.size() == number + 1 and heard[-1] == Guns.BLADE, "one server event per attack")
	await _wait(44)
	_firing(true)
	await _wait(2)
	_firing(false)
	await _wait(16)
	_check(rival._cut.style == 0 and a.hands._cut.style == 0 and heard.size() == 4, "both clients restart")
	a.select_weapon(Guns.PISTOL)
	await _wait(27)
	_check(rival.weapon == Guns.PISTOL and not a.hands._sleeve.visible, "restored sidearm")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS knife gestures predicted and replicated, one volley per cut, touch=", a.mobile)
	quit(int(failed))
