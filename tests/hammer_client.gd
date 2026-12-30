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

func _hold(ticks: int) -> void:
	for i in ticks:
		# Desktop polls the physical mouse on every tick. Supply the intent
		# to this client only. A screen touch stays down until its release.
		if not a.mobile:
			_firing(true)
		await physics_frame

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
	# Hold the button beyond a server refusal. With four live rounds the
	# shooter must keep the round, then release and press to try again.
	if not room.devices:
		room.devices = room.MatchDevices.new(room, false)
	var flight := room.devices.flight
	for i in Gear.PER_OWNER:
		_check(flight.launch(Guns.HAMMER, f.slot, Vector3(0, 90, i), Vector3.RIGHT) > 0, "occupied flight slot")
	await _wait(4)
	_check(not flight.can_launch(Guns.HAMMER, f.slot), "full flight queue")
	var confirmed: Array[int] = []
	var verify := func(roster: Array):
		for state: Dictionary in roster:
			if state.slot == f.slot and state.extra & Run.Runner.TRIGGER_BIT and state.ammo == 1:
				# Runs just after DustRun applies this exact snapshot.
				confirmed.append(a.runner.ammo())
				_check(a.runner.trigger_locked and not a.runner.reload_ticks and a.runner.ammo() == 1, "first correction")
	a.arena.snapshot.connect(verify)
	_firing(true)
	await _hold(22)
	a.arena.snapshot.disconnect(verify)
	_check(not confirmed.is_empty(), "received rejection with trigger lock")
	_check(f.body.ammo() == 1 and f.body.trigger_locked and not f.body.reload_ticks, "rejected trigger")
	_check(a.hud._vitals.w == 1 and not a.hud._inventory.y, "ammo and reload readout")
	flight.forget(f.slot)
	await _hold(12)
	_check(heard.is_empty() and f.body.ammo() == 1 and a.runner.ammo() == 1, "no delayed shot after a refusal")
	_firing(false)
	await _wait(5)
	_check(not f.body.trigger_locked and not a.runner.trigger_locked, "trigger released")
	motions.clear()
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
