extends "res://tests/party_client.gd"
const Guns = Run.Ballistics
const Trade = preload("res://logic/weapon_trade.gd")
const Wire = Trade.Wire

func _use(client: Run) -> void:
	if client.mobile:
		_tap(client, client.action.button)
	else:
		_key(client, KEY_E)
		var event := InputEventKey.new()
		event.keycode = KEY_E
		event.pressed = false
		client._input(event)

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	c = _client()
	await _wait(5)
	await _enter(a, "Первый")
	await _enter(b, "Соперник")
	await _enter(c, "Напарник")
	await _card(a, Rules.PAIRS)
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _lobby(a, "primary")
	await _wait(230)
	var room := server.party
	var x := room.fighters[a.arena._peer.get_unique_id()]
	var y := room.fighters[c.arena._peer.get_unique_id()]
	var enemy := room.fighters[b.arena._peer.get_unique_id()]
	_check(x.team == y.team and enemy.team != x.team, "teams")
	room._start_life(x, 0, room.layout.feet(0), 0.0)
	room._start_life(y, 1, room.layout.feet(1), PI)
	x.body.take_weapon(1, 17)
	x.body.select(1, null)
	await _wait(30)
	_check(a.action.kind == &"trade" and a.action.detail.contains("Напарник"), "name and offer")
	_use(a)
	await _wait()
	_check(room.trade.pending.size() == 2 and a.action.kind == &"wait" and c.action.kind == &"accept", "private choice")
	_check(c.action.title.contains("17/30") and not b.action.visible, "ammo and privacy")
	_check(x.body.has_weapon(1) and not y.body.has_weapon(1), "nothing before acceptance")
	var id := c.action.item
	await _capture("offer")
	var ignore := func(_p, _data): pass
	_check(not room.trade.request(room, x.id, Trade.answer(x.life, id), ignore), "no self-accept")
	_check(not room.trade.request(room, enemy.id, Trade.answer(enemy.life, id), ignore), "no enemy accept")
	_check(not room.trade.request(room, y.id, Trade.answer(y.life + 1, id), ignore), "wrong life")
	_use(c)
	await _wait(22)
	_check(room.trade.pending.is_empty() and not x.body.has_weapon(1) and y.body.has_weapon(1), "gift")
	_check(a.runner.weapon == Guns.PISTOL and c.runner.weapon == 1 and c.runner.ammo() == 17, "gift replicated")
	_check(not room.trade.request(room, y.id, Trade.answer(y.life, id), ignore), "replay")
	x.body.take_weapon(Guns.TRIDENT, 3)
	await _wait(22)
	_check(c.action.kind == &"trade" and c.action.detail.contains("TRIDENT"), "replacement terms")
	_use(c)
	await _wait()
	_check(a.action.kind == &"accept" and a.action.detail.contains("TRIDENT"), "recipient confirms outgoing item")
	await _capture("accept")
	_use(a)
	await _wait(24)
	_check(a.runner.weapon == 1 and a.runner.ammo() == 17 and c.runner.weapon == Guns.TRIDENT and c.runner.ammo() == 3, "ammo traded both ways")
	_check(x.body.credits == 150 and y.body.credits == 150 and room.ground.items.is_empty(), "wallet unchanged")
	var request := Trade.offer(x.life, y.slot, 1, y.life, Guns.TRIDENT)
	_check(room.trade.request(room, x.id, request, ignore), "second offer")
	id = room.trade.pending[x.id].id
	y.body.magazines[Guns.TRIDENT - 1] = 2
	_check(not room.trade.request(room, y.id, Trade.answer(y.life, id), ignore), "late ammo change")
	_check(room.trade.request(room, x.id, request, ignore), "fresh terms")
	room.trade.pending[x.id].until = room.tick
	room.trade.expire(room, ignore)
	_check(room.trade.pending.is_empty(), "expiry")
	_check(room.trade.request(room, x.id, request, ignore), "offer before leaving base")
	id = room.trade.pending[x.id].id
	y.body.position = room.layout.feet(8)
	_check(not room.trade.request(room, y.id, Trade.answer(y.life, id), ignore), "leaving zone cancels")
	_check(not room.trade.request(room, x.id, request, ignore), "out of range")
	_check(x.body.weapon == 1 and y.body.weapon == Guns.TRIDENT, "no duplication")
	room.scores[0] = room.rules.limit
	await _wait()
	for client in [a, b, c]:
		client.leave_match()
	await _wait()
	if not failed:
		print("PASS team trades on real clients, gifts, confirmations, ammo, stale offers, range, privacy, touch=", a.mobile)
	quit(int(failed))
