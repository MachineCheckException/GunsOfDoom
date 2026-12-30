extends "res://tests/device_match.gd"
## Use the room's buy, input, pellet resolver and bot movement. A floating
## test deck keeps the shots reproducible and away from map props.
const Field = preload("res://logic/room_field.gd")
const Layout = Field.Layout
const WALL := Gear.BARRIER
const LAYER := Field.PRIVATE_LAYER
const HERE := Vector3(0,60.005,0)

func _rules(team := true, training := false) -> Dictionary:
	var r := Rules.defaults()
	r.bots = false
	r.mode = Rules.TEAMS if team else Rules.FFA
	r.size = 1 if team else 3
	if training:
		r.cash = 0
		r.arsenal = 3
	else:
		r.cash = 400
		r.devices = true
	return r

func _deck() -> void:
	var ground := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = BoxShape3D.new()
	hull.shape.size = Vector3(48,1,48)
	ground.add_child(hull)
	ground.position.y = 59.5
	root.add_child(ground)
	await physics_frame
	await physics_frame

func _pose(f, at: Vector3, yaw := 0.0) -> void:
	f.body.reset(at)
	f.body.yaw = yaw
	f.body.pitch = -.66
	f.body.cooldown = 0
	f.body.swap = 0
	f.body.update_camera()

func _shot(f, enemy, gun: int) -> void:
	room.tick += 100
	f.body.equip_fixed(gun,false)
	_pose(f,HERE)
	f.view_tick = room.tick
	enemy.history.record(room.tick,enemy.body.position,false)
	room._fire(f,[f,enemy])

func _cases() -> void:
	for mode in Rules.presets():
		var offered := Catalog.available(Rules.preset(mode))
		check(offered.has(WALL) == (mode == Rules.SURVIVAL), "only survival or configured rooms")
	check(not Catalog.available({},true).has(WALL),"offline range stays separate")
	for id in Layout.DATA:
		check(not Layout.mask(id) & LAYER,"separate maps")
	check(not LAYER & 1 and not LAYER & (1 << 12),"separate quick matches and range")
	for team in [true,false]:
		for free in [true,false]:
			var r := _rules(team,free)
			check(Rules.valid(r) and Catalog.available(r).has(WALL),"custom room and training")

func _ballistics() -> void:
	begin(_rules())
	var a := room.fighters[1]
	var b := room.fighters[2]
	var kit := room.devices
	var field := kit.field
	var mask := 1 | LAYER
	check(room._shot_ray.collision_mask == mask and a.body.collision_mask == mask and b.body.collision_mask == mask, "Dust bit and custom bit")
	check(field._spawns.size() == Field.Bases.POINTS[0].size()+Field.Bases.POINTS[1].size(),"team landing lists")
	check(_send(a, Net.BUY,WALL) and a.body.credits == 275,"price")
	check(not _send(a,Net.BUY,Gear.MINE),"no mines in PvP")
	_pose(a,HERE)
	_pose(b,HERE+Vector3.RIGHT*Field.OFFSET)
	var edge := Net.request(Net.USE,a.life,kit.slots[a.slot].serial,WALL)
	check(not kit.accept(a,edge) and kit.slots[a.slot].kind == WALL and not field.active(),"ally or enemy in way, keep item")
	_pose(b,HERE+Vector3.RIGHT*3)
	a.body.velocity.y = 5
	check(not kit.accept(a,edge),"mid-jump")
	a.body.velocity = Vector3.ZERO
	deliveries.clear()
	check(kit.accept(a,edge) and not kit.accept(a,edge),"one server-authoritative wall")
	check(kit.slots[a.slot].kind == 0 and field.count() == 1,"spent once")
	var seen := {}
	for msg in deliveries:
		if msg[1].op == Net.EVENT:
			seen[msg[0]] = msg[1].records[0]
	check(seen.size() == 2 and seen[1] == seen[2] and seen[1].owner == -1,"anonymous cover for both sides")
	await physics_frame
	var from := HERE + Vector3.UP*.55
	var query := PhysicsRayQueryParameters3D.create(from, from+Vector3.RIGHT*2,1)
	check(room._space.intersect_ray(query).is_empty(),"quick and team matches pass through")
	query.collision_mask = mask
	var hit := room._space.intersect_ray(query)
	check(not hit.is_empty(),"room collision")
	_pose(b,HERE+Vector3.RIGHT*.70)
	_shot(a,b,Guns.PISTOL)
	check(b.body.hp < 100 and field.snapshot()[0].vel.y == 180,"nearer fighter takes the shot")
	_pose(b,HERE+Vector3.RIGHT*2)
	_shot(a,b,Guns.PISTOL)
	check(b.body.hp == 100 and field.snapshot()[0].vel.y == 171,"pistol reaches cover only")
	_shot(a,b,Guns.BOLT)
	check(field.snapshot()[0].vel.y == 171, "bolt still travelling")
	_step(5)
	check(field.snapshot()[0].vel.y == 91 and b.body.hp == 100, "cover catches bolt exactly once")
	check(kit.hit(hit,90) and field.snapshot()[0].vel.y == 1,"other projectiles share HP")
	_shot(a,b,2)
	check(not field.active() and b.body.hp == 100,"the entire volley is blocked")
	check(not kit.hit(hit,20) and room._space.intersect_ray(query).is_empty(),"no stale obstacle")
	_shot(a,b,2)
	check(b.body.hp < 100,"open line on next volley")

func _rotation() -> void:
	begin(_rules(false,true))
	var a := room.fighters[1]
	var b := room.fighters[2]
	var kit := room.devices
	var field := kit.field
	check(a.team == -1 and field._spawns.size() == Field.Solo.POINTS.size(),"FFA points")
	check(_send(a,Net.BUY,WALL) and not a.body.credits,"free practice")
	for i in 8:
		var yaw := i*TAU/8
		var dir := Vector3(cos(yaw),0,sin(yaw))
		_pose(a,HERE,yaw)
		_pose(b,HERE+dir*5)
		check(_send(a,Net.USE,WALL) and kit.slots[a.slot].kind == WALL,"practice retains the tool")
		await physics_frame
		var row := field.snapshot()[0]
		check(row.pos.distance_to(HERE+dir*Field.OFFSET)<.01,"rotated footprint")
		a.body.cooldown = 0
		room.tick += 30
		check(not _send(a,Net.USE,WALL) and field.count() == 1,"one cover per owner")
		# A bot following a straight route must walk around the cover using
		# normal movement, without a jump, map rebuild, or teleport.
		for approach in 32:
			var side := dir.rotated(Vector3.UP,TAU*approach/32)
			_pose(b,row.pos+side*3)
			var target: Vector3 = row.pos - side*3
			var passed := false
			for j in 215:
				var cmd := Match.Command.new()
				var to := target - b.body.position
				b.body.yaw = atan2(to.z,to.x)
				cmd.move = Vector2.RIGHT
				field.steer(b.body,cmd)
				b.body.run_tick(cmd,DT,room._sound)
				if b.body.position.distance_to(target) < .28:
					passed = true
					break
			check(passed,"bot bypass angle %d, approach %d, at %s" % [i,approach,b.body.position])
		field.forget(a.slot)
		check(a.body.collision_mask == (1 | LAYER) and room._shot_ray.collision_mask == (1 | LAYER),"turn preserves mask")
	check(_send(a,Net.USE,WALL),"replace after removal")
	room._lobby()
	check(room._shot_ray.collision_mask == 1 and not room._cover_hit.is_valid() and not field.active(),"restore full layer immediately")
	for arena in [Layout.LAB,Layout.LONG,Layout.FACTORY,Layout.FULL]:
		var r := _rules()
		Rules.set_arena(r,arena)
		begin(r)
		check(room._shot_ray.collision_mask == (Layout.mask(arena)|LAYER),"custom mask")
		check(room.fighters[1].body.collision_mask == room._shot_ray.collision_mask,"movement and fire")
		room._lobby()
		check(room._shot_ray.collision_mask == 1,"map transition")
	begin(Rules.preset(Rules.SURVIVAL))
	check(room.devices.field._spawns.size() == Field.Lab.SPAWNS.size()+Field.Lab.DEFENDERS.size()+12,"backup positions and every entrance")
	check(room.variant._ray.collision_mask == (Layout.mask(Layout.LAB)|LAYER),"aid path checks cover")
	room._lobby()
	begin(Rules.defaults())
	check(room.devices == null and not (room.fighters[1].body.collision_mask & LAYER) and room._shot_ray.collision_mask == 1,"subsequent ordinary match")

func _run() -> void:
	_cases()
	room.device_packet.connect(func(id,data): deliveries.append([id,Net.unpack(data)]))
	await _deck()
	await _ballistics()
	await _rotation()
	if not failed:
		print("PASS room_barrier ",checks," purchases, teams, masks, shots and bypass")
	quit(int(failed))
