extends SceneTree
## Deterministic fixtures shared by the short party rules. They go through
## the lobby and the same shot resolver as an ENet session.
const Match = preload("res://logic/party_match.gd")
const Packet = preload("res://logic/party_wire.gd")
const Rules = Packet.Rules
const Wire = Packet.Wire
const Guns = Wire.Ballistics
const DT := 1.0 / Wire.HZ
var room := Match.new()
var checks := 0
var failed := false
var events: Array[PackedByteArray] = []
var notices := []

func _initialize() -> void:
	root.add_child(room)
	room.private_hint.connect(func(p, t): notices.append([p, t]))
	room.outgoing.connect(func(data, _reliable): events.append(data))
	_run.call_deferred()

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL short modes: ", why)
		failed = true

func begin(r: Dictionary, count := 2) -> void:
	for p in room.members.keys():
		room.depart(p)
	room.admit(1, "Ведущий")
	check(room.act(1, "config", r).is_empty(), "rules")
	for p in range(2, count + 1):
		check(room.admit(p, "P%d" % p) > 0, "join")
		room.act(p, "ready", {"ready": true})
	check(room.act(1, "start", {}).is_empty(), "start")
	room.tick = room.start_tick
	room.step(DT)
	check(room.phase == Rules.LIVE, "live")
	notices.clear()
	events.clear()

func shoot(a: Match.Fighter, b: Match.Fighter, pitch: float, distance := 4.0) -> void:
	room.tick += 100
	a.view_tick = room.tick
	a.body.position = Vector3(0, 60, 0)
	a.body.yaw = 0.0
	a.body.pitch = pitch
	a.body.cooldown = 0
	a.body.ballistics.reset()
	a.body.ballistics.profile = a.body.weapon
	b.body.position = a.body.position + Vector3.RIGHT * distance
	b.history.record(room.tick, b.body.position, false)
	events.clear()
	room._fire(a, [a, b])

func _heads() -> void:
	for card in [Rules.HEADS, Rules.PRECISION]:
		begin(Rules.preset(card))
		var a := room.fighters[1]
		var b := room.fighters[2]
		for angle in [-0.16, -0.32]:
			shoot(a, b, angle)
			check(b.body.hp == 100 and not a.damage and not a.body.credits and not b.contributors, "forbidden body zone")
			check(events.size() == 1 and events[0][0] == Wire.Kind.SHOT and notices.back()[0] == 1, "private hint instead of hit")
		shoot(a, b, 0.0)
		check(b.body.hp == (45 if card == Rules.HEADS else 0), "head damage")
		check(notices.size() == 2 and a.damage == 100 - b.body.hp, "score real hits only")
		if b.body.hp == 0:
			check(events[-1][0] == Wire.Kind.FRAG and events[-1][8] == 1, "headshot award")
	var custom := Rules.defaults().merged({"headshots": true})
	check(Rules.valid(custom), "optional headshots")
	check(not Rules.valid(custom.merged({"arsenal": 1, "kit": Guns.BLADE})), "reject incompatible knife")

func _friends() -> void:
	for allowed in [false, true]:
		var rules := Rules.defaults()
		rules.merge({"size": 2, "bots": false, "cash": 150, "friendly_fire": allowed}, true)
		begin(rules, 3)
		var a := room.fighters[1]
		var b := room.fighters[3]
		check(a.team == b.team, "teammates")
		shoot(a, b, -0.15)
		check(b.body.hp == (91 if allowed else 100), "friendly fire flag")
		check(not b.contributors and not a.damage, "friendly assistance excluded")
		if allowed:
			check(notices.size() == 1, "ally warning")
			b.body.hp = 5
			shoot(a, b, -0.15)
			check(b.deaths == 1 and not a.kills and not a.assists and room.scores == [0, 0], "no team score")
			check(a.body.credits == 150 and events[-1][6] == 0, "no income or streak")
	check(not Rules.valid({"size": 3, "mode": Rules.FFA, "bots": false, "minutes": 5, "cash": 0, "limit": 25, "friendly_fire": true}), "no friendly FFA")

func _mirror() -> void:
	begin(Rules.preset(Rules.MIRROR), 8)
	var f := room.fighters[1]
	var other := room.fighters[2]
	check(room.fighters.size() == 8 and f.body.weapon == 1, "same opening rifle")
	room.tick = room.start_tick + 27 * 70
	room.step(DT)
	var packet := Packet.packets(room.state())[0]
	var state := Packet.state(packet, 1)
	check(state.objective.detail.contains("JUDGE") and state.objective.until == room.start_tick + 2100, "advance warning")
	check(Packet.state(packet.slice(0, -1), 1).is_empty(), "truncated objective")
	f.body.magazines[0] = 4
	f.body.tick_reload(true)
	room._die(other, null)
	room.tick = room.start_tick + 30 * 70
	room.step(DT)
	check(f.body.weapon == Guns.JUDGE and not f.body.reload_ticks and f.body.ammo() == 6, "pending reload cancelled")
	for actor in room.fighters.values():
		check(not actor.body.hp or actor.body.weapon == Guns.JUDGE, "atomic switch")
	room._spawn(other)
	check(other.body.weapon == Guns.JUDGE, "current kit when respawning")
	check(not room.buy(f, Wire.buy(f.life, 2)), "fixed shop")
	var sync := preload("res://logic/objective_wire.gd")
	var rich := {"title": "Раунд", "sides": true, "yellow": 1 << 59, "out": 1 << 10,
			"marks": [Vector3(1, 2, 3)], "points": {1: 14, 59: 25}, "revives": {2: 6}}
	var data := sync.pack({"objective": rich})
	for i in data.size():
		check(sync.unpack(data.slice(0, i)).is_empty(), "bounded extension")
	var obj: Dictionary = sync.unpack(data).objective
	for key in rich:
		check(rich[key] == obj[key], "objective field " + key)
	data[57] = 255
	check(sync.unpack(data).is_empty(), "oversized marker list")

func _hunt() -> void:
	begin(Rules.preset(Rules.HUNT), 4)
	var a := room.fighters[1]
	var b := room.fighters[2]
	var c := room.fighters[3]
	var d := room.fighters[4]
	var s := room.variant.status
	room._die(c, a)
	check(s.star == a.slot and s.points[a.slot] == 1, "single leader")
	room.tick = room.start_tick + 699
	room.variant.before()
	check(s.marks.is_empty(), "no early ping")
	room.tick += 1
	room.variant.before()
	var original := a.body.position
	a.body.position += Vector3.RIGHT
	var net := Packet.state(Packet.packets(room.state())[0], 1)
	check(net.objective.marks == [original] and net.players[0].objective == 1, "historical marker and points")
	room.tick += 210
	room.variant.before()
	check(s.marks.is_empty(), "leader marker expires")
	room._die(d, b)
	check(s.star == -1, "tie clears bounty")
	room._spawn(c)
	room._die(a, c)
	check(s.points[c.slot] == 1, "tied leader gives one")
	room._spawn(d)
	room._die(d, b)
	room._die(b, c)
	check(s.points[c.slot] == 3 and c.kills == 2 and room._leader() == c.slot, "bounty distinct from kills")
	room.depart(3)
	check(s.star == b.slot and not s.points.has(c.slot), "leaver unranked")
	room._spawn(b)
	room._spawn(a)
	s.points[b.slot] = room.rules.limit - 1
	room._die(a, b)
	room.step(DT)
	check(room.phase == Rules.RESULTS and room.state().winner == b.slot, "score limit")

func _relay() -> void:
	begin(Rules.preset(Rules.RELAY), 6)
	var a := room.fighters[1]
	var b := room.fighters[3]
	var enemy := room.fighters[2]
	var s := room.variant.status
	check(s.star == a.slot and s.carrier == enemy.slot, "captains")
	room._die(enemy, b)
	check(s.star == a.slot and room.scores[0] == 0 and b.kills == 1, "cover kill")
	room._spawn(enemy)
	room._die(enemy, a)
	check(s.star == b.slot, "baton")
	room.depart(3)
	var c := room.fighters[5]
	check(s.star == c.slot and room.scores[0] == 0, "skip absent")
	for who in [c, a, c]:
		room._spawn(enemy)
		room._die(enemy, who)
		check(room.scores[0] == (2 if room.variant.done else 1), "only full laps")
	room.step(DT)
	var result := Packet.state(Packet.packets(room.state())[0], 1)
	check(result.winner == 0 and result.red == 2 and result.phase == Rules.RESULTS, "two full laps")

func _interaction() -> void:
	begin(Rules.preset(Rules.RELAY), 4)
	var f := room.fighters[1]
	var v := room.variant
	v.status.frozen = 1 << f.slot
	f.body.velocity = Vector3.RIGHT * 4
	f.queue.append({"seq": 7})
	check(not room._move(f, DT) and f.ack == 7 and f.queue.is_empty() and f.body.velocity.is_zero_approx(), "freeze drains input")
	check(not room._is_contact(f), "no frozen target")
	v.press(f, true)
	check(v.interacting(f), "rescue can be held while frozen")
	v.release(f)
	v.press(f, true)
	check(not v.interacting(f), "holding through consume cannot restart")
	v.press(f, false)
	v.press(f, true)
	check(v.interacting(f), "next press")
	var token := room.suspend(1, 200)
	check(not v.interacting(f) and room.reclaim(token, 1, 201), "no phantom holds on reconnect")
	v.status.frozen = 0
	check(room._is_contact(f), "active again")
	f.body.movement_scale = 1.15
	room._spawn(f)
	check(f.body.movement_scale == 1.0, "life resets speed")

func _run() -> void:
	_heads()
	_friends()
	_mirror()
	_hunt()
	_relay()
	_interaction()
	if not failed:
		print("PASS short modes checks=", checks)
	quit(int(failed))
