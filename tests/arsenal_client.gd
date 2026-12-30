extends "res://tests/party_client.gd"

const Guns = Run.Ballistics
const Shop = preload("res://logic/armory_panel.gd")
var heard: Array[int] = []
var parity: Array[int] = []

func _tap_shop(box: Rect2) -> void:
	box.position += (a.armory.size / 2.0).round()
	_tap(a, box)

func _firing(held: bool) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if a.mobile else InputEventMouseButton.new()
	if a.mobile:
		event.position = a.touch.fire
	else:
		event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = held
	a._input(event)

func _exercise(gun: int) -> void:
	var room := server.party
	var f := room.fighters[a.arena._peer.get_unique_id()]
	var label := Guns.weapon_name(gun)
	var magazine := Guns.capacity(gun)
	f.body.credits = 450
	await _wait()
	a.open_armory()
	for page in a.armory.pages():
		if a.armory.weapon_button(gun).has_area():
			break
		_tap_shop(a.armory.control(Shop.NEXT))
	_tap_shop(a.armory.weapon_button(gun))
	if a.armory._pending == gun:
		_tap_shop(a.armory.control(Shop.CONFIRM))
	await _wait(32)
	_check(a.runner.weapon == gun and f.body.weapon == gun and f.body.credits == 450 - Guns.price(gun), label + " receipt")
	_check(a.runner.ammo() == magazine and b.avatars.has(f.slot) and b.avatars[f.slot].weapon == gun, label + " remote rig")
	a.select_weapon(Guns.BLADE)
	await _wait(20)
	a.select_weapon(gun)
	await _wait(24)
	_check(a.runner.weapon == gun and a.hands._shown == gun, label + " returned to equipped")
	await _capture(label)
	heard.clear()
	parity.clear()
	var shots := mini(3, magazine)
	for i in shots:
		_firing(true)
		if a.mobile:
			var drag := InputEventScreenDrag.new()
			drag.position = a.touch.fire + Vector2(-4, 2)
			a._input(drag)
		await _wait(2)
		_firing(false)
		await _wait(16)
	_check(f.body.ammo() == magazine - shots and a.runner.ammo() == magazine - shots and heard == [gun, gun, gun].slice(0, shots), label + " server and remote shot timing")
	_check(parity == ([0, 1, 0] if gun == Guns.TWIN else [-1, -1, -1].slice(0, shots)), label + " aligned remote volley")
	var life := f.life
	a.arena._fail("SERVER TIMED OUT")
	await _wait(45)
	_check(a.online and a.life == life and a.runner.weapon == gun and a.runner.ammo() == magazine - shots, label + " reconnect")
	if shots == magazine:
		_check(f.body.reload_ticks > 0 and a.runner.reload_ticks > 0, label + " empty weapon keeps reloading on reconnect")
	elif a.mobile:
		_tap(a, Rect2(a.touch.reload_button - Vector2.ONE, Vector2(2, 2)))
	else:
		_key(a, KEY_R)
	await _wait(16)
	_check(f.body.reload_ticks > 0 and a.runner.reload_ticks > 0, label + " reload timer")
	await _wait(Guns.reload_duration(gun))
	_check(a.runner.ammo() == magazine and f.body.ammo() == magazine, label + " refill")
	room._die(f, null)
	await _wait(186)
	_check(a.runner.weapon == Guns.PISTOL and not a.runner.has_weapon(gun), label + " lost on death")
	# Previous trials may have left another gun at this base.
	room.ground.clear()
	room.ground.enabled = true
	var rounds := maxi(1, magazine - shots)
	var serial := room.ground.place(gun, rounds, f.body.position + Vector3.UP * 0.13, room.tick)
	await _wait(10)
	_check(serial > 0 and a.action.visible and a.action.item == serial, label + " ground")
	if a.mobile:
		_tap(a, a.action.button)
	else:
		_key(a, KEY_E)
	await _wait(28)
	_check(f.body.weapon == gun and f.body.ammo() == rounds and a.runner.weapon == gun and a.runner.ammo() == rounds, label + " odd pickup")
	if gun == Guns.TWIN:
		_firing(true)
		await _wait(2)
		_firing(false)
		await _wait(12)
		_check(f.body.ammo() == 20 and parity == [0, 1, 0, 1], "odd pickup resumes left")
		_check(b.avatars[f.slot]._action_pose.side == -1 and a.hands._motion.side == -1, "both clients use the same hand")
		_check(not a.runner.can_aim() and not f.body.can_aim(), "both clients reject twin zoom")
	room._die(f, null)
	await _wait(186)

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
	await _card(a, Rules.PAIRS)
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(230)
	b.arena.volley.connect(func(slot: int, _at: Vector3, _ends: PackedVector3Array, _weapon: int, side: int):
		if slot == a.local_slot:
			parity.append(side))
	b.arena.shot.connect(func(slot: int, _at: Vector3, _end: Vector3, weapon: int):
		if slot == a.local_slot:
			heard.append(weapon))
	for gun in [Guns.FANG, Guns.WHISPER, Guns.TWIN, Guns.BOLT]:
		await _exercise(gun)
	room.scores[0] = room.rules.limit
	await _wait()
	_check(room.phase == Rules.RESULTS, "score limit")
	var host: Run = a if room.host == a.arena._member else b
	await _board(b if host == a else a, "again")
	_check(host.party.board.available("again"), "rejoin leaves a viable host")
	await _board(host, "again")
	await _wait(230)
	_check(a.online and a.runner.weapon == Guns.PISTOL and a.runner.credits == 150, "clean rematch")
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	if not failed:
		print("PASS arsenal_client, live clients, touch=", a.mobile)
	quit(int(failed))
