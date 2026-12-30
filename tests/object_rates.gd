extends "res://tests/full_rooms.gd"
## The clients and transports are real. The server arranges a clean test
## deck, a synchronized launch and a timed end instead of waiting a whole game.
const Net = Server.Wire
const Gear = Rates.Gear
const Device = Rates.Device
const Ping = Link.Ping
const Trade = preload("res://logic/weapon_trade.gd")
const HZ := int(Net.HZ)
const LOCAL := "127.0.0.1"
const BURST := 12 * HZ
const DECK := 60.005
var room := host.party
var slots := {}
var syncs := {}
var peak := {}
var readings := {}
var offer := 0

func _wait(ticks: int) -> void:
	for _t in ticks:
		await physics_frame

func _device(message: Dictionary, p: Player) -> void:
	if message.op == Device.SLOT:
		slots[p] = message
	if message.op == Device.SYNC:
		syncs[p] = message.records.size()

func _enter() -> void:
	for index in 20:
		var p := Player.new()
		clients.append(p)
		root.add_child(p)
		p.device_received.connect(_device.bind(p))
		p.room_updated.connect(func(state):
			if p.rates:
				p.rates.room(state))
		_check(p.join_friends(LOCAL, port, Rates.nick(index)) == OK, "join")
		if not index:
			await _until(func(): return not p.room_state.is_empty(), 140, "host")
			var r := Rules.defaults()
			r.bots = false
			r.cash = 1000
			r.size = 10
			r.single_primary = true
			r.devices = true
			_check(p.room_action("config", r), "config")
			await _until(func(): return p.room_state.rules == r, 120, "host configured")
	await _until(func(): return clients.all(func(p):
		return p.room_state.get("players", []).size() == clients.size()), 200, "all clients")

func _start() -> void:
	var first := clients[0]
	slots.clear()
	syncs.clear()
	for p in clients.slice(1):
		_check(p.room_action("ready", {"ready":true}), "ready")
	await _until(func(): return first.room_state.can_start, 150, "start enabled")
	_check(first.room_action("start"), "start")
	await _until(func(): return clients.all(func(p):
		return p._slot >= 0 and p._life > 0 and p.room_state.phase == Rules.LIVE), 380, "first snapshot")
	await _wait(8)

func _place(p: Player, at: Vector3) -> void:
	var f = room.fighters[p._peer.get_unique_id()]
	for actor: Net.Runner in [p.body, f.body]:
		actor.reset(at)
		actor.yaw = PI
		actor.pitch = -.66
		actor.update_camera()

func _watch() -> void:
	peak.clear()
	for p in clients:
		p.start_seq = p._seq
		p.rates = Rates.new()
		p.payload = 0

func _sample() -> void:
	var kit = room.devices
	var current := {"GROUND":room.ground.items.size(), "FLIGHT":kit.flight.count(),
			"MEDKIT":kit._healing.size(), "FIXED":kit.field.count()}
	for row in kit.flight.snapshot() + kit.field.snapshot(0):
		var label: String = Rates.KINDS[row.kind]
		current[label] = current.get(label, 0) + 1
	for label in current:
		peak[label] = maxi(peak.get(label, 0), current[label])

func _record(label: String, p: Player, tick: int, started: int) -> void:
	var elapsed := Time.get_ticks_msec() - started
	var report := p.rates.report(room.tick - tick, elapsed)
	report["elapsed_ms"] = elapsed
	report["peak"] = peak.duplicate()
	report["ticks"] = room.tick - tick
	report["clients"] = clients.size()
	readings[label] = report
	for other in clients:
		_check(other.reason.is_empty() and other.rates.error.is_empty() and other.peak <= Net.PACKET_LIMIT,
				"wire limits " + label)
		_check(other.rates.total.bytes == other.payload, "account for each packet")

func _send(p: Player, label: String, data: PackedByteArray) -> void:
	_check(p.send_room_packet(data), label)
	p.rates.send(label, data.size())

func _action(p: Player, label: String, args := {}) -> void:
	var before := p._meter.outgoing
	_check(p.room_action(label, args), label)
	p.rates.send("ACTION." + label.to_upper(), p._meter.outgoing - before)

func _equip(p: Player, kind: int) -> void:
	_send(p, "DEVICE.BUY", Device.request(Device.BUY, p._life, slots[p].serial, kind))
	await _until(func(): return slots[p].kind == kind, 70, "device acquired")
	_send(p, "DEVICE.USE", Device.request(Device.USE, p._life, slots[p].serial, kind))
	await _until(func(): return slots[p].kind == 0, 70, "device used")

func _resume(p: Player) -> void:
	var member := p._member
	var before := p.return_packet()
	var nick := p._nickname
	p.leave(false)
	await _until(func(): return Rules.player(clients[0].room_state, member).get("away", false), 80, "reserve")
	syncs.erase(p)
	_check(p.resume_friends(LOCAL, port, nick, before) == OK, "resume")
	p.rates.send("RESUME", before.size())
	await _until(func(): return syncs.has(p) and p._life, 115, "full active sync")
	_check(p._member == member and syncs.get(p, 0) >= 58, "resume exact seat and active objects")

func _launch(target: Player) -> void:
	var kit = room.devices
	var point := Vector3(0, DECK + 1, 5)
	_place(target, point - Vector3.UP)
	room.fighters[target._peer.get_unique_id()].body.take_hit(70)
	# One hit, 57 high shots and six distinct objects on the deck. Owners
	# are actual seats and each stays within the four-object limit.
	var kinds := [Gear.SMOKE, Gear.FIRE, Gear.FRAG, Gear.FLASH, Gear.HAMMER, Gear.KNIFE]
	var x := [-11, 11, -6, 6, -3, 3]
	for i in Gear.CAP:
		var owner := clients[i % clients.size()]
		var kind := Gear.BOLT
		var pos := Vector3(-20, 92, i * .1)
		var dir := Vector3.RIGHT
		if not i:
			pos = point + Vector3.FORWARD * 2
			dir = Vector3.BACK
		elif i <= kinds.size():
			kind = kinds[i-1]
			pos = Vector3(x[i-1], DECK + 1.5, -3)
			dir = Vector3.DOWN
		_check(kit.flight.launch(kind, owner._slot, pos, dir, owner._team) > 0, "launch")
	_check(not kit.flight.can_launch(Gear.FRAG, target._slot), "cap enforced")

func _exchange(owner: Player, ally: Player) -> void:
	var base := Trade.Bases.feet(owner._team, 0)
	_place(owner, base)
	_place(ally, base + Vector3.RIGHT * .5)
	ally.trade_received.connect(func(terms):
		if terms.get("target", false):
			offer = terms.id)
	await _wait(5)
	_send(owner, "TRADE.OFFER", Trade.offer(owner._life, ally._slot, 1, ally._life, 0))
	await _until(func(): return offer > 0, 80, "private trade terms")
	_send(ally, "TRADE.ACCEPT", Trade.answer(ally._life, offer))
	await _until(func(): return not owner.body.has_weapon(1) and ally.body.has_weapon(1), 80, "exchange")

func _burst() -> void:
	var owner := clients[0]
	var ally: Player
	var foe: Player
	for p in clients.slice(1):
		if p._team == owner._team:
			ally = p
		else:
			foe = p
	var observer: Player
	for p in clients:
		if p not in [owner, ally, foe] and p._team != clients[4]._team:
			observer = p
			break
	_place(observer, Vector3(6, DECK, -1))
	_place(owner, Vector3(-14, DECK, 10))
	await _wait(8)
	_watch()
	var start := room.tick
	var wall := Time.get_ticks_msec()
	await _equip(owner, Gear.BARRIER)
	_check(room.devices.field.count() == 1, "one standing barrier")
	for i in Link.FloorGear.LIMIT:
		_check(room.ground.place(1, 20, Vector3(-14 + i, DECK + .1, 10), room.tick), "supply")
	_send(owner, "MARK", Ping.request(owner._life, Ping.Mark.Kind.HELP))
	_launch(foe)
	_sample()
	await _wait(5)
	_check(ally.rates.rx.has("MARK") and not foe.rates.rx.has("MARK"), "private team ping")
	_check(owner.rates.rx.has("GROUND"), "floor visible")
	_send(owner, "TAKE", Link.FloorGear.request(owner._life, room.ground.items.keys()[0], 0))
	await _resume(ally)
	await _until(func(): return owner.body.has_weapon(1), 70, "collected supply")
	await _exchange(owner, ally)
	while room.tick < start + BURST:
		_sample()
		await physics_frame
	_record("burst", owner, start, wall)
	_record("rejoined", ally, start, wall)
	readings.rejoined["sync_objects"] = syncs.get(ally, 0)
	_record("flashed", observer, start, wall)
	_check(observer.rates.rx.has("DEVICE.BLIND") and not owner.rates.rx.has("DEVICE.BLIND"), "flash recipient")
	_check(owner.rates.rx.has("TRADE") and ally.rates.rx.has("TRADE") and owner.rates.rx.TRADE.bytes == 25
			and ally.rates.rx.TRADE.bytes == 25 and not foe.rates.rx.has("TRADE"), "private terms")
	_check(owner.rates.rx.has("GROUND") and owner.rates.rx.GROUND.number == 2 and owner.rates.rx.has("EQUIPPED"), "ground revision only")
	_check(not owner.rates.rx.has("DEVICE_PART") and ally.rates.rx.has("DEVICE_PART")
			and ally.rates.rx.DEVICE_PART.number == 2, "targeted sync")
	if ally.rates.rx.has("DEVICE_PART"):
		var sent: int = readings.rejoined.sync_objects * Device.ROW + 8 + 2 * Device.Frame.PART_HEADER
		_check(ally.rates.rx.DEVICE_PART.bytes == sent, "active object sync accounting")
	_check(owner.rates.decoded.has("HURT") and owner.rates.decoded.has("FRAG") and owner.rates.decoded.has("INCOME"), "hit, kill, income")
	for key in ["BOLT", "SMOKE", "FIRE", "FRAG", "FLASH", "HAMMER", "KNIFE"]:
		_check(peak[key] > 0 and owner.rates.device_events.has(key + ".SPAWN"), "lifecycle " + key)
	_check(peak.FLIGHT == Gear.CAP and peak.GROUND == Link.FloorGear.LIMIT, "active peaks")
	_check(owner.rates.device_events.has("SMOKE.CLEAR") and owner.rates.device_events.has("FIRE.CLEAR"), "field expiry")

func _finish() -> void:
	room._finish(Rules.TIME, 0)
	room.changed.emit()
	await _until(func(): return clients.all(func(p): return p.room_state.phase == Rules.RESULTS), 90, "results")

func _switch(rules: Dictionary) -> void:
	var leader := clients[0]
	_check(leader.room_action("lobby"), "return")
	await _until(func(): return clients.all(func(p): return p.room_state.phase == Rules.LOBBY), 90, "lobby")
	_check(leader.room_action("config", rules), "next config")
	await _until(func(): return clients.all(func(p): return p.room_state.rules == rules), 120, "configuration")
	await _start()

func _ballot() -> void:
	await _finish()
	while clients.size() > 4:
		var p: Player = clients.pop_back()
		p.leave()
	await _until(func(): return room.members.size() == 4, 120, "departures")
	var r := Rules.defaults()
	r.bots = false
	r.size = 2
	r.series = 2
	await _switch(r)
	_watch()
	var tick := room.tick
	var wall := Time.get_ticks_msec()
	await _wait(HZ)
	_check(clients[0].rates.decoded.has("FRAME") and not clients[0].rates.decoded.has("SERIES"), "live motion without voting")
	await _finish()
	var leader := clients[0]
	_action(leader, "poll")
	await _until(func(): return clients.all(func(p): return p.room_state.has("poll")), 100, "poll")
	for i in clients.size():
		_action(clients[i], "vote", {"arena":leader.room_state.poll.arenas[i % 3]})
	await _until(func(): return leader.room_state.poll.ballots.size() == clients.size(), 90, "all votes")
	_record("ballot", leader, tick, wall)
	_check(leader.rates.votes and leader.rates.decoded.has("SERIES"), "votes only in tables")
	await _until(func(): return not leader.room_state.has("poll"), 17 * HZ, "voting ended")

func _escort() -> void:
	await _switch(Rules.preset(Rules.PAYLOAD))
	var cart = room.variant
	var escort: Player = clients.filter(func(p): return p._team == cart.attack)[0]
	# One stationary escort remains inside the radius for the next 3.6 m.
	_place(escort, cart._at(cart._distance(cart.attack) + 1.5) + Vector3.UP * .005)
	var before: int = cart.status.progress
	_watch()
	var tick := room.tick
	var wall := Time.get_ticks_msec()
	await _wait(2 * HZ)
	_record("escort", escort, tick, wall)
	readings.escort["delta_cm"] = cart.status.progress - before
	_check(readings.escort.delta_cm >= 350 and escort.rates.marks == 2, "moving payload markers")
	var updates := int(readings.escort.records.get("OBJECTIVE", {}).get("n", 0))
	_check(updates >= 9 and updates <= 13, "payload objective update cadence")
	await _finish()

func _cooperative() -> void:
	await _switch(Rules.preset(Rules.SURVIVAL))
	var a := clients[0]
	var b := clients[1]
	_place(a, Vector3(-6.35, .005, 0))
	await _wait(8)
	_watch()
	var tick := room.tick
	var wall := Time.get_ticks_msec()
	await _equip(a, Gear.MINE)
	room.fighters[b._peer.get_unique_id()].body.take_hit(60)
	await _equip(b, Gear.MEDKIT)
	while room.tick < tick + 4 * HZ:
		_sample()
		await physics_frame
	_record("support", a, tick, wall)
	_record("medkit", b, tick, wall)
	_check(peak.MINE == 1 and peak.MEDKIT == 1 and b.body.hp == 75, "mine and medkit")
	_check(a.rates.decoded.has("OBJECTIVE") and a.rates.device_events.has("MINE.FIELD"), "objective traffic")

func _run() -> void:
	port = 32972
	var deck := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = Vector3(48, 1, 48)
	deck.add_child(collider)
	deck.position.y = DECK - .505
	root.add_child(deck)
	_check(host.listen(LOCAL, port) == OK, "bind")
	if not failed:
		await _enter()
	if not failed:
		await _start()
	if not failed:
		await _burst()
	if not failed:
		await _ballot()
	if not failed:
		await _escort()
	if not failed:
		await _cooperative()
	for p in clients:
		p.leave()
	await _wait(45)
	_check(room.members.is_empty() and room.fighters.is_empty(), "all gone")
	if not failed:
		print("OBJECT_RESULT ", JSON.stringify(readings))
		print("PASS object rates, flight, persistent equipment, reconnect, floor, marks, votes, counters")
	quit(int(failed))
