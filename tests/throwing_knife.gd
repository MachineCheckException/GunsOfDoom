extends "res://tests/room_barrier.gd"
## Only the owning server may resolve a claim. Exercise the commands, the
## normal life/slot checks and actual geometry, including a contested blade.
const K := Gear.KNIFE

func _claim(f, id: int) -> PackedByteArray:
	return Net.knife_request(f.life, room.devices.slots[f.slot].serial, id)

func _run() -> void:
	await _deck()
	for mode in Rules.presets():
		var list := Catalog.available(Rules.preset(mode))
		check(list.has(K) == list.has(Gear.SMOKE), "same gates as smoke")
	check(Catalog.available({}, true).has(K) and not Catalog.available({}).has(K), "range only by default")
	check(Net.knife_request(17, 2, 0).is_empty() and Net.knife_request(17, 2, 65536).is_empty(), "id bounds")
	var packet := Net.knife_request(17, 2, 65535)
	check(Net.action(packet, 17) == {"op":Net.RECLAIM,"serial":2,"kind":K,"id":65535}, "targeted claim")
	for i in packet.size():
		check(Net.action(packet.slice(0,i), 17).is_empty(), "claim truncated")
	packet[1] = Net.USE
	check(Net.action(packet, 17).is_empty(), "cannot add targets to a throw")
	packet[1] = Net.RECLAIM
	packet[8] = Gear.SMOKE
	check(Net.action(packet, 17).is_empty(), "no other item accepts a target")
	for free in [false, true]:
		for thief in [false, true]:
			await _contest(free, thief)
	_damage()
	_expiry()
	if not failed:
		print("PASS throwing knife ", checks, " checks, owner and rival races, life, geometry, damage and expiry")
	quit(int(failed))

func _contest(free: bool, thief: bool) -> void:
	begin(_rules(true,free))
	var f := room.fighters[1]
	var b := room.fighters[2]
	var server := room.devices
	_pose(f,HERE)
	_pose(b,HERE + Vector3.LEFT * 3)
	var before := f.body.credits
	check(_send(f, Net.BUY, K), "purchase")
	check(f.body.credits == before - (0 if free else Catalog.price(K)), "exact purchase")
	var command := Net.request(Net.USE, f.life, server.slots[f.slot].serial, K)
	check(server.accept(f, command) and not server.accept(f, command), "single spend")
	var id := server.flight.outstanding_knife(f.slot)
	check(id > 0 and not server.slots[f.slot].kind, "empty while in flight, even when free")
	check(not server.accept(f, _claim(f,id)), "no airborne pickup")
	_step(16)
	var rows := server.flight.snapshot()
	check(rows.size() == 1 and rows[0].op == Gear.FIELD and rows[0].id == id, "landing keeps id")
	if rows.is_empty():
		return
	var row: Dictionary = rows[0]
	check(row.vel == Vector3.ZERO and row.ticks > 0 and not server.flight.needs_targets(), "resting and no target collection")
	check(Net.unpack(Net.pack(rows)).records == rows, "rejoin sees pickup")
	check(not _send(f,Net.BUY,K), "must recover first")
	var at: Vector3 = row.pos
	check(not server.accept(b, _claim(b,id)), "cannot take from afar")
	_pose(f,at + Vector3(.65,.005,0))
	_pose(b,at + Vector3(-.65,.005,0))
	var cover := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = BoxShape3D.new()
	hull.shape.size = Vector3(.04,2.0,2.0)
	cover.add_child(hull)
	cover.position = at + Vector3(-.32,1,0)
	root.add_child(cover)
	await physics_frame
	await physics_frame
	check(not server.accept(b,_claim(b,id)), "wall blocks claim")
	cover.free()
	await physics_frame
	check(not server.accept(b,_claim(b,id + 1)), "cannot substitute a nearby knife")
	var winner := b if thief else f
	var other := f if thief else b
	var first := _claim(winner,id)
	var second := _claim(other,id)
	var old := first.duplicate()
	old.encode_u32(2,winner.life + 1)
	check(not server.accept(winner,old), "stale life")
	old = first.duplicate()
	old.encode_u16(6,0)
	check(not server.accept(winner,old), "stale serial")
	winner.body.hp = 0
	check(not server.accept(winner,first), "dead")
	winner.body.hp = 100
	check(server.accept(winner,first), "first claim in the same tick wins")
	check(not server.accept(other,second) and not server.accept(winner,first), "contested exactly once")
	check(server.slots[winner.slot].kind == K and not server.slots[other.slot].kind and not server.flight.active(), "single inventory")
	_step(30)
	winner.body.pitch = -1.5
	check(_send(winner,Net.USE,K), "new owner may throw")
	_step(15)
	var next := server.flight.outstanding_knife(winner.slot)
	check(next > 0 and next != id and not server.accept(other,second), "delayed edge cannot collect successor")
	check(_send(other,Net.BUY,Gear.SMOKE) and not server.accept(other,_claim(other,next)), "occupied slot")
	server.forget(winner)
	check(not server.flight.active(), "departure clears blade")

func _damage() -> void:
	for pitch in [-.12,0.0,-.27]:
		begin(_rules())
		var a := room.fighters[1]
		var b := room.fighters[2]
		_pose(a,HERE)
		_pose(b,HERE + Vector3.RIGHT*4)
		a.body.pitch = pitch
		check(_send(a,Net.BUY,K) and _send(a,Net.USE,K), "combat launch")
		_step(20)
		var expected := 25 if pitch == -.12 else (0 if pitch == 0 else 55)
		check(b.body.hp == expected, "hit zone hp %d expected %d" % [b.body.hp,expected])
		check(room.devices.flight.snapshot()[0].op == Gear.FIELD, "contact leaves knife")
		if expected == 0:
			check(b.cause_weapon == K and a.kills == 1 and room.scores[0] == 1, "normal kill and score")
		_step(40)
		check(b.body.hp == expected, "no repeated damage")

func _expiry() -> void:
	begin(_rules())
	var a := room.fighters[1]
	_pose(a,HERE)
	_pose(room.fighters[2],HERE + Vector3.LEFT*3)
	check(_send(a,Net.BUY,K) and _send(a,Net.USE,K), "expiry launch")
	_step(18)
	var record: Dictionary = room.devices.flight.snapshot()[0]
	_step(record.ticks-1)
	check(room.devices.flight.count() == 1, "last available tick")
	_step(1)
	check(not room.devices.flight.active() and not room.devices.slots[a.slot].kind, "timeout does not refund")
	check(_send(a,Net.BUY,K), "can pay again after timeout")
