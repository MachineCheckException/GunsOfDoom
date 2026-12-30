extends "res://tests/device_match.gd"
## Same delayed collision on a legacy duel and a configurable party server.
const Duel = preload("res://logic/arena_match.gd")

func _arm(a: Match.Fighter) -> void:
	a.body.equip_fixed(Guns.BOLT, false)
	a.body.cooldown = 0

func _arc() -> void:
	var r := Rules.defaults()
	r.bots = false
	r.size = 1
	r.cash = 400
	begin(r)
	var a := room.fighters[1]
	var b := room.fighters[2]
	check(room.devices == null, "idle room stays light")
	check(room.buy(a, Wire.buy(a.life, Guns.BOLT)) and a.body.credits == 100, "one bolt costs 300")
	_arm(a)
	room.device_packet.connect(func(id, data):
		if id == 1:
			deliveries.append(Net.unpack(data)))
	shoot(a, b, -.025, 22.5)
	check(room.devices != null and room.devices.flight.count() == 1, "first shot creates ordnance")
	check(a.body.ammo() == 0 and a.body.reload_ticks == Guns.reload_duration(Guns.BOLT), "empty reload")
	check(deliveries.size() == 1 and deliveries[0].records[0].op == Gear.SPAWN, "one visual spawn")
	_step(34)
	check(b.body.hp == 100 and a.damage == 0, "no ray or rewind")
	room.devices.sync()
	check(deliveries.back().op == Net.SYNC and deliveries.back().records[0].pos.x > 21, "returning player sees travelling bolt")
	a.body.equip_fixed(1)
	_step(1)
	check(b.body.hp == 20 and a.damage == 80 and room.devices.flight.count() == 0, "22.5m chest 35 ticks")
	check(deliveries.back().op == Net.EVENT and deliveries.back().records[0].op == Gear.END, "one end event")
	_step(10)
	check(b.body.hp == 20 and a.damage == 80, "no repeated damage")
	_arm(a)
	shoot(a, b, -.025, 22.5)
	_step(24)
	b.body.position.z += 1.0
	_step(16)
	check(b.body.hp == 20 and room.devices.flight.count() == 1, "dodge during flight")
	_step(175)
	check(not room.devices.flight.active(), "bounded lifetime")
	_arm(a)
	shoot(a, b, -.025, 22.5)
	a.body.equip_fixed(1)
	_step(36)
	check(not b.body.hp and a.kills == 1 and b.cause_weapon == Guns.BOLT, "kill tracks original gun")
	check(a.damage == 100, "no extra overkill credit")

func _duel() -> void:
	var duel := Duel.new()
	root.add_child(duel)
	var a := duel._create_fighter(1)
	var b := duel._create_fighter(2)
	var records := []
	duel.outgoing.connect(func(data, _reliable):
		if data[0] == Wire.Kind.DEVICE:
			records.append(Net.unpack(data).records[0].op))
	_arm(a)
	a.body.position = Vector3.UP * 60.0
	a.body.yaw = 0
	a.body.pitch = -.025
	b.body.position = a.body.position + Vector3.RIGHT * 22.5
	b.body.armor = 25
	duel._fire(a, [a, b])
	check(b.body.hp == 100 and records == [Gear.SPAWN], "duel waits")
	for i in 35:
		duel.devices.step()
	check(b.body.hp == 45 and not b.body.armor and a.damage == 80, "duel shield")
	check(records == [Gear.SPAWN, Gear.END], "legacy projectile delivery")
	_arm(a)
	duel._fire(a, [a, b])
	duel._detach_fighter(a)
	check(not duel.devices.flight.active() and records.back() == Gear.CLEAR, "new slot cannot inherit projectiles")
	duel.free()

func _run() -> void:
	_arc()
	_duel()
	if not failed:
		print("PASS bolt_match ", checks, " 45 m/s, delayed hit, rejoin, dodge, armor, switch, leave")
	quit(int(failed))
