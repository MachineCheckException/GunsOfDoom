extends "res://tests/device_match.gd"

func _run() -> void:
	var r := Rules.defaults()
	r.bots = false
	r.size = 1
	r.cash = 400
	begin(r)
	var normal := room.fighters[1]
	check(not room.buy(normal, Wire.buy(normal.life, Guns.HAMMER)) and normal.body.credits == 400, "no shop purchase")
	r.arsenal = 2
	r.allowed_mask = 1 | (1 << (Guns.HAMMER - 1))
	check(not Rules.valid(r), "hammer cannot become a free starter")
	r.erase("allowed_mask")
	r.arsenal = 1
	r.kit = Guns.HAMMER
	r.cash = 0
	check(Rules.valid(r), "fixed private kit")
	r.headshots = true
	check(not Rules.valid(r), "incompatible headshots")
	var card := Rules.preset(Rules.BARRAGE)
	begin(card)
	check(Rules.arena(card) == 7 and room.fighters.size() == 6 and not Rules.shop_enabled(card), "six on roofs")
	for player in room.fighters.values():
		check(player.body.weapon == Guns.HAMMER and player.body.ammo() == 1 and not player.body.has_weapon(Guns.PISTOL), "same kit")
	var a := room.fighters[1]
	var b := room.fighters[2]
	shoot(a, b, 0.04, 10.0)
	check(a.body.reload_ticks == 196 and a.body.ammo() == 0 and b.body.hp == 100, "2.8 s reload before impact")
	check(room.devices.flight.snapshot()[0].kind == Guns.HAMMER, "server round")
	_step(25)
	check(b.body.hp == 100, "no early blast")
	_step(7)
	check(b.body.hp == 20 and a.body.hp == 100 and not room.devices.flight.active(), "single direct explosion")
	a.body.equip_fixed(Guns.HAMMER, false)
	shoot(a, b, -0.1, 1.45)
	_step(6)
	check(a.body.hp > 20 and a.body.hp < 100 and b.body.hp == 0 and a.kills == 1, "self exposure and kill")
	check(b.cause_weapon == Guns.HAMMER and a.damage == 100, "no credit for self damage")
	room._spawn(b)
	check(b.body.weapon == Guns.HAMMER and b.body.ammo() == 1, "clean respawn")
	var system := room.devices.flight
	for i in Gear.PER_OWNER:
		check(system.launch(Guns.HAMMER, a.slot, Vector3.ZERO, Vector3.RIGHT) > 0, "launch within limit")
	check(not system.can_launch(Guns.HAMMER, a.slot), "capacity")
	var total := system.count()
	a.body.equip_fixed(Guns.HAMMER, false)
	shoot(a, b, 0, 5.0)
	check(system.count() == total and a.body.ammo() == 1 and events.is_empty(), "no shot or reload after refusal")
	system.forget(a.slot)
	check(not system.active(), "cleanup")
	if not failed:
		print("PASS hammer_match ", checks, " roofs, fixed kit, splash, self damage, ordinary shop, limits")
	quit(int(failed))
