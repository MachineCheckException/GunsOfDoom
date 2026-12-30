extends "res://tests/room_barrier.gd"
## Throw with the actual equipment command. Keep cameras deliberately stale
## until the final tick so the server must sample the latest body direction.
const FLASH := Gear.FLASH

func _modes() -> void:
	for mode in Rules.presets():
		var kinds := Catalog.available(Rules.preset(mode))
		check(kinds.has(FLASH) == (kinds.has(Gear.SMOKE) and kinds.has(Gear.FRAG)),"shared room policy")
	for r in [Rules.defaults(),_rules(false),_rules(true,true),{}]:
		for local in [false,true]:
			var kinds := Catalog.available(r,local)
			check(kinds.has(FLASH) == kinds.has(Gear.FRAG),"training and PvP")

func _throw(a) -> void:
	a.body.pitch = -1.49
	a.body.yaw = 0
	a.body.cooldown = 0
	var balance: int = a.body.credits
	check(_send(a,Net.BUY,FLASH) and a.body.credits == balance-50,"flash price")
	var req := Net.request(Net.USE,a.life,room.devices.slots[a.slot].serial,FLASH)
	check(room.devices.accept(a,req) and not room.devices.accept(a,req),"one throw")
	check(not room.devices.slots[a.slot].kind,"slot spent")

func _flash_packets() -> Dictionary:
	var out := {}
	for row in deliveries:
		if row[1].op == Net.BLIND:
			check(not out.has(row[0]),"one private packet")
			out[row[0]] = row[1].ticks
	return out

func _sight() -> void:
	var r := _rules()
	r.size = 2
	begin(r,4)
	var a := room.fighters[1]
	var b := room.fighters[2]
	var ally := room.fighters[3]
	var hidden := room.fighters[4]
	var flight := room.devices.flight
	_pose(a,HERE)
	_pose(b,HERE+Vector3.RIGHT*3,0)
	_pose(ally,HERE+Vector3.RIGHT*2,PI)
	_pose(hidden,HERE+Vector3.BACK*3,-PI/2)
	var wall := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = BoxShape3D.new()
	hull.shape.size = Vector3(8,5,.06)
	wall.add_child(hull)
	wall.position = HERE + Vector3.BACK*1.6
	root.add_child(wall)
	await physics_frame
	deliveries.clear()
	_throw(a)
	_step(Gear.FLASH_FUSE-1)
	check(not flight.flash_left(a.slot) and _flash_packets().is_empty(),"not early")
	# Both players turn after throwing. Neither fires a shot.
	a.body.pitch = 1.49
	b.body.yaw = PI
	_step(1)
	var blinks := _flash_packets()
	check(blinks.size() == 2 and blinks.get(1,1000) < 25 and blinks.get(2,0) > 125,"turn away vs look into blast %s" % blinks)
	check(not flight.flash_left(ally.slot) and not flight.flash_left(hidden.slot),"ally and wall protect")
	check(not a.damage and not room.scores[0] and a.body.hp == 100 and b.body.hp == 100,"zero direct damage")
	_step(18)
	_throw(a)
	_step(Gear.FLASH_FUSE)
	check(flight.flash_left(b.slot) == Gear.FLASH_LIMIT - Gear.FLASH_FUSE - 18,"total duration cap")
	_step(flight.flash_left(b.slot))
	check(not flight.flash_left(b.slot) and flight.active(),"recovery interval")
	_step(Gear.FLASH_GRACE)
	check(not flight.active(),"recovery complete")
	wall.queue_free()

func _return_and_revive() -> void:
	var r := _rules()
	r.size = 2
	r.friendly_fire = true
	begin(r,3)
	var a := room.fighters[1]
	var other := room.fighters[3]
	_pose(a,HERE)
	_pose(other,HERE+Vector3.RIGHT*3,PI)
	var kit := room.devices
	kit.sync()
	_throw(a)
	_step(Gear.FLASH_FUSE+7)
	var before := kit.flight.flash_left(other.slot)
	check(before > 100,"friendly fire enabled")
	var token := room.suspend(3,100)
	_step(11)
	check(room.reclaim(token,30,110),"resume")
	deliveries.clear()
	kit.sync()
	check(_flash_packets() == {30:before-11},"remaining time only")
	room._spawn(other)
	deliveries.clear()
	kit.sync()
	check(not kit.flight.flash_left(other.slot) and _flash_packets().is_empty(),"no blind on fresh life")

func _bot() -> void:
	var r := _rules()
	r.bots = true
	r.size = 2
	begin(r)
	var a := room.fighters[1]
	var bot = room._active_bot(Wire.TEAM_SIZE+1)
	_pose(a,HERE)
	_pose(bot,HERE+Vector3.RIGHT*3,PI)
	bot.body.pitch = -.20
	var pilot = room._brains[bot.slot]._pilot
	pilot.prepare_view(bot.body)
	check(pilot._sight(room._space,bot.body,a.body).is_finite(),"bot has sight")
	_throw(a)
	_step(Gear.FLASH_FUSE)
	check(room.devices.flight.flash_left(bot.slot)>80,"wave or PvP bot exposed")
	var cmd := room._next_command(bot,DT)
	check(not cmd.shoot and pilot.flash_blind and not pilot._sight(room._space,bot.body,a.body).is_finite(),"blind bot cannot reacquire")
	_step(Gear.FLASH_LIMIT)
	room._next_command(bot,DT)
	pilot.prepare_view(bot.body)
	check(not pilot.flash_blind and pilot._sight(room._space,bot.body,a.body).is_finite(),"sight restored")

func _run() -> void:
	room.device_packet.connect(func(id,data): deliveries.append([id,Net.unpack(data)]))
	_modes()
	await _deck()
	await _sight()
	_return_and_revive()
	_bot()
	if not failed:
		print("PASS room_flash ",checks," turn, occlusion, chain cap, bot, ally and reconnect")
	quit(int(failed))
