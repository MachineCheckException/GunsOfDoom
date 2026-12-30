extends "res://tests/room_barrier.gd"
## Inspect both the recipient-specific events and the rejoin records.
## A third observer changes team only in this test to exercise filtering
## for connections that cannot normally join the cooperative enemy wave.
const MINE := Gear.MINE
const POST := Vector3(-6.35,.005,0)

func _offered() -> void:
	for mode in Rules.presets():
		var r := Rules.preset(mode)
		check(Catalog.available(r).has(MINE) == (mode == Rules.SURVIVAL),"co-op only")
		check(not Catalog.available(r,true).has(MINE),"not in range")
	for team in [false,true]:
		for free in [false,true]:
			check(not Catalog.available(_rules(team,free)).has(MINE),"not in training or custom PvP")
	for team in [false,true]:
		begin(_rules(team))
		var f := room.fighters[1]
		var cost := f.body.credits
		check(not _send(f,Net.BUY,MINE) and not _send(f,Net.USE,MINE) and f.body.credits == cost,"no forged PvP requests")
		check(not room.devices.field.can_deploy(MINE,f.slot),"no deployment in PvP")

func _recipients(op: int) -> Array[int]:
	var ids: Array[int] = []
	for msg in deliveries:
		if msg[1].op != Net.EVENT:
			continue
		var row: Dictionary = msg[1].records[0]
		if row.kind != MINE or row.op != op:
			continue
		check(row.owner == -1 and not row.has("team"),"no identity in public rows")
		ids.append(msg[0])
	ids.sort()
	return ids

func _place(f) -> void:
	_pose(f,POST,PI)
	check(_send(f,Net.BUY,MINE) and f.body.credits == 50,"real price")
	deliveries.clear()
	var action := Net.request(Net.USE,f.life,room.devices.slots[f.slot].serial,MINE)
	check(room.devices.accept(f,action) and not room.devices.accept(f,action),"one edge")
	check(not room.devices.slots[f.slot].kind,"one charge consumed")

func _privacy() -> void:
	begin(Rules.preset(Rules.SURVIVAL),3)
	await physics_frame
	var kit := room.devices
	var field := kit.field
	var a := room.fighters[1]
	var b := room.fighters[2]
	var c := room.fighters[3]
	c.team = 1
	kit.sync()
	_pose(a,Vector3(0,.005,0))
	check(_send(a,Net.BUY,MINE),"buy on spawn")
	check(not _send(a,Net.USE,MINE) and kit.slots[a.slot].kind == MINE,"deny at defender spawn")
	for at: Vector3 in Field.Lab.WAVES[0]:
		_pose(a,at)
		check(not _send(a,Net.USE,MINE),"deny at wave gate")
	_pose(a,POST,PI)
	deliveries.clear()
	check(_send(a,Net.USE,MINE),"clear floor")
	check(_recipients(Gear.FIELD) == [1,2],"only squad sees placement")
	check(field.snapshot().is_empty() and field.snapshot(1).is_empty() and field.snapshot(0).size() == 1,"private field")
	check(not field.needs_targets(),"no polling while unarmed")
	a.body.credits = 250
	check(not _send(a,Net.BUY,MINE) and a.body.credits == 250,"no duplicate purchase")
	var row := field.snapshot(0)[0]
	_pose(b,row.pos)
	_step(Field.MINE_ARM-1)
	check(field.needs_targets() and field.snapshot(0)[0].ticks == 2,"exact arming deadline")
	deliveries.clear()
	_step(1)
	check(_recipients(Gear.FIELD) == [1,2] and field.snapshot(0)[0].ticks == 1,"private arming")
	_step(100)
	check(field.active() and b.body.hp == 100 and a.body.hp == 100,"owner and teammate safe")
	for peer in [3,2]:
		var token := room.suspend(peer,100)
		var joined: int = 100+peer
		check(room.reclaim(token,joined,110),"resumed")
		deliveries.clear()
		kit.sync()
		var msg: Array = deliveries.back()
		check(msg[0] == joined and msg[1].op == Net.SYNC and msg[1].records.size() == (1 if peer == 2 else 0),"private reconnect")
		if peer == 2:
			check(msg[1].records[0].ticks == 1 and msg[1].records[0].owner == -1,"armed sync")
	c.team = 0
	deliveries.clear()
	room.depart(1)
	check(not field.active() and _recipients(Gear.CLEAR) == [102,103],"leave removes mine")
	check(not field.needs_targets() and not field._plates,"no stale plate")

func _disarm() -> void:
	begin(Rules.preset(Rules.SURVIVAL))
	await physics_frame
	var a := room.fighters[1]
	var kit := room.devices
	_place(a)
	await physics_frame
	for i in 3:
		_pose(a,POST,PI)
		a.body.pitch = -.8
		room.tick += 25
		a.view_tick = room.tick
		room._fire(a,[a])
		var rows := kit.field.snapshot(0)
		if i < 2:
			check(rows.size() == 1 and rows[0].vel.y == 20-9*(i+1),"plate damage")
	check(not kit.field.active() and _recipients(Gear.CLEAR) == [1,2] and _recipients(Gear.END).is_empty(),"safe disarm by shooting")
	check(not a.kills and not a.damage,"no points for destroying device")

func _wave() -> void:
	begin(Rules.preset(Rules.SURVIVAL))
	await physics_frame
	var a := room.fighters[1]
	var b := room.fighters[2]
	var kit := room.devices
	_place(a)
	var row := kit.field.snapshot(0)[0]
	var wave = room.variant
	wave._until = room.tick
	wave.before()
	var bot = room._active_bot(Wire.TEAM_SIZE)
	check(bot and bot.team == 1 and bot.body.collision_mask == room._shot_ray.collision_mask,"real wave bot")
	_pose(bot,row.pos+Vector3.LEFT*.6)
	_pose(b,row.pos+Vector3.RIGHT*.6)
	bot.body.hp = 45
	_step(Field.MINE_ARM-1)
	check(bot.body.hp == 45 and not a.damage,"cannot trip early")
	events.clear()
	deliveries.clear()
	_step(1)
	check(not bot.body.hp and bot.cause_weapon == MINE and bot.eliminated and wave.defeated == 1,"actual wave hit")
	check(a.kills == 1 and a.damage == 45 and a.body.hp == 100 and b.body.hp == 100,"single credited kill")
	check(_recipients(Gear.END) == [1,2] and not kit.field.active(),"single explosion per squad member")
	var frags := 0
	for data: PackedByteArray in events:
		if data[0] == Wire.Kind.FRAG:
			frags += 1
			check(Wire.valid_frag(data,Wire.TEAM_SLOTS) and data[7] == MINE,"cause in kill feed")
	check(frags == 1,"one frag")
	wave.after()
	_step(150)
	check(a.kills == 1 and not kit.field.needs_targets() and not kit.field._plates,"no repeat")

func _run() -> void:
	room.device_packet.connect(func(id,data): deliveries.append([id,Net.unpack(data)]))
	_offered()
	await _privacy()
	await _disarm()
	await _wave()
	if not failed:
		print("PASS room_mine ",checks," ownership, private sync, disarm, bots, kill and departure")
	quit(int(failed))
