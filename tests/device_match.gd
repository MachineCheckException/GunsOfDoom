extends "res://tests/short_modes.gd"
const Devices = preload("res://logic/match_devices.gd")
const Gear = Devices.Gear
const Net = Devices.Packet
const Catalog = Devices.Catalog
var deliveries := []

func _send(f, op: int, kind: int) -> bool:
	var inventory: Dictionary = room.devices.slots[f.slot]
	return room.devices.accept(f, Net.request(op, f.life, inventory.serial, kind))

func _step(count: int) -> void:
	for i in count:
		room.tick += 1
		room.devices.step()

func _run() -> void:
	var r := Rules.defaults()
	r.bots = false
	r.size = 1
	r.cash = 400
	r.devices = true
	check(Rules.valid(r) and Packet.request(Packet.action("config", r, {"phase":0,"round_id":1}), 1, 0).args == r, "options wire")
	room.device_packet.connect(func(id, data): deliveries.append([id, Net.unpack(data)]))
	begin(r)
	var a := room.fighters[1]
	var b := room.fighters[2]
	var server := room.devices
	var s: Dictionary = server.slots[a.slot]
	server.sync()
	check(deliveries.size() == 4, "one private load and snapshot each")
	_check_serial(a)
	var before := a.body.credits
	check(_send(a, Net.BUY, Gear.SMOKE) and a.body.credits == before - 50, "smoke bought once")
	check(not _send(a, Net.BUY, Gear.SMOKE), "no duplicate")
	var drop := Net.request(Net.USE, a.life, s.serial, s.kind)
	a.body.cooldown = 1
	check(not server.accept(a, drop) and s.kind == Gear.SMOKE, "gun timer")
	a.body.cooldown = 0
	var ground := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = BoxShape3D.new()
	hull.shape.size = Vector3(80, 1, 80)
	ground.add_child(hull)
	root.add_child(ground)
	ground.position.y = 59.5
	await physics_frame
	await physics_frame
	a.body.position = Vector3(0, 60.01, 0)
	b.body.position = Vector3(8, 60.01, 0)
	a.body.pitch = -1.5
	a.body.yaw = 0
	check(server.accept(a, drop) and s.kind == 0 and not server.accept(a, drop), "one edge spends one grenade")
	check(server.flight.count() == 1, "one trajectory")
	_step(Gear.SMOKE_FUSE)
	var cloud: Dictionary = server.flight.snapshot()[0]
	check(cloud.kind == Gear.SMOKE and cloud.op == Gear.FIELD and server.obscured(cloud.pos, b.body.position), "visibility")
	var to_return := room.suspend(2, 100)
	check(room.reclaim(to_return, 42, 110), "reconnected")
	deliveries.clear()
	server.sync()
	check(deliveries.size() == 2 and deliveries.back()[0] == 42 and deliveries.back()[1].records == [cloud], "existing cloud without replay")
	server.sync()
	check(deliveries.size() == 2, "one sync")
	b.body.position = a.body.position + Vector3.RIGHT * 0.8
	b.body.hp = 10
	a.body.cooldown = 0
	check(_send(a, Net.BUY, Gear.FRAG) and _send(a, Net.USE, Gear.FRAG), "frag")
	_step(Gear.FRAG_FUSE - 1)
	check(a.body.hp == 100 and b.body.hp == 10, "no early damage")
	_step(1)
	check(a.body.hp < 100 and a.body.hp > 0 and b.body.hp == 0, "self risk and enemy")
	check(b.cause_weapon == Gear.FRAG and a.kills == 1 and room.scores[0] == 1, "normal kill attribution")
	check(Wire.valid_frag(Wire.frag(1, 1, 2, Gear.FRAG, 0), 60), "ordnance elimination")
	room._spawn(a)
	check(not server.accept(a, drop) and server.slots[a.slot].kind == 0, "stale throws")
	_step(Gear.SMOKE_TICKS)
	check(not server.flight.active() and not server.obscured(cloud.pos, b.body.position), "expired")
	begin(Rules.defaults())
	check(room.devices == null, "normal room unchanged")
	r.headshots = true
	check(not Rules.valid(r), "headshot conflict")
	if not failed:
		print("PASS device match ", checks, " slot, smoke, return, frag, payment and expiry")
	quit(int(failed))

func _check_serial(f) -> void:
	var before: int = f.body.credits
	check(not room.devices.accept(f, Net.request(Net.BUY, f.life, 0, Gear.FRAG)), "reject old inventory")
	check(f.body.credits == before, "no debit")
