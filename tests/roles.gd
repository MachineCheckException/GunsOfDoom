extends "res://tests/short_modes.gd"
const RolesFrame = preload("res://logic/net_frame.gd")

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	super._initialize()

func _later(ticks: int) -> void:
	for i in ticks:
		room.tick += 1
		room.step(DT)
		if room.phase == Rules.RESULTS:
			break

func _network() -> Dictionary:
	var record := Packet.state(Packet.packets(room.state())[0], room.host)
	check(not record.is_empty(), "role state")
	if record.is_empty():
		return {}
	if room.phase == Rules.LIVE:
		var frame := RolesFrame.encode(room.tick, room.fighters.values(), room.scores)
		var roster := RolesFrame.players(frame, true, false, Rules.group_mask(room.rules))
		check(roster.size() == room.fighters.size(), "role inventory frame")
		for remote: Dictionary in roster:
			var f = room.variant.by_slot(remote.slot)
			check(f.body.hp == remote.hp and Rules.by_slot(record, remote.slot).team == f.team, "role team, health")
	return record

func _again() -> void:
	for peer in room.members:
		if room.members[peer].id != room.host:
			room.act(peer, "again", {})
	check(room.act(1, "again", {}).is_empty(), "rematch")
	room.tick = room.start_tick
	room.step(DT)
	check(room.phase == Rules.LIVE, "rematch start")

func _infection() -> void:
	begin(Rules.preset(Rules.INFECTION), 4)
	await physics_frame
	await physics_frame
	var turns := {}
	for i in 4:
		if i:
			_again()
		var v = room.variant
		var first = v.by_slot(v.alpha)
		check(not turns.has(first.id), "new initial role")
		turns[first.id] = true
		check(first.body.hp == 200 and first.body.weapon == Guns.BLADE and first.body.owned_mask == Guns.BLADE_MASK, "alpha kit")
		check(is_equal_approx(first.body.movement_scale * 1.08, 1.15), "15 percent")
		var human = v.by_slot((v.alpha + 1) % 4)
		check(human.team == 0 and human.body.weapon == 1 and human.body.has_weapon(Guns.PISTOL), "PULSE and DART")
		check(v.frozen(first) and not v.frozen(human) and not v.vulnerable(first), "safe start")
		_network()
		room.tick = room.start_tick + 8 * 70 - 1
		room.step(DT)
		check(v.frozen(first), "full scatter interval")
		_later(1)
		check(not v.frozen(first) and v.vulnerable(human), "released")
		if i == 0:
			room.tick = room.start_tick + 180 * 70
			room.step(DT)
			check(_network().winner == 0, "human clock victory")
			continue
		room._die(human, null if i == 1 else first)
		check(human.team == 1 and human.respawn == 2.0 and room.scores == [2, 2], "delayed conversion")
		_later(139)
		check(human.body.hp == 0, "not early")
		_later(1)
		check(human.body.hp == 125 and human.body.weapon == Guns.BLADE, "runner respawn")
		for f in room.fighters.values():
			if f.team == 0:
				check(not room.layout.exposed(room._space, f.body.eye(), human.body.position), "hidden conversion")
				room._die(f, first)
		_later(1)
		check(_network().winner == 1, "instant last survivor")
	_again()
	var alpha = room.variant.by_slot(room.variant.alpha)
	var token := room.suspend(alpha.id, 100)
	room.expire_reservations(100 + Match.RETURN_MS - 1)
	check(room.variant.status.star == alpha.slot and room.fighters.has(token), "reservation")
	room.expire_reservations(100 + Match.RETURN_MS)
	check(room.variant.status.star != alpha.slot and room.scores == [2, 1], "reassign after expiry")
	_network()
	begin(Rules.preset(Rules.INFECTED_BOTS), 1)
	check(room.fighters.size() == 6 and room.scores == [5, 1], "practice team")
	_later(620)
	_network()

func _heavy() -> void:
	for count in [3, 5, 8]:
		begin(Rules.preset(Rules.JUGGER), count)
		var v = room.variant
		var owner = v.by_slot(v.status.star)
		var hunter = v.by_slot((owner.slot + 1) % count)
		var other = v.by_slot((owner.slot + 2) % count)
		check(owner.body.hp == mini(600, 300 + 75 * (count - 3)) and owner.body.weapon == Guns.RIVET, "health per hunter")
		check(not owner.body.has_weapon(Guns.PISTOL) and hunter.body.weapon == 1, "heavy kit")
		_network()
		_later(349)
		check(v.status.points[owner.slot] == 0, "not early")
		_later(1)
		check(v.status.points[owner.slot] == 1, "five whole seconds")
		var pos: Vector3 = hunter.body.position
		room._apply_hit(hunter, owner, 700, 0, pos)
		room._apply_hit(other, owner, 700, 0, pos)
		check(v.status.star == hunter.slot and v.frozen(hunter) and not owner.body.has_weapon(Guns.RIVET), "single handoff")
		_later(105)
		check(not v.frozen(hunter) and hunter.body.weapon == Guns.RIVET and hunter.body.position != pos, "new position after pause")
		_network()
		room._spawn(owner)
		check(owner.body.hp == 100 and not owner.body.has_weapon(Guns.RIVET) and owner.team == 0, "no stale suit")
		v.struck(owner, hunter, 38)
		v.struck(other, hunter, 38)
		room._die(hunter, null)
		check(v.status.star == other.slot, "tie chooses less tenure")
		_later(105)
		var reserved := room.suspend(other.id, 100)
		_later(350)
		check(v.status.points[other.slot] == 0 and v.status.star == other.slot, "no AFK points")
		check(room.reclaim(reserved, 105, 900), "owner reclaimed")
		v.struck(owner, other, 11)
		room.depart(105)
		check(v.status.star == owner.slot and not v.status.points.has(other.slot), "exit chooses damage")
		_later(105)
		v.status.points[owner.slot] = 11
		_later(350)
		check(room.phase == Rules.RESULTS and _network().winner == owner.slot, "hold to 12")
	begin(Rules.preset(Rules.HEAVY_BOTS), 1)
	_later(500)
	_network()
	check(room.fighters.size() == 4, "practice jagger")
	begin(Rules.preset(Rules.JUGGER), 3)
	room.variant.status.points[2] = 8
	room.tick = room.start_tick + 300 * 70
	room.step(DT)
	check(room.phase == Rules.RESULTS and _network().winner == 2, "time uses score")

func _run() -> void:
	room._rng.seed = 464
	await _infection()
	_heavy()
	if not failed:
		print("PASS roles checks=", checks, " slot rotation, conversion, timing, respawn, return, AI")
	quit(int(failed))
