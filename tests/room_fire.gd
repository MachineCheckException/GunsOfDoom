extends "res://tests/room_barrier.gd"
## Authoritative room handling plus a small isolated geometry fixture.
const FIRE := Gear.FIRE
const SMOKE := Gear.SMOKE
const Shapes = preload("res://logic/ordnance_mesh.gd")

func _modes() -> void:
	for id in Rules.presets():
		var kinds := Catalog.available(Rules.preset(id))
		check(kinds.has(FIRE) == (kinds.has(SMOKE) and kinds.has(Gear.FRAG)),"same room policy")
	for r in [Rules.defaults(),_rules(false),_rules(true,true),{}]:
		for local in [false,true]:
			var kinds := Catalog.available(r,local)
			check(kinds.has(FIRE) == kinds.has(Gear.FRAG),"practice and custom")

func _throw(a, kind: int) -> void:
	var balance: int = a.body.credits
	_pose(a,HERE)
	a.body.pitch = -1.49
	check(_send(a,Net.BUY,kind) and a.body.credits == balance-Catalog.price(kind),"cost")
	var req := Net.request(Net.USE,a.life,room.devices.slots[a.slot].serial,kind)
	check(room.devices.accept(a,req) and not room.devices.accept(a,req),"one throw")

func _cadence() -> void:
	var r := _rules()
	r.size = 2
	begin(r,3)
	var a := room.fighters[1]
	var b := room.fighters[2]
	var ally := room.fighters[3]
	var kit := room.devices
	_pose(b,HERE+Vector3.RIGHT*2.2)
	_pose(ally,HERE+Vector3.RIGHT*1.1)
	_throw(a,FIRE)
	_step(12)
	check(a.body.hp == 90 and b.body.hp == 90 and ally.body.hp == 100,"first burn, ally immunity")
	var row := kit.flight.snapshot()[0]
	check(row.op == Gear.FIELD and row.ticks > 340,"contact ignition")
	a.body.position += Vector3.LEFT*6
	_step(row.ticks - Gear.FIRE_TICKS + Gear.FIRE_STEP - 1)
	check(b.body.hp == 90,"no early burn")
	_step(1)
	check(b.body.hp == 80 and a.body.hp == 90,"exact second tick, exit")
	for i in range(2,10):
		_step(Gear.FIRE_STEP)
		check(b.body.hp == (9-i)*10,"tick %d" % i)
	check(b.cause_weapon == FIRE and a.kills == 1 and a.damage == 100 and ally.body.hp == 100,"kill and attribution")
	check(kit.flight.snapshot()[0].ticks == Gear.FIRE_STEP,"last interval")
	_step(Gear.FIRE_STEP)
	check(not kit.flight.active() and kit.flight.snapshot().is_empty(),"five second expiry")

func _bots() -> void:
	var r := _rules()
	r.size = 2
	r.bots = true
	begin(r)
	var a := room.fighters[1]
	var bot = room._active_bot(Wire.TEAM_SIZE+1)
	var task = room._brains[bot.slot].task
	_pose(bot,HERE+Vector3.RIGHT*2.4)
	task.set_goal(HERE+Vector3.RIGHT*4,160,10,&"hold",Vector3.INF)
	_throw(a,FIRE)
	_step(32)
	check(task.remaining > 0 and task.reach == Gear.FIRE_RADIUS and bot.body.hp == 90,"bot reacts")
	_throw(a,SMOKE)
	_step(Gear.SMOKE_FUSE)
	check(task.remaining <= 0 and task.role == &"hold","safe lane preserves previous orders")
	var hp: int = bot.body.hp
	_step(2*Gear.FIRE_STEP)
	check(bot.body.hp == hp,"no burn after smoke")
	_throw(a,FIRE)
	_step(15)
	check(room.devices.flight.count() == 1 and bot.body.hp == hp,"already extinguished on landing")

func _slab(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var part := CollisionShape3D.new()
	part.shape = BoxShape3D.new()
	part.shape.size = size
	body.add_child(part)
	body.position = center
	root.add_child(body)

func _fixture(g: Gear, kind: int, pos: Vector3):
	var key := g.launch(kind,0,pos,Vector3.DOWN)
	var r := g._live[key]
	r.vel = Vector3.ZERO
	r.ticks = 1
	r.resting = true
	return r

func _floor_test() -> void:
	var pos := Vector3(36,60,0)
	_slab(pos+Vector3(-1,-.1,0),Vector3(3.6,.2,8))
	_slab(pos+Vector3(2.6,-.1,0),Vector3(2.2,.2,8))
	_slab(pos+Vector3(0,.74,2),Vector3(5,.1,1))
	await physics_frame
	var g := Gear.new()
	var hurt := []
	g.damage.connect(func(_src,slot,_amount,_zone,_point,_kind,_id): hurt.append(slot))
	var boxes := {1:Vector4(36,60,-2,1.78),2:Vector4(38,60,0,1.78),3:Vector4(36,60.79,2,1.78)}
	_fixture(g,FIRE,pos+Vector3.UP*.1)
	g.step(room._space,1,boxes)
	check(hurt == [1],"no transfer across gap or deck %s" % [hurt])
	var at: Vector3 = g.snapshot()[0].pos
	var mesh := Shapes.fire(at,room._space,1)
	check(mesh.get_aabb().end.x < 1.45 and mesh.get_aabb().position.x < -2.55,"mesh stops at same edge")
	var lower := pos+Vector3(0,.055,2)
	var upper := pos+Vector3(0,.84,2)
	g.reset()
	_fixture(g,FIRE,upper)
	g.step(room._space,1,{})
	_fixture(g,SMOKE,lower)
	g.step(room._space,1,{})
	check(g.count() == 2 and g.snapshot()[1].pos.y < upper.y,"no smoke through low ceiling")
	# The smoke must win both an ignition and a periodic tick tie,
	# independently of the order of the underlying launch records.
	for active in [true,false]:
		for reverse in [true,false]:
			g.reset()
			hurt.clear()
			for kind in ([SMOKE,FIRE] if reverse else [FIRE,SMOKE]):
				var r = _fixture(g,kind,pos+Vector3.UP*.055)
				if kind == FIRE and active:
					r.field = true
					r.ticks = Gear.FIRE_STEP+1
			g.step(room._space,1,boxes)
			check(g.count() == 1 and g.snapshot()[0].kind == SMOKE and hurt.is_empty(),"same-tick suppression")

func _run() -> void:
	_modes()
	await _deck()
	_cadence()
	_bots()
	await _floor_test()
	if not failed:
		print("PASS room_fire ",checks," damage cadence, smoke priority, decks, gaps, bots and kill")
	quit(int(failed))
