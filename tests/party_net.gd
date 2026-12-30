extends SceneTree
## Three independent sockets share one friends room. The quick rooms run at
## the same time and must never receive this room's events or results.
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const Command = preload("res://logic/controls.gd")
const Guns = Wire.Ballistics
const PORT := 31970
const HOST := "127.0.0.1"
var server := Server.new()
var room := server.party
var failures := 0

class Phone extends Link:
	var roster := []
	var problem := ""
	var warning := ""
	var shots := 0
	var hits := 0
	var frags := []
	var frames := 0
	var paid := false
	var last_round := 0
	var early := false
	var payments: Array[Vector2i] = []

	func _ready() -> void:
		super._ready()
		lost.connect(func(error): problem = error)
		room_notice.connect(func(text): warning = text)
		volley.connect(func(_who, _start, _ends, _weapon, _parity): shots += 1)
		hurt.connect(func(_vic, _att, _value, _pos): hits += 1)
		elimination.connect(func(at, v, k, w, z): frags.append([at, v, k, w, z]))
		receipt.connect(func(_item, ok): paid = ok)
		income.connect(func(reason, value): payments.append(Vector2i(reason, value)))
		snapshot.connect(func(states):
			roster = states
			frames += 1
			if not room_state.is_empty():
				last_round = room_state.round_id
				early = early or room_state.phase != Rules.LIVE or states.front().tick < room_state.start_tick)
	func phase() -> int:
		return room_state.get("phase", -1)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL friends ENet ", why, " tick ", server.tick)
		failures += 1
		quit(1)

func _wait(n: int = 18) -> void:
	for i in n:
		await physics_frame

func _phone(nick: String) -> Phone:
	var client := Phone.new()
	root.add_child(client)
	_check(client.join_friends(HOST, PORT, nick) == OK, "connect")
	return client

func _stage(client: Phone, z: float, yaw: float) -> Server.Fighter:
	var f := room.fighters[client._peer.get_unique_id()]
	f.body.reset(Vector3(36.5, 0.005, z))
	f.body.yaw = yaw
	f.body.pitch = -0.06
	return f

func _payouts(a: Phone, b: Phone, c: Phone, duel: Phone) -> void:
	# All three wallets must start over. Spend the victim's entire budget.
	var killer := _stage(a, -25, -PI * 0.5)
	var victim := _stage(b, -33, PI * 0.5)
	var helper := _stage(c, -41, PI * 0.5)
	_check(a.payments == [Vector2i(Guns.Income.KILL, 150)] and b.payments.is_empty() and c.payments.is_empty(),
		"winning kill has exactly one recipient")
	a.payments.clear()
	_check(b.buy_weapon(Guns.RIVET), "spend starting money")
	await _wait()
	_check(b.paid and victim.body.credits == 0 and helper.body.credits == 400 and killer.body.credits == 400,
		"rematch uses configured wallet")
	var fire := Command.new()
	fire.shoot = true
	for tick in 22:
		await physics_frame
		c.submit(fire, helper.body)
	await _wait()
	_check(victim.body.hp == 82 and helper.body.credits == 400 and c.payments.is_empty(), "two hits, no payment")
	for tick in 210:
		await physics_frame
		if victim.body.hp <= 0:
			break
		a.submit(fire, killer.body)
	await _wait(76)
	_check(killer.body.credits == 550 and helper.body.credits == 475 and victim.body.credits == 0, "kill and assist only")
	_check(a.payments == [Vector2i(Guns.Income.KILL, 150)] and c.payments == [Vector2i(Guns.Income.ASSIST, 75)]
		and b.payments.is_empty() and duel.payments.is_empty(), "no cross-player or cross-room notifications")
	for p: Phone in [a, b, c]:
		var line := Rules.player(p.room_state, c._member)
		_check(line.assists == 1 and line.damage == 18, "scoreboard and credited assistant agree")
		for actor: Dictionary in p.roster:
			if actor.slot == helper.slot:
				_check(actor.credits == 475, "authoritative assist wallet")
	await _wait(115)
	_check(victim.body.hp == 100 and victim.body.credits == 150 and b.payments == [Vector2i(Guns.Income.RESPAWN, 150)],
		"first respawn buys a rifle")
	_check(b.buy_weapon(1), "buy with respawn money")
	await _wait()
	_check(victim.body.has_weapon(1) and not victim.body.has_weapon(Guns.RIVET) and victim.body.credits == 0,
		"old weapon gone, new one paid exactly once")

func _run() -> void:
	root.add_child(server)
	_check(server.listen(HOST, PORT) == OK, "listen")
	var a := _phone("Шторм")
	var duel := Phone.new()
	root.add_child(duel)
	duel.join_server(HOST, PORT)
	await _wait(28)
	_check(a.phase() == Rules.LOBBY and a.room_state.host == a._member, "host auto assignment")
	var b := _phone("Шторм")
	await _wait()
	var c := _phone("Frost")
	await _wait()
	_check(room.members.size() == 3 and c.room_state.players.size() == 3, "full roster")
	_check(Rules.player(a.room_state, b._member).name == "Шторм-2", "unique names")
	var changes := Rules.defaults()
	changes.bots = false
	changes.mode = Rules.FFA
	changes.limit = 10
	changes.cash = 400
	b.room_action("config", changes)
	a.room_action("start")
	await _wait()
	_check(not a.warning.is_empty() and not b.warning.is_empty() and room.phase == Rules.LOBBY and room.rules == Rules.defaults(), "authority and ready checks")
	b.room_action("ready", {"ready": true})
	await _wait()
	a.room_action("config", changes)
	await _wait()
	_check(c.room_state.rules == changes and not Rules.player(a.room_state, b._member).ready, "changes reset votes")
	var full := _phone("Лишний")
	await _wait()
	_check(full.problem == "LOBBY FULL", "capacity refusal")
	for p: Phone in [b, c]:
		p.room_action("ready", {"ready": true})
	await _wait()
	_check(a.room_state.can_start, "ready")
	a.room_action("start")
	await _wait()
	_check(c.phase() == Rules.COUNTDOWN and not a.buy_weapon(1) and not a.frames, "pre-start freeze")
	var late := _phone("Поздно")
	await _wait(220)
	_check(late.problem == "MATCH IN PROGRESS", "late join")
	for p: Phone in [a, b, c]:
		_check(p.phase() == Rules.LIVE and p.roster.size() == 3 and p._team == -1 and p.frames > 0, "FFA started " + p.problem)
		for state: Dictionary in p.roster:
			_check(not state.bot and state.team == -1 and state.credits == 400, "no allies or bots")
	if failures:
		return
	var small := Wire.state(server.tick, room.fighters.values(), room.scores)
	var frame := Frame.encode(server.tick, room.fighters.values(), room.scores)
	_check(Wire.players(small).is_empty() and Wire.players(small, true).size() == 3, "full small room")
	_check(Frame.players(frame).is_empty() and Frame.players(frame, true).size() == 3, "compact small room")
	var last := a._life
	_check(c.buy_weapon(Wire.Ballistics.RIVET), "buy request")
	await _wait()
	_check(c.paid and room.fighters[c._peer.get_unique_id()].body.credits == 0, "purchase")
	var shooter := _stage(a, -25, -PI * 0.5)
	var victim := _stage(b, -33, PI * 0.5)
	_stage(c, -37, PI * 0.5)
	# Stage a 9-0 lead, then use real commands for the decisive kill.
	shooter.kills = 9
	var fire := Command.new()
	fire.shoot = true
	await _wait()
	for tick in 220:
		await physics_frame
		if room.phase != Rules.LIVE:
			break
		a.submit(fire, shooter.body)
	await _wait()
	_check(duel.frags.is_empty() and duel.hits == 0 and duel.shots == 0 and duel.roster.size() == 1, "isolated duel")
	for p: Phone in [a, b, c]:
		_check(p.phase() == Rules.RESULTS and p.room_state.reason == Rules.LIMIT and p.room_state.winner == shooter.slot, "winner by limit")
		_check(p.shots == 12 and p.hits == 12, "last shot before results %d/%d" % [p.shots, p.hits])
		_check(p.frags.size() == 1 and p.frags[0][0] > 0 and p.frags[0].slice(1) == [victim.slot, shooter.slot, Guns.PISTOL, 0],
			"authoritative kill arrives exactly once before results")
		var line := Rules.player(p.room_state, a._member)
		_check(line.kills == 10 and line.damage == 100 and Rules.by_slot(p.room_state, victim.slot).deaths == 1, "real damage and final scoreboard")
	_check(not b.buy_weapon(1) and not a.room_state.can_start and room.fighters.is_empty(), "frozen results")
	b.room_action("again")
	c.room_action("again")
	await _wait()
	_check(a.room_state.can_start, "unanimous rematch")
	a.room_action("again")
	await _wait(240)
	_check(c.last_round == 2 and a._life > last and a.roster[0].kills == 0 and not a.early, "clean second match")
	await _payouts(a, b, c, duel)
	a.leave()
	await _wait()
	_check(b.room_state.host == b._member and c.roster.size() == 2 and b.phase() == Rules.LIVE, "host migrated")
	b.leave()
	await _wait()
	_check(c.phase() == Rules.RESULTS and c.room_state.reason == Rules.LEFT and c.room_state.winner == 2, "won by last opponent leaving")
	c.room_action("lobby")
	await _wait()
	_check(c.phase() == Rules.LOBBY and c.room_state.players.size() == 1, "reopen")
	changes = Rules.defaults()
	changes.size = 30
	changes.limit = 0
	c.room_action("config", changes)
	await _wait()
	_check(c.room_state.can_start and c.room_state.rules.size == 30, "bot fill allowed")
	c.room_action("start")
	await _wait(265)
	_check(c.phase() == Rules.LIVE and c.roster.size() == 60 and c.room_state.players.size() == 60, "two 60-person streams")
	var classic := Phone.new()
	root.add_child(classic)
	classic.join_server(HOST, PORT, 1)
	await _wait(30)
	_check(classic.roster.size() == 60 and classic.room_state.is_empty() and c._team == 0 \
			and duel.roster.size() == 1 and server.teams.humans == 1, "three rooms on one socket")
	var peer := c._peer.get_unique_id()
	room._last_seen[peer] -= Server.IDLE_TIMEOUT + 10
	await _wait()
	_check(room.reservations.size() == 1 and room.members.size() == 1, "last player retained for reconnect")
	room.expire_reservations(Time.get_ticks_msec() + 25000)
	_check(room.members.is_empty() and room.fighters.is_empty() and room.rules == Rules.defaults(), "timeout cleanup")
	_check(duel._life > 0 and classic._life > 0, "quick rooms survive")
	duel.leave()
	classic.leave()
	await _wait()
	_check(server._packed.is_empty() and server.fighters.is_empty() and server.teams.fighters.is_empty(), "peer cleanup")
	if not failures:
		print("PASS: ENet three-way FFA, kill, assist, respawn purchase, private receipts, room isolation, rematch, host migration, bot fill, timeout")
	quit(int(failures > 0))
