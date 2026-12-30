extends "res://tests/protocol.gd"
## Codec stress, independent of how many clients the current host can run.
## Fragments count as transmitted application messages. Nested records do not.
const Rates = preload("res://tests/wire_rates.gd")
const Devices = Rates.Device
const Gear = Rates.Gear
const Combat = Rates.Combat
const Room = Rates.Room
const Series = preload("res://logic/series_wire.gd")
const Objective = preload("res://logic/objective_wire.gd")
const Tournament = preload("res://logic/tournament_wire.gd")
const Trade = preload("res://logic/weapon_trade.gd")
const Ground = preload("res://logic/floor_gear.gd")
var measured := {}
var single := {}
var batches: Array[int] = []

func _size(label: String, data: PackedByteArray) -> void:
	_check(data.size() > 0 and data.size() <= Wire.PACKET_LIMIT, label + " packet limit")
	single[label] = data.size()

func _parts_used(label: String, parts: Array[PackedByteArray], logical: int) -> void:
	var sizes: Array[int] = []
	var total := 0
	for part in parts:
		_check(not part.is_empty() and part.size() <= Wire.PACKET_LIMIT, label + " part limit")
		sizes.append(part.size())
		total += part.size()
	measured[label] = {"logical":logical, "parts":sizes, "transmitted":total}
	_check(total == logical + (parts.size() * Frame.PART_HEADER if parts.size() > 1 else 0),
			label + " envelope accounting")

func _split(label: String, data: PackedByteArray, count: int, kind := Wire.Kind.PART) -> void:
	var parts := Frame.packets(data, kind)
	_parts_used(label, parts, data.size())
	var whole := parts[0]
	if parts.size() > 1:
		var assembly := Frame.Assembly.new()
		parts.reverse()
		for i in parts.size():
			whole = assembly.accept(parts[i], -1, kind)
			_check(whole.is_empty() == (i < parts.size()-1), "atomic " + label)
			_check(assembly.accept(parts[i], -1, kind).is_empty(), "duplicate " + label)
	_check(whole == data, "assembled " + label)
	var rows := Frame.players(whole, true) if data[0] == Wire.Kind.FRAME else Wire.players(whole, true)
	_check(rows.size() == count, label + " decoded players")

func _movement() -> void:
	var room := host.teams
	room.claim(17, 0)
	var players := room.fighters.values()
	var scores: Array[int] = [32000, 1]
	for f: Server.Fighter in players:
		f.bot = false
		f.body.reset_inventory()
		f.body.position = Vector3(3,5,7)
		f.body.velocity = Vector3.ZERO
		f.body.hp = 100
		f.respawn = 0
	var first: Server.Fighter = players[0]
	first.body.velocity = Vector3(1,2,3)
	var exact := Frame.encode(81, players.slice(0,40), scores)
	_check(exact.size() == Wire.PACKET_LIMIT, "a real 1180-byte frame")
	_split("frame_at_limit", exact, 40)
	first.body.reload_ticks = 1
	var larger := Frame.encode(82, players.slice(0,40), scores)
	_check(larger.size() == Wire.PACKET_LIMIT + 1, "first split byte")
	_split("frame_over_limit", larger, 40)
	for f: Server.Fighter in players:
		f.life = 0xffffffff
		f.ack = 0xffffffff
		f.kills = 65535
		f.deaths = 65535
		f.body.reset_inventory(true)
		f.body.weapon = Guns.RIVET
		f.body.hp = Wire.MAX_HP
		f.body.armor = Guns.MAX_SHIELD
		f.body.credits = Guns.MAX_CREDITS
		f.body.reload_ticks = 245
		f.body.velocity = Vector3(8,9,10)
	var compact := Frame.encode(83, players, scores)
	_check(compact[0] == Wire.Kind.FRAME, "extended compact")
	_split("frame_full_inventory", compact, 60)
	_split("repair_full_inventory", compact, 60, Wire.Kind.REPAIR)
	first.body.position.x = 128.25
	var fallback := Frame.encode(84, players, scores)
	_check(fallback[0] == Wire.Kind.STATE and fallback.size() == Wire.TEAM_STATE_BYTES, "full precision")
	_split("full_precision", fallback, 60)
	var history := InputWindow.new()
	var raw: Array[PackedByteArray] = []
	first.body.weapon = Guns.TWIN
	for i in InputWindow.WINDOW:
		var cmd := Command.new()
		cmd.move.x = .1 * i
		cmd.aim = true
		cmd.peek = true
		first.body.yaw = .2 * i
		history.push(cmd, first.body, 70+i, true)
		if i < Wire.MAX_REDUNDANCY:
			raw.append(Wire.input_frame(cmd, first.body, 70+i, true))
	var packed := history.encode(7, 6)
	_check(packed.size() == InputWindow.MAX_BYTES and InputWindow.new().unpack(packed, 75, true) == 6,
			"six unequal commands with extended gun and lean")
	_size("BATCH", packed)
	_size("INPUT", Wire.inputs(7, 3, raw))
	room.release(17)

func _roster() -> void:
	var lobby := host.party
	lobby.tick = 88
	_check(lobby.admit(1, Rates.nick(0)) == 1, "owner")
	var r := Room.Rules.defaults()
	r.size = 30
	r.bots = false
	_check(lobby.act(1, "config", r).is_empty(), "rules")
	var queue := {}
	for i in 60:
		if i:
			_check(lobby.admit(i+1, Rates.nick(i)) == i+1, "join")
		if i < Room.MAX_REQUESTS:
			queue[i] = {"id":i+1, "name":Rates.nick(i)}
	var applications := Room.request_list(queue)
	_size("REQUESTS", applications)
	_check(Room.requests(applications).size() == Room.MAX_REQUESTS, "all applications")
	var state := lobby.state()
	state.hint = "Я".repeat(Room.MAX_TEXT / 2)
	var parts := Room.packets(state)
	var assembly := Frame.Assembly.new()
	var packet := PackedByteArray()
	for part in parts:
		packet = assembly.accept(part, -1, Room.Kind.PIECE, Room.Kind.ROOM)
	var decoded := Room.state(packet, 60)
	_check(decoded.get("players", []).size() == 60, "full table")
	_check(packet.size() == Room.HEADER + 60 * (Room.ROW + Room.MAX_NICK_BYTES) + Room.MAX_TEXT,
			"maximum name and hint encoding")
	_parts_used("names_60_and_hint", parts, packet.size())
	for i in 60:
		lobby.depart(i+1)

func _extensions() -> void:
	# Individual codec bounds. A production card need not permit their
	# simultaneous use (e.g. a 60-player arena has no alternate map vote).
	var score := {"played":5,"red":2,"yellow":1,"changed":false,"finished":false,"wins":{}}
	var ballot := {"seconds":15,"arenas":[0,1,2],"votes":[20,20,20],"ballots":{}}
	var objective := {"points":{}, "revives":{}, "marks":[]}
	for i in Wire.TEAM_SLOTS:
		score.wins[i+1] = i%4
		ballot.ballots[i+1] = i%3
		objective.points[i] = 65535
		objective.revives[i] = 65535
	for i in Objective.LABELS.size():
		objective[Objective.LABELS[i]] = "a".repeat(Objective.TEXT[i])
	for i in Objective.SPOTS:
		objective.marks.append(Vector3(i, 0, 0))
	var series := Series.pack({"series":score, "poll":ballot})
	_check(series.size() == Series.MAX_BYTES and Series.unpack(series).poll == ballot, "full ballot and series")
	_size("SERIES_BLOCK", series)
	var goal := Objective.pack({"objective":objective})
	_check(Objective.unpack(goal).objective.marks == objective.marks, "six objective markers")
	_size("OBJECTIVE_BLOCK", goal)
	var tree := Tournament.Bracket.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	_check(tree.draw(range(8), rng), "eight-person draw")
	for _i in 8:
		if tree.finished():
			break
		var slot: int = tree.active()[0]
		_check(tree.depart(slot, Rates.nick(slot)), "departed label")
	_check(tree.finished(), "completed bracket")
	var bracket := Tournament.pack({"bracket":tree.snapshot()})
	_check(Tournament.unpack(bracket).bracket == tree.snapshot(), "bracket labels")
	_size("BRACKET_BLOCK", bracket)

func _devices() -> void:
	var rows: Array[Dictionary] = []
	for i in Devices.LIMIT:
		var fixed := i >= Gear.CAP
		var kind := Gear.BARRIER if fixed else Gear.BOLT
		if i >= Gear.CAP + Wire.TEAM_SLOTS:
			kind = Gear.MINE
		rows.append({"op": Gear.FIELD if fixed else Gear.SPAWN, "id":i+1, "owner":-1 if fixed else i%60,
				"pos":Vector3(i, 0, 0), "vel":Vector3.ZERO, "kind":kind, "ticks":100})
	for n in [0, 37, 38, Gear.CAP, Devices.LIMIT]:
		var parts := Devices.sync_packets(rows.slice(0,n), n+1)
		_parts_used("device_%d" % n, parts, 3 + n * Devices.ROW + (5 if parts.size() > 1 else 0))
		var inbox := Devices.new()
		var decoded := {}
		parts.reverse()
		for part in parts:
			decoded = inbox.receive(part)
		_check(decoded.get("records") == rows.slice(0,n), "all active rows")
	_size("DEVICE.EVENT", Devices.event(rows[0]))
	_size("DEVICE.BLIND", Devices.flash(Gear.FLASH_LIMIT))
	_size("DEVICE.SLOT", Devices.inventory(1, 1, 0, Devices.HEALING, 140))
	_size("DEVICE.RECLAIM", Devices.knife_request(1, 1, 7))
	_size("DEVICE.USE", Devices.request(Devices.USE, 1, 1, Gear.FRAG))
	var floor_items := Ground.new()
	floor_items.enabled = true
	for i in Ground.LIMIT:
		floor_items.place(1, 30, Vector3(i,0,0), 1)
	_size("GROUND", floor_items.packet(10))
	_size("TAKE", Ground.request(1, 1, 0))

func _combat() -> void:
	var lives := PackedInt64Array()
	lives.resize(Wire.TEAM_SLOTS)
	lives.fill(3)
	var data := PackedByteArray()
	var volley := PackedByteArray()
	for weapon in range(1, Guns.WEAPON_COUNT+1):
		var ends := PackedVector3Array()
		ends.resize(Guns.projectile_count(weapon))
		ends.fill(Vector3.FORWARD * .5)
		var raw := Wire.shot(0, Vector3.ZERO, ends, weapon, 2)
		_check(Combat.valid(raw), "shot shape")
		_size("SHOT." + Guns.weapon_name(weapon), raw)
		if raw.size() > volley.size():
			volley = raw
	var packets: Array[PackedByteArray] = []
	for _i in 60:
		if not Combat.append(data, volley, 100, 5, lives):
			host._stamp(data)
			packets.append(data)
			data = PackedByteArray()
			_check(Combat.append(data, volley, 100, 5, lives), "next batch")
	host._stamp(data)
	packets.append(data)
	var inbox := Combat.new()
	var received: Array[PackedByteArray] = []
	var accept := func(raw): received.append(raw)
	inbox.observe([{"slot":0,"life":3}], 0, accept)
	for packet in packets:
		batches.append(packet.size())
		_check(packet.size() <= Wire.PACKET_LIMIT and inbox.receive(packet, 0, 5, 100, accept), "combat budget")
	_check(received.size() == 60, "all bundled volleys")
	for amount in [150, 151, Wire.MAX_HP + Guns.MAX_SHIELD]:
		var hurt := Wire.hurt(59, 0, amount, Vector3.ZERO)
		_size("HURT.%d" % amount, hurt)
		_check(Combat.valid(hurt) and Wire.hurt_amount(hurt) == amount, "wide hit")
	_size("FRAG", Wire.frag(100, 59, 0, 1, 0))
	_size("INCOME", Wire.income(Guns.Income.KILL, Guns.KILL_REWARD))

func _messages() -> void:
	_size("HELLO", Wire.hello(1))
	_size("WELCOME", Wire.welcome(59))
	_size("OPTIONS", Wire.options())
	_size("AIM", Wire.aim_option())
	_size("JOIN", Room.join(Rates.nick(0)))
	var proof := PackedByteArray()
	proof.resize(Room.PROOF_BYTES)
	_size("INVITATION", Room.invitation(Rates.nick(0), proof))
	_size("RESUME", Room.resume(60, 1, proof))
	_size("HOLD", Room.hold(1, true))
	_size("NOTICE", Room.notice("А".repeat(Room.MAX_TEXT / 2)))
	_size("BUY", Wire.buy(1, 2, 1))
	_size("RECEIPT", Wire.receipt(Wire.buy(1, 2, 1), true))
	_size("EQUIPPED", Wire.equipped(1, 2))
	_size("TRADE.OFFER", Trade.offer(1, 30, 2, 9, 0))
	_size("TRADE.ACCEPT", Trade.answer(9, 2))
	_size("TRADE.TERMS", Trade.terms({"life_a":1,"life_b":9,"id":1,"until":80,"slot_a":0,"slot_b":30,
			"give":2,"take":0,"rounds":30}, true))

func _run() -> void:
	_check(Wire.PACKET_LIMIT == 1180, "application budget changed")
	_movement()
	_roster()
	_extensions()
	_devices()
	_combat()
	_messages()
	if not failed:
		print("LIMIT_RESULT ", JSON.stringify({"protocol":Wire.REVISION, "friends":Room.VERSION,
				"limit":Wire.PACKET_LIMIT, "messages":single, "split":measured, "volleys_60":batches}))
		print("PASS packet limits, nested records, split boundaries and round trips")
	quit(int(failed))
