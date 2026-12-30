extends "res://tests/room_barrier.gd"
## Exercise actual kit prices, command revisions, shot suppression, the
## return snapshot and damage ordering without a network or synthetic clock.
const MED := Gear.MEDKIT
const Aid = Devices.Medkit

func _packet(who: int) -> Dictionary:
	for i in range(deliveries.size() - 1, -1, -1):
		var entry: Array = deliveries[i]
		if entry[0] == who and entry[1].get("op") == Net.SLOT:
			return entry[1]
	return {}

func _policy() -> void:
	for mode in Rules.presets():
		var choices := Catalog.available(Rules.preset(mode))
		check(choices.has(MED) == (choices.has(Gear.SMOKE) and choices.has(Gear.FRAG)), "room policy")
	for rules in [Rules.defaults(), _rules(), _rules(false, true), {}]:
		for local in [false, true]:
			var items := Catalog.available(rules, local)
			check(items.has(MED) == items.has(Gear.FRAG), "optional devices and practice")
	check(Catalog.price(MED) == 75 and Aid.TICKS == 140, "published terms")
	check(Net.unpack(Net.inventory(3, 7, 0, Net.HEALING, Aid.TICKS + 1)).is_empty(), "time limit")
	check(not MED in Net.PROJECTILES, "no projectile")

func _body() -> void:
	begin(_rules())
	var a := room.fighters[1]
	var b := room.fighters[2]
	var kit := room.devices
	_pose(a, HERE)
	_pose(b, HERE + Vector3.RIGHT * 6)
	kit.sync()
	deliveries.clear()
	check(_send(a, Net.BUY, MED) and a.body.credits == 325, "purchase")
	check(not _send(a, Net.BUY, MED) and a.body.credits == 325, "no duplicate payment")
	var req := Net.request(Net.USE, a.life, kit.slots[a.slot].serial, MED)
	check(not kit.accept(a, req) and kit.slots[a.slot].kind == MED, "keep medkit at full HP")
	a.body.hp = 42
	a.body.armor = 19
	for field in ["reload_ticks", "cooldown", "salvo", "swap"]:
		a.body.set(field, 1)
		check(not kit.accept(a, req) and kit.slots[a.slot].kind == MED, "busy " + field)
		a.body.set(field, 0)
	check(kit.accept(a, req), "activate")
	var answer := _packet(1)
	check(answer.kind == 0 and answer.reason == Net.HEALING and answer.ticks == Aid.TICKS, "private clock")
	check(not kit.accept(a, req) and not _send(a, Net.BUY, Gear.FRAG), "no replay or replacement")
	check(not kit.slots[a.slot].kind and not kit.flight.active(), "spent at start")
	var before := a.body.ammo()
	for i in Aid.TICKS - 1:
		check(not a.body.wants_shot(true), "held trigger")
		room._fire(a, [a, b])
		_step(1)
		check(a.body.hp == 42 and a.body.ammo() == before, "no early heal or shot")
	check(not a.body.take_hit(0) and a.body.medkit_until, "zero damage does not interrupt")
	_step(1)
	check(a.body.hp == 77 and a.body.armor == 19 and a.body.can_fire(), "35 HP after 2s")
	check(_packet(1).reason == Net.CURRENT and not _packet(1).ticks and _packet(2).is_empty(), "owner only")
	_step(Aid.TICKS)
	check(a.body.hp == 77 and kit._healing.is_empty(), "no second payout")
	check(_send(a, Net.BUY, MED) and _send(a, Net.USE, MED), "second charge")
	_step(Aid.TICKS)
	check(a.body.hp == 100 and a.body.armor == 19, "health cap, no shield")

func _interrupt() -> void:
	for source in ["shield", "bullet", "blast", "self", "fire", "lethal"]:
		begin(_rules())
		var a := room.fighters[1]
		var b := room.fighters[2]
		_pose(a, HERE)
		_pose(b, HERE + Vector3.RIGHT * 4)
		var kit := room.devices
		a.body.hp = 50
		a.body.armor = 25 if source == "shield" else 0
		check(_send(a, Net.BUY, MED) and _send(a, Net.USE, MED), "activate before " + source)
		_step(Aid.TICKS - 1)
		kit.gather()
		match source:
			"blast", "self", "fire":
				kit._impact(a.slot if source == "self" else b.slot, a.slot, 13, -1,
						HERE, Gear.FIRE if source == "fire" else Gear.FRAG, 1)
			_:
				room._apply_hit(b, a, 60 if source == "lethal" else 13, 0, b.body.eye())
		check(not a.body.medkit_until, "interrupted immediately by " + source)
		if source == "shield":
			check(a.body.hp == 50 and a.body.armor == 12, "shield only")
			a.body.armor = 25 # Even replacing armour cannot hide the impact.
		_step(1)
		var expected := 50 if source == "shield" else (0 if source == "lethal" else 37)
		check(a.body.hp == expected and not kit.slots[a.slot].kind, "no refund " + source)
		check(_packet(1).reason == Net.INTERRUPTED and not _packet(1).ticks, "interrupted packet")
		_step(10)
		check(a.body.hp == expected and kit._healing.is_empty(), "interrupted heal returned")

func _resume() -> void:
	begin(_rules())
	var a := room.fighters[1]
	var kit := room.devices
	kit.sync()
	a.body.hp = 45
	check(_send(a, Net.BUY, MED) and _send(a, Net.USE, MED), "start before loss")
	var serial: int = kit.slots[a.slot].serial
	_step(39)
	var token := room.suspend(1, 100)
	_step(15)
	check(room.reclaim(token, 20, 300), "reconnect")
	deliveries.clear()
	kit.sync()
	var state := _packet(20)
	check(state.reason == Net.HEALING and state.ticks == Aid.TICKS - 54, "remaining ticks")
	check(not state.kind and state.serial == serial and state.life == a.life, "no duplicate kit")
	_step(state.ticks)
	check(a.body.hp == 80 and _packet(20).reason == Net.CURRENT, "original deadline")
	check(_send(a, Net.BUY, MED) and _send(a, Net.USE, MED), "start before longer loss")
	token = room.suspend(20, 500)
	_step(Aid.TICKS + 5)
	check(room.reclaim(token, 30, 3000), "return after treatment")
	deliveries.clear()
	kit.sync()
	state = _packet(30)
	check(state.reason == Net.CURRENT and not state.ticks and not state.kind and a.body.hp == 100, "no stale timer")

func _lifecycle() -> void:
	for cause in ["reset", "spawn", "leave"]:
		begin(_rules(true, true))
		var a := room.fighters[1]
		a.body.hp = 20
		var kit := room.devices
		check(_send(a, Net.BUY, MED) and not a.body.credits, "free training")
		var cmd := Net.request(Net.USE, a.life, kit.slots[a.slot].serial, MED)
		check(kit.accept(a, cmd) and not kit.slots[a.slot].kind, "training still spends the kit")
		match cause:
			"reset": kit.reset_round()
			"spawn": room._spawn(a)
			"leave": room.depart(1)
		check(kit._healing.is_empty() and not a.body.medkit_until, "cleanup " + cause)
		if cause != "leave":
			check(not kit.accept(a, cmd), "replayed use after " + cause)
			a.body.hp = 31
			_step(Aid.TICKS)
			check(a.body.hp == 31, "no late health " + cause)
	begin(Rules.defaults())
	check(room.devices == null, "no equipment in default room")
	var a := room.fighters[1]
	a.body.equip_fixed(Guns.BOLT)
	room._fire(a, room.fighters.values())
	check(room.devices != null and room.devices.choices.is_empty() and not _send(a, Net.BUY, MED),
			"lazy projectile channel grants no items")

func _rescue() -> void:
	begin(Rules.preset(Rules.SURVIVAL))
	var victim := room.fighters[1]
	var other := room.fighters[2]
	var wave = room.variant
	check(_send(victim, Net.BUY, MED) and _send(other, Net.BUY, MED), "cooperative shop")
	wave._start_wave()
	victim.body.take_hit(100)
	room._die(victim, null)
	check(wave.frozen(victim) and victim.body.hp == 1 and not _send(victim, Net.USE, MED), "down is not treatment")
	other.body.hp = 25
	check(_send(other, Net.USE, MED), "treat oneself near a patient")
	_step(Aid.TICKS)
	check(other.body.hp == 60 and victim.body.hp == 1 and wave.frozen(victim), "no ally revival")
	check(room.devices.slots[victim.slot].kind == MED, "wounded use refused")

func _run() -> void:
	room.device_packet.connect(func(id, data): deliveries.append([id, Net.unpack(data)]))
	_policy()
	await _deck()
	_body()
	_interrupt()
	_resume()
	_lifecycle()
	_rescue()
	if not failed:
		print("PASS MEDKIT checks=", checks, " damage, shield, interruptions, recovery, return, co-op")
	quit(int(failed))
