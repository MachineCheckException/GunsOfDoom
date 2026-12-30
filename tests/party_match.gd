extends SceneTree
## The actual map, damage model, bot loop and snapshots, without sockets.
const Party = preload("res://logic/party_match.gd")
const Wire = preload("res://logic/net_wire.gd")
const Rules = preload("res://logic/party_rules.gd")
const Runner = preload("res://logic/runner.gd")
const Guns = preload("res://logic/ballistics.gd")
const DT := 1.0 / Wire.HZ
var room := Party.new()
var checks := 0
var failed := false
var events := 0
var snapshots := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Party.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	room.changed.connect(func(): events += 1)
	room.snapshot_ready.connect(_snapshot)
	_run.call_deferred()

func _snapshot(_tick: int, fighters: Array, scores: Array[int]) -> void:
	snapshots += 1
	if room.phase != Rules.LIVE or fighters.size() != room.fighters.size():
		_check(false, "live snapshot")
	if room.rules.mode == Rules.FFA and scores != [0, 0]:
		_check(false, "no team score in FFA snapshots")

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL party_match ", why)
		failed = true

func _step(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _ok(peer: int, action: String, args := {}) -> void:
	var error := room.act(peer, action, args)
	_check(error.is_empty(), "%s refused for %d %s" % [action, peer, error])

func _rules(mode: int, size: int, bots := false, minutes := 3, limit := 10, cash := 0) -> Dictionary:
	return {"mode": mode, "size": size, "bots": bots, "minutes": minutes, "limit": limit, "cash": cash}

func _start(peer: int, action := "start") -> void:
	_ok(peer, action)
	var before := events
	var snap := snapshots
	_check(room.phase == Rules.COUNTDOWN and room.state().seconds == 3, "three-second countdown")
	_check(room.admit(8000, "Late") == 0 and not room.act(peer, "config", Rules.defaults()).is_empty(), "locked countdown")
	_step(Party.COUNTDOWN_TICKS - 1)
	_check(events == before + 2 and room.state().seconds == 1, "countdown events only each second")
	_check(room.fighters.is_empty() and snap == snapshots, "no simulation before start")
	_step()
	_check(room.phase == Rules.LIVE and room.start_tick == room.tick, "first fight tick")
	_check(room.admit(8000, "Late") == 0 and not room.act(peer, "lobby", {}).is_empty(), "locked match")

func _reset() -> void:
	for peer in room.members.keys():
		room.depart(peer)
	_check(room.state().players.is_empty() and room.fighters.is_empty() and room.host == 0, "empty room cleared")
	_check(room.phase == Rules.LOBBY and room.rules == Rules.defaults() and room.scores == [0, 0], "defaults restored")

func _roster() -> void:
	_check(not room.state().can_start and room.admit(10, "!?") == 0 and room.admit(-1, "one") == 0, "invalid admission")
	_check(room.admit(10, "Участник 001") == 1 and room.admit(10, "repeat") == 0, "one admission per peer")
	_ok(10, "config", _rules(Rules.TEAMS, 30))
	for peer in range(11, 70):
		_check(room.admit(peer, "участник 001") == peer - 9, "stable member ids through 60")
	_check(room.admit(70, "FULL") == 0, "full room")
	var names := {}
	var occupied := {}
	for row: Dictionary in room.state().players:
		_check(Rules.clean(row.name) == row.name, "wire-valid name")
		names[row.name.to_lower()] = true
		occupied[row.slot] = true
	_check(names.size() == 60 and occupied.size() == 60 and occupied.has(59), "unique names and seats")
	_check(not room.act(10, "config", _rules(Rules.FFA, 12)).is_empty(), "no eviction by config")
	_check(not room.act(10, "team", {"team": 1}).is_empty(), "cannot overbook a side")
	var seat: int = room.members[69].slot
	room.depart(10)
	_check(room.host == 2 and room.members[69].slot == seat and room.members[11].ready, "host migration preserves seats")
	_check(room.admit(98, "new") == 1 and room.host == 2, "recycled id grants no authority")
	_reset()

func _lobby() -> void:
	for peer in [10, 11, 12]:
		room.admit(peer, "User%d" % peer)
	var initial := room.state()
	_check(initial.players.size() == 3 and not initial.can_start and initial.host == 1, "no bots in lobby")
	_check(not room.act(11, "config", Rules.defaults()).is_empty() and not room.act(11, "start", {}).is_empty(), "host powers")
	_check(not room.act(10, "ready", {"ready": false}).is_empty(), "implicit host ready")
	_check(not room.act(11, "ready", {"ready": 1}).is_empty() and not room.act(11, "team", {"team": false}).is_empty(), "typed fields")
	_check(not room.act(10, "config", _rules(Rules.TEAMS, 3, true, 0, 0)).is_empty(), "no endless rules")
	_check(not room.act(10, "config", _rules(Rules.FFA, 3, true)).is_empty(), "no bots in FFA")
	_check(not room.act(10, "start", {}).is_empty(), "unready guests block host")
	_ok(11, "ready", {"ready": true})
	_ok(12, "ready", {"ready": true})
	var before := events
	_ok(12, "ready", {"ready": true})
	_check(before == events, "duplicate ready is silent")
	_ok(11, "team", {"team": 0})
	_check(not room.members[11].ready, "choosing a new side resets own vote")
	_ok(10, "config", _rules(Rules.TEAMS, 3))
	_ok(11, "ready", {"ready": true})
	_ok(12, "ready", {"ready": true})
	_check(not room.state().can_start, "no empty team without fill")
	_ok(10, "config", _rules(Rules.TEAMS, 2))
	_check(room.members[11].slot == 30 and room.members[12].slot == 1 and not room.members[12].ready, "only overflow reseated and votes reset")
	_ok(10, "config", _rules(Rules.FFA, 3))
	_check(room.members[11].slot == 1 and room.members[12].slot == 2, "FFA seats compact")
	_ok(10, "config", _rules(Rules.TEAMS, 2))
	_check(room.members[11].slot == 30 and room.members[12].slot == 1, "team seats balanced")
	room.depart(12)
	_ok(11, "ready", {"ready": true})
	_ok(10, "start")
	_step(101)
	room.depart(10)
	_check(room.phase == Rules.LOBBY and not room.state().can_start and room.host == 2, "abort invalid countdown")
	_reset()

func _shot(f: Party.Fighter, target: Party.Fighter) -> void:
	f.body.reset(Vector3(36.5, 0.005, -25))
	f.body.yaw = -PI * 0.5
	f.body.pitch = atan((1.1 - Runner.EYE) / 5.0)
	target.body.position = Vector3(36.5, 0.005, -30)
	target.history.record(room.tick, target.body.position, false)
	f.view_tick = room.tick + Wire.VIEW_TICKS
	room._fire(f, [f, target])

func _ffa() -> void:
	for peer in [10, 11, 12]:
		room.admit(peer, "Name%d" % peer)
	_ok(10, "config", _rules(Rules.FFA, 3, false, 0, 10, 400))
	_ok(11, "ready", {"ready": true})
	_ok(12, "ready", {"ready": true})
	_start(10)
	var before := events
	_step(70)
	_check(events == before + 1 and room.state().seconds == 0, "untimed heartbeat")
	var a := room.fighters[10]
	var b := room.fighters[11]
	var c := room.fighters[12]
	_check(room.fighters.size() == 3 and a.team == -1 and b.team == -1 and c.team == -1, "three-way FFA")
	_check(a.aim_enabled and b.aim_enabled and c.aim_enabled, "aim rules for everyone")
	_check(c.body.credits == 400 and room.buy(c, Wire.buy(c.life, Guns.LIGHT_SHIELD)), "starting credits and shop")
	c.body.hp = 5
	_shot(a, c)
	_shot(a, c)
	_shot(b, c)
	_check(a.body.credits == 400 and b.body.credits == 400, "no reward for shield and HP damage alone")
	_shot(b, c)
	var table := room.state()
	_check(c.body.hp == 0 and c.deaths == 1 and b.kills == 1 and room.scores == [0, 0], "actual lethal hit between same-side wire slots")
	_check(Rules.player(table, 1).damage == 18 and Rules.player(table, 2).damage == 12, "effective shield plus HP only")
	_check(Rules.player(table, 1).assists == 1 and Rules.player(table, 2).assists == 0, "one assist despite multiple hits")
	_check(a.body.credits == 475 and b.body.credits == 550 and c.body.credits == 325, "assist and kill exactly once before respawn")
	var old_life := c.life
	var previous := c.last_spawn
	_step(176)
	_check(c.life > old_life and c.last_spawn != previous and c.body.credits == 400 and c.body.armor == 0, "respawn retains credits and adds 75")
	_check(not room.buy(c, Wire.buy(old_life, Guns.LIGHT_SHIELD)), "previous life rejected")
	b.kills = 9
	c.body.hp = 1
	_shot(b, c)
	_step()
	var result := room.state()
	_check(result.phase == Rules.RESULTS and result.reason == Rules.LIMIT and result.winner == b.slot, "FFA frag limit")
	_check(Rules.player(result, 1).assists == 1 and Rules.player(result, 2).kills == 10, "no cross-life assist")
	_check(room.admit(14, "late") == 0 and room.fighters.is_empty(), "no late join in results")
	before = snapshots
	_step(210)
	_check(before == snapshots and room.state().players == result.players, "frozen results")
	_check(not room.act(10, "again", {}).is_empty() and not room.act(12, "lobby", {}).is_empty(), "rematch rights")
	room.depart(11)
	result = room.state()
	_check(Rules.by_slot(result, result.winner).left and Rules.by_slot(result, result.winner).name == "Name11", "departed winner retained")
	_ok(12, "again")
	_check(room.state().can_start, "departed player excluded from votes")
	before = events
	_ok(12, "again")
	_check(before == events and room.state().can_start, "repeat rematch vote is silent")
	_start(10, "again")
	var c2 := room.fighters[12]
	_check(room.round_id == 2 and c2.slot == c.slot and c2.life > c.life, "stable slots and fresh lives for rematch")
	_check(c2.body.credits == 400 and c2.body.owned_mask == Guns.STARTER_MASK and Rules.player(room.state(), 1).damage == 0, "new round starts clean")
	_check(room.fighters[10].body.credits == 400 and room.fighters[10].assists == 0, "rematch drops earned credits and assists")
	_check(c2.body.position.distance_to(room.fighters[10].body.position) >= 42, "separated duel spawns")
	room.depart(10)
	result = room.state()
	_check(result.phase == Rules.RESULTS and result.host == 3 and result.reason == Rules.LEFT and result.winner == c2.slot, "last survivor wins")
	_check(not result.can_start and Rules.player(result, 1).left, "disconnected row never votes")
	_ok(12, "lobby")
	_check(room.state().players.size() == 1 and room.state().winner == -1, "departed rows removed in lobby")
	_reset()

func _timer() -> void:
	room.admit(10, "First")
	_ok(10, "config", _rules(Rules.FFA, 12, false, 3, 0))
	for peer in range(11, 22):
		room.admit(peer, "Other")
		_ok(peer, "ready", {"ready": true})
	_start(10)
	var spots := {}
	for f: Party.Fighter in room.fighters.values():
		spots[f.last_spawn] = true
	_check(spots.size() == 12 and room.state().seconds == 180, "full FFA spawns and clock")
	var before := events
	_step(70)
	_check(events == before + 1 and room.state().seconds == 179, "timed heartbeat")
	room.depart(10)
	_check(room.phase == Rules.LIVE and room.host == 2 and room.fighters.size() == 11, "continue after host leaves")
	room.fighters[14].kills = 2
	room.fighters[17].kills = 2
	room.tick = room.start_tick + 180 * 70 - 2
	_step()
	_check(room.state().seconds == 1, "ceil final second")
	_step()
	_check(room.phase == Rules.RESULTS and room.state().winner == -1 and room.state().reason == Rules.TIME, "draw on equal frags")
	room.depart(11)
	_check(room.state().players.size() == 11 and room.host == 3 and Rules.player(room.state(), 2).left, "results host migration")
	_reset()

func _teams() -> void:
	for peer in [10, 11, 12]:
		room.admit(peer, "User%d" % peer)
	_ok(10, "config", _rules(Rules.TEAMS, 3))
	_ok(11, "ready", {"ready": true})
	_ok(12, "ready", {"ready": true})
	_start(10)
	_check(room.fighters.size() == 3 and room.fighters[12].team == 0, "two against one without bots")
	_shot(room.fighters[10], room.fighters[12])
	_check(room.fighters[12].body.hp == 100 and Rules.player(room.state(), 1).damage == 0, "no friendly fire")
	room.depart(12)
	_check(room.phase == Rules.LIVE and room.fighters.size() == 2, "one per side remains")
	room.depart(11)
	_check(room.phase == Rules.RESULTS and room.state().winner == 0 and room.state().reason == Rules.LEFT, "empty side ends match")
	_reset()
	for size: int in Rules.TEAM_SIZES:
		room.admit(10, "First")
		room.admit(11, "Second")
		_ok(10, "config", _rules(Rules.TEAMS, size, true))
		_ok(11, "ready", {"ready": true})
		_start(10)
		var table := room.state()
		_check(room.fighters.size() == 2 * size and table.players.size() == 2 * size, "filled sides %d" % size)
		for row: Dictionary in table.players:
			_check(row.slot % Wire.TEAM_SIZE < size and row.name == Rules.clean(row.name), "valid slot and name")
		var slot: int = room.members[10].slot
		var victim := room.fighters[11]
		var old := room.fighters[10].life
		_shot(room.fighters[10], victim)
		room.depart(10)
		var bot := room.fighters[-1 - slot]
		_check(room.phase == Rules.LIVE and room.host == 2 and bot.bot and bot.life > old, "bot replaces host")
		if size == 30:
			var helper := room.fighters[-60]
			var ally := room.fighters[-59]
			var target := room.fighters[-1]
			_shot(helper, target)
			target.body.hp = 1
			_shot(ally, target)
			_check(Rules.by_slot(room.state(), 59).assists == 1, "high-slot assist")
		room.scores[0] = 9
		victim.body.hp = 1
		_shot(bot, victim)
		_step()
		table = room.state()
		_check(table.phase == Rules.RESULTS and table.red == 10 and table.winner == 0, "team limit")
		_check(Rules.by_slot(table, slot).damage == 1 and table.can_start, "replacement stats and solo bot rematch")
		_reset()

func _migrate_countdown() -> void:
	room.admit(10, "Host")
	var config := _rules(Rules.FFA, 3)
	_ok(10, "config", config)
	config.cash = 1000
	for peer in [11, 12]:
		room.admit(peer, "Guest")
		_ok(peer, "ready", {"ready": true})
	_ok(10, "start")
	_step(103)
	_ok(10, "leave")
	_check(room.phase == Rules.COUNTDOWN and room.host == 2, "valid countdown keeps running")
	_step(Party.COUNTDOWN_TICKS - 103)
	var state := room.state()
	_check(state.phase == Rules.LIVE and state.players.size() == 2, "actual two-player start")
	_check(room.fighters[11].slot == 1 and room.fighters[12].slot == 2, "stable sparse seats")
	state.rules.cash = 150
	state.players.front().slot = 9
	_check(room.rules.cash == 0 and room.members[11].slot == 1, "returned data and host request are detached")
	# Deliver the same compact input stream as a phone. Both surviving
	# seats are nominally red in the legacy wire layout.
	var shooter := room.fighters[11]
	var target := room.fighters[12]
	shooter.body.reset(Vector3(36.5, 0.005, -25))
	target.body.reset(Vector3(36.5, 0.005, -30))
	shooter.body.yaw = -PI * 0.5
	shooter.body.pitch = -0.10
	_step(16)
	var command := Party.Command.new()
	command.shoot = true
	var window := Party.InputWindow.new()
	for i in 210:
		window.push(command, shooter.body, room.tick, true)
		room._inputs(shooter, window.encode(shooter.life, i + 1, shooter.ack))
		_step()
		if target.body.hp == 0:
			break
	_check(target.deaths == 1 and shooter.kills == 1 and Rules.player(room.state(), 2).damage == 100, "compact input to lethal hit")
	_check(room.scores == [0, 0] and shooter.body.credits == Guns.KILL_REWARD, "duel wallet and score")
	room.depart(11)
	_check(room.state().winner == target.slot, "last connected contender wins even while respawning")
	_reset()

func _bot_round(size: int) -> void:
	room._rng.seed = 42024
	for slot in room._brains.size():
		room._brains[slot]._pilot._rng.seed = 100 + slot
	room.admit(10, "Host")
	_ok(10, "config", _rules(Rules.TEAMS, size, true, 5, 10, 0))
	_start(10)
	# Run real bots from a pistol start. They need to earn the first
	# purchase from a kill, assists or the respawn allowance.
	var before := events
	var armed := false
	while room.phase == Rules.LIVE and room.tick - room.start_tick < 300 * 70:
		_step()
		if not armed:
			for fighter: Party.Fighter in room.fighters.values():
				if fighter.bot and fighter.body.has_weapon(1):
					armed = true
					break
	var result := room.state()
	_check(armed, "bots earned an upgrade from a pistol start")
	_check(result.phase == Rules.RESULTS and result.reason == Rules.LIMIT, "bot combat reaches frag target")
	_check(maxi(result.red, result.yellow) >= 10 and result.players.size() == 2 * size, "bot scoreboard")
	_check(events - before <= 1 + floori((room.tick - room.start_tick) / Wire.HZ), "damage never floods room updates")
	print("Party bots ", size, "v", size, " ", room.tick - room.start_tick, " ticks, ", result.red, " vs ", result.yellow)
	_reset()

func _run() -> void:
	room._rng.seed = 42024
	_roster()
	_lobby()
	_ffa()
	_timer()
	_teams()
	_migrate_countdown()
	_bot_round(3)
	_bot_round(30)
	if not failed:
		print("PASS party_match ", checks, " checks, ", snapshots, " snapshots")
	quit(1 if failed else 0)
