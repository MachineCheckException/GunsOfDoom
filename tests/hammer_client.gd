extends "res://tests/arsenal_client.gd"
const Gear = preload("res://logic/ordnance.gd")
const Utility = preload("res://logic/device_wire.gd")
var motions: Array[int] = []

# Six peers exercise roster and effects. Keep the four extra slots passive
# until the reload assertions finish, independent of their random spawns.
class Observer extends "res://logic/team_brain.gd":
	func decide(_actor: Runner, _enemies: Array[Runner], _allies: Array[Runner], _delta: float,
			_cmd: Command = null) -> Command:
		return Command.new()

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
	await _card(a, Rules.BARRAGE)
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(211)
	for actor in server.party.fighters.values():
		if actor.bot:
			server.party._brains[actor.slot] = Observer.new()
	await _wait(19)
	b.arena.volley.connect(func(slot: int, _at: Vector3, _ends: PackedVector3Array, weapon: int, _side: int):
		if slot == a.local_slot:
			heard.append(weapon))
	var room := server.party
	var f := room.fighters[a.arena._peer.get_unique_id()]
	b.arena.device_received.connect(func(data: Dictionary):
		if data.op == Utility.EVENT:
			var record: Dictionary = data.records[0]
			if record.owner == a.local_slot and record.kind == Guns.HAMMER:
				motions.append(record.op))
	_check(a.runner.weapon == Guns.HAMMER and a.runner.ammo() == 1 and not a.shop_enabled(), "fixed launcher")
	_check(b.avatars[f.slot].weapon == Guns.HAMMER and a.hands._shown == Guns.HAMMER, "models")
	await _capture("ready")
	_firing(true)
	await _wait(2)
	_firing(false)
	await _wait(12)
	_check(heard == [Guns.HAMMER] and motions.front() == Gear.SPAWN, "one visible remote shot")
	_check(f.body.reload_ticks and a.runner.reload_ticks and not a.runner.ammo(), "predict reload")
	await _capture("launch")
	await _wait(105)
	_check(motions == [Gear.SPAWN, Gear.END] and heard == [Guns.HAMMER], "one burst, one impact")
	await _wait(100)
	_check(f.body.ammo() == 1 and a.runner.ammo() == 1, "ready for second shot")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS hammer_client ENet six seats, shot, end, reload, touch=", a.mobile)
	quit(int(failed))
