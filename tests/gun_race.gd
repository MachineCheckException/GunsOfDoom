extends SceneTree
## Full party controller and real weapon inventories, with scripted victims.
const Match = preload("res://logic/party_match.gd")
const Rules = Match.Rules
const Packet = preload("res://logic/party_wire.gd")
const Cmd = Match.Command
const Guns = Match.Ballistics
const DT := 1.0 / Match.Wire.HZ
var room := Match.new()
var checks := 0
var failed := false

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL race ", why)
		failed = true

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	_run.call_deferred()

func _begin(card: int, n: int) -> void:
	if room.phase == Rules.RESULTS:
		room.act(1, "lobby", {})
	room.act(1, "config", Rules.preset(card))
	for id in range(2, n + 1):
		if not room.members.has(id):
			check(room.admit(id, str(id)) == id, "seat")
		check(room.act(id, "ready", {"ready": true}).is_empty(), "ready")
	check(room.act(1, "start", {}).is_empty(), "launch")
	room.tick = room.start_tick
	room.step(DT)
	check(room.phase == Rules.LIVE and room.layout.arena == Match.Layout.MID, "Mid starts")
	for f: Match.Fighter in room.fighters.values():
		check(f.team == -1 and f.body.owned_mask == 1 and f.body.weapon == 1 and f.body.ammo() == 30, "PULSE alone")
		check(room.layout.contains(f.body.position) and f.body.collision_mask == 17, "spawn")

func _kill(f: Match.Fighter, target: Match.Fighter) -> void:
	room.tick += 10
	if target.body.hp <= 0:
		room._spawn(target)
	room._die(target, f)

func _run() -> void:
	await physics_frame
	room.admit(1, "А")
	_begin(Rules.GUN_GAME, 2)
	var a: Match.Fighter = room.fighters[1]
	var b: Match.Fighter = room.fighters[2]
	_kill(a, b)
	check(room.race.points[a.slot] == 1 and a.body.weapon == 1, "two eliminations needed")
	room._spawn(b)
	_kill(b, a)
	room._spawn(a)
	check(room.race.points[a.slot] == 1 and room.race.stages[0].deaths == 1, "preserve progress on death")
	room._die(a, null)
	room._spawn(a)
	check(room.race.points[a.slot] == 1, "fall")
	room.tick = room.start_tick + 300 * 70
	room.step(DT)
	check(room.state().winner == -1 and room.state().reason == Rules.TIME, "draw")
	_begin(Rules.GUN_GAME, 6)
	check(room.admit(7, "7") == 0, "six seats")
	a = room.fighters[1]
	b = room.fighters[2]
	var c: Match.Fighter = room.fighters[3]
	for i in Match.Race.ORDER.size():
		var which: int = Match.Race.ORDER[i]
		check(a.body.weapon == which and a.body.ammo() == Guns.capacity(which), "fresh weapon %d" % which)
		check(a.body.owned_mask == 1 << (which - 1) and not room.buy(a, Match.Wire.buy(a.life, Guns.LIGHT_SHIELD)), "locked kit")
		if b.body.hp <= 0:
			room._spawn(b)
		room._record_damage(c, b, 5)
		_kill(a, b)
		a.body.reload_ticks = 40
		_kill(a, b)
		if i == 3:
			room._die(c, a)
			check(a.kills == 9 and room.race.points[a.slot] == 8 and a.body.weapon == Guns.PIKE, "one SCATTER trigger cannot skip PIKE")
		if i < 5:
			check(a.body.reload_ticks == 0 and not a.body.has_weapon(which), "remove old equipment")
			var held := Cmd.new()
			held.shoot = true
			room.race.filter_trigger(a.slot, held, true)
			check(not held.shoot, "suppress held trigger")
			room.race.filter_trigger(a.slot, Cmd.new(), false)
			check(room.race.blocked.has(a.slot), "no packet is not a release")
			room.race.filter_trigger(a.slot, Cmd.new(), true)
			check(not room.race.blocked.has(a.slot), "real release")
		var packets := Packet.packets(room.state())
		var decoded := Packet.state(packets[0], 1)
		check(not decoded.is_empty() and decoded.players[0].progress == (i + 1) * 2, "replicate score")
		check(a.body.credits + b.body.credits + c.body.credits == 0, "no money")
	check(c.assists == 6 and room.race.points[c.slot] == 0, "assists stay on board")
	check(room.race.winner == a.slot and not room.race.credit(b.slot, 1, room.tick + 1), "first winner only")
	room.step(DT)
	check(room.state().reason == Rules.LIMIT and room.state().winner == a.slot, "first to DART finish")
	check(room.race.stages.size() == 11 and room.race.stages.all(func(p): return p.end >= p.start), "per-stage timings recorded")
	for id in range(2, 7):
		room.act(id, "again", {})
	check(room.act(1, "again", {}).is_empty(), "rematch")
	room.tick = room.start_tick
	room.step(DT)
	check(room.race.points.values().all(func(p): return p == 0) and room.race.stages.size() == 6, "clear all progress")
	room._finish(Rules.TIME, -1)
	_begin(Rules.QUICK_RACE, 6)
	a = room.fighters[1]
	b = room.fighters[2]
	_kill(a, b)
	check(a.body.weapon == 3 and room.race.points[a.slot] == 1, "short version")
	room.tick = room.start_tick + 300 * 70
	room.step(DT)
	check(room.state().winner == a.slot and room.state().reason == Rules.TIME, "partial win")
	if not failed:
		print("PASS: ", checks, " race checks, 2 and 6 players, reload, death, double kill, release, progress, draws and rematch")
	quit(int(failed))
