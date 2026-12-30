extends SceneTree
## Real room, bodies, countdown and authoritative scores. All traffic stays
## in-process, including the disconnect/reclaim path and the 15 s ballot.
const Room = preload("res://logic/party_match.gd")
const Rules = preload("res://logic/party_rules.gd")
const Message = preload("res://logic/party_wire.gd")
const Codec = preload("res://logic/series_wire.gd")
const Wire = preload("res://logic/net_wire.gd")
const DT := 1.0 / Wire.HZ
var room := Room.new()
var checks := 0
var failures := 0
var events := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Room.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	room.changed.connect(func(): events += 1)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL series match: ", why)

func _ok(peer: int, what: String, args := {}) -> void:
	var state := room.state()
	var command := Message.action(what, args, state)
	var decoded := Message.request(command, room.round_id, room.phase)
	_check(decoded == {"what": what, "args": args}, "command transport " + what)
	if decoded.is_empty():
		return
	var why := room.act(peer, decoded.what, decoded.args)
	_check(why.is_empty(), "rejected %s %s" % [what, why])

func _reject(peer: int, what: String, args := {}) -> void:
	var before := room.state()
	_check(not room.act(peer, what, args).is_empty() and before == room.state(), "accepted invalid " + what)

func _snapshot() -> Dictionary:
	var state := room.state()
	var expected := {}
	for key in ["series", "poll"]:
		if key in state:
			expected[key] = state[key]
	var data := Codec.pack(state)
	_check(Codec.unpack(data) == expected, "series snapshot")
	return state

func _step(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _config(target: int, solo := false) -> Dictionary:
	var rules := {"mode": Rules.FFA if solo else Rules.TEAMS, "size": 4 if solo else 2, "bots": false,
			"minutes": 3, "limit": 10, "cash": 0}
	if target:
		rules.series = target
	return rules

func _setup(target: int, solo := false) -> void:
	for peer in room.members.keys():
		room.depart(peer)
	_check(not _snapshot().has("series") and not room.series.voting(), "empty room cleanup")
	for id in range(1, 5):
		_check(room.admit(100 + id, "Guest%d" % id) == id, "stable admission")
	_ok(101, "config", _config(target, solo))

func _start() -> void:
	for peer in room.members:
		if room.members[peer].id == room.host:
			continue
		if room.phase == Rules.RESULTS:
			_ok(peer, "again")
		else:
			_ok(peer, "ready", {"ready": true})
	_ok(101, "again" if room.phase == Rules.RESULTS else "start")
	_check(room.phase == Rules.COUNTDOWN, "countdown")
	_step(Room.COUNTDOWN_TICKS)
	_check(room.phase == Rules.LIVE, "launch")

func _end(side: int) -> void:
	if side < 0:
		room.tick = room.start_tick + room.rules.minutes * 60 * int(Wire.HZ)
	elif room.rules.mode == Rules.TEAMS:
		room.scores[side] = room.rules.limit
	else:
		room.fighters[side].kills = room.rules.limit
	_step()
	_check(room.phase == Rules.RESULTS, "score limit or timer")
	_snapshot()

func _terminal() -> void:
	_setup(2)
	var r := _config(2)
	r.arena = Room.Layout.TERMINAL
	_ok(101, "config", r)
	var slots := {}
	for peer in room.members:
		slots[peer] = room.members[peer].slot
	for leg in 3:
		_start()
		_check(room.layout.arena == Room.Layout.TERMINAL, "terminal launch")
		var half := room.layout.team_spawn_count() >> 1
		for peer in slots:
			var expected: int = (slots[peer] + leg * Wire.TEAM_SIZE) % (2 * Wire.TEAM_SIZE)
			var member: Dictionary = room.members[peer]
			_check(member.slot == expected, "stable team across colour changes")
			var actor := room.fighters[peer]
			_check(actor.last_spawn >= 0 and actor.last_spawn / half == Wire.side(expected), "opposite base")
		_end([0, -1, 0][leg])
		var result := _snapshot()
		_check(result.series.red == [1, 0, 2][leg] and result.series.yellow == int(leg == 1), "wins follow players")
		_check(result.series.finished == (leg == 2) and result.series.played == leg + 1, "series completion")
		_check(Message.state(Message.packets(room.state())[0], room.host).series == result.series, "score on wire")
	_check(_snapshot().series.red == 2 and _snapshot().series.yellow == 0, "back to first base with two wins")
	_start()
	_end(1)
	_check(_snapshot().series.played == 1 and _snapshot().series.red == 0 and _snapshot().series.yellow == 1, "new series starts at zero")
	_check(not Rules.swap_sides(Rules.preset(Rules.TERMINAL_BRAWL)), "no teams in solo")
	r.series = 4
	_check(not Rules.swap_sides(r), "pair rotation keeps its order")

func _teams() -> void:
	_setup(2)
	_reject(101, "poll")
	_reject(101, "series", {"keep": true})
	_start()
	_reject(101, "series", {"keep": false})
	_reject(101, "poll")
	_end(0)
	var state := _snapshot()
	_check(state.series.red == 1 and state.red == 10 and state.series.played == 1, "match and series mixed")
	_start()
	_end(-1)
	state = _snapshot()
	_check(state.series.red == 1 and state.series.yellow == 0 and state.series.played == 2, "draw counted as win")
	_start()
	_end(0)
	state = _snapshot()
	_check(state.series.finished and state.series.red == 2 and state.series.played == 3, "best of three")
	_start()
	_end(1)
	state = _snapshot()
	_check(state.series.yellow == 1 and not state.series.finished and state.series.played == 1, "new series")
	var handle := room.suspend(104, 100)
	_check(room.reclaim(handle, 104, 200) and not _snapshot().series.changed, "rejoin changed roster")
	room.depart(104)
	_check(_snapshot().series.changed, "departure not detected")
	_reject(102, "series", {"keep": false})
	_reject(101, "series", {"keep": 1})
	_reject(101, "again")
	_ok(101, "series", {"keep": true})
	_check(_snapshot().series.yellow == 1 and not _snapshot().series.changed, "keep scores")
	_ok(101, "lobby")
	room.admit(104, "New")
	_check(_snapshot().series.changed, "new player")
	_ok(101, "series", {"keep": false})
	_check(_snapshot().series.played == 0 and _snapshot().series.yellow == 0, "restart on new roster")

func _rotation() -> void:
	_setup(4)
	room.depart(104)
	_check(not room.state().can_start, "three players in rotation")
	_reject(101, "start")
	room.admit(104, "Fourth")
	for game in 3:
		_start()
		var occupied := {}
		for peer in room.members:
			var member := room.members[peer]
			var expected := 0 if member.id in [1, game + 2] else 1
			_check(Wire.side(member.slot) == expected and not occupied.has(member.slot), "wrong partner round %d" % game)
			occupied[member.slot] = true
		_end(0 if game == 0 else (1 if game == 1 else -1))
		var tally: Dictionary = _snapshot().series
		_check(tally.played == game + 1 and tally.finished == (game == 2), "rotation length")
	_check(_snapshot().series.wins == {1: 1, 2: 2, 4: 1}, "personal wins")
	_start()
	_end(0)
	_check(_snapshot().series.wins == {1: 1, 2: 1}, "joint winners and reset")
	_ok(101, "lobby")
	room.depart(102)
	_check(room.admit(110, "Late") == 2 and not _snapshot().series.wins.has(2), "replacement inherited wins")
	_ok(101, "series", {"keep": true})
	_start()
	_check(Wire.side(room.members[103].slot) == 0, "replacement broke rotation")
	_end(1)

func _solo() -> void:
	_setup(3, true)
	for i in 3:
		_start()
		_end(103)
		_check(_snapshot().series.finished == (i == 2), "race to three")
	_check(_snapshot().series.wins == {3: 3}, "solo wins by member, not slot")
	_ok(101, "lobby")
	_ok(101, "config", _config(2, true))
	_start()
	_end(102)
	_ok(101, "lobby")
	var practice := _config(0, true)
	practice.arsenal = 3
	_ok(101, "config", practice)
	_start()
	_end(101)
	_check(not _snapshot().has("series"), "practice counted")
	_ok(101, "lobby")
	_ok(101, "config", _config(2, true))
	_check(_snapshot().series.wins == {2: 1}, "practice damaged previous record")
	practice.series = 2
	_reject(101, "config", practice)

func _ballot() -> void:
	_setup(2)
	_start()
	_end(0)
	_reject(102, "poll")
	_reject(101, "vote", {"arena": 0})
	_ok(101, "poll")
	_check(_snapshot().poll.arenas == [0, 1, 2] and _snapshot().poll.seconds == 15, "three maps")
	_reject(101, "poll")
	_reject(101, "again")
	_reject(101, "lobby")
	_reject(102, "vote", {"arena": false})
	_reject(103, "vote", {"arena": 3})
	var before := events
	_step(15 * int(Wire.HZ) - 1)
	_check(events == before + 14 and _snapshot().poll.seconds == 1, "poll updates more than once a second")
	_step()
	_check(not _snapshot().has("poll") and Rules.arena(room.rules) == 0, "no votes changed map")
	_ok(101, "poll")
	_ok(101, "vote", {"arena": 1})
	_ok(101, "vote", {"arena": 0})
	_ok(102, "vote", {"arena": 1})
	_ok(102, "vote", {"arena": 1})
	_check(_snapshot().poll.votes == [1, 1, 0], "duplicate or changed vote miscounted")
	var handle := room.suspend(102, 10)
	_check(room.reclaim(handle, 102, 20) and _snapshot().poll.ballots[2] == 1, "reconnect lost ballot")
	_step(15 * int(Wire.HZ))
	_check(Rules.arena(room.rules) == 1 and _snapshot().series.played == 1, "less-used map wins the tie")
	_reject(101, "vote", {"arena": 0})
	_start()
	_check(room.layout.arena == 1, "selected map not launched")
	_end(0)
	_ok(101, "poll")
	_ok(104, "vote", {"arena": 1})
	room.depart(104)
	_check(not _snapshot().poll.ballots.has(4), "departed voter remained")
	_step(15 * int(Wire.HZ))
	_check(Rules.arena(room.rules) == 1, "zero votes changed compact arena")
	_setup(0)
	_ok(101, "config", Rules.preset(Rules.PAIRS))
	_start()
	_end(0)
	_reject(101, "poll")
	_check(room.rules == Rules.preset(Rules.PAIRS), "modified locked card")
	_setup(0)
	var large := _config(0)
	large.size = 30
	_ok(101, "config", large)
	_start()
	_end(1)
	_reject(101, "poll")
	_check(Rules.poll_arenas(large) == [0], "small arenas offered for sixty seats")

func _objectives() -> void:
	for id in [Rules.FLAGS, Rules.POINT, Rules.MOVING]:
		var options := Rules.objective_arenas(id)
		for count in Rules.squad_sizes(id):
			var base := Rules.preset(id)
			base.size = count
			var allowed := Rules.poll_arenas(base)
			_check(allowed.size() >= 3 and Rules.arena(base) in allowed, "enough legal maps")
			for arena in Rules.Options.ARENAS.size():
				var trial := base.duplicate()
				Rules.set_arena(trial, arena)
				var legal: bool = arena in options and 2 * count <= Rules.arena_capacity(arena)
				_check(Rules.valid(trial) == legal and (arena in allowed) == legal, "filter by mode and team size")
				if not legal:
					continue
				_check(Rules.arena(trial) == arena, "selected map including Full")
				var command := Message.action("config", trial, room.state())
				_check(Message.request(command, room.round_id, room.phase).get("args") == trial, "map card request")
				if trial.has("arena"):
					_check(Message.request(command.slice(0, -1), room.round_id, room.phase).is_empty(), "short map request")
					command[-1] = 255
					_check(Message.request(command, room.round_id, room.phase).is_empty(), "unknown map id")
		_setup(0)
		_ok(101, "config", Rules.preset(id))
		_start()
		var old := Rules.arena(room.rules)
		room.variant.finish(0, "Пример")
		_step()
		_check(room.phase == Rules.RESULTS, "results")
		_ok(101, "poll")
		var choices: Array = room.state().poll.arenas
		_check(choices.size() == 3 and choices[0] == old, "keep and two other maps")
		var next_map: int = choices[1]
		_ok(102, "vote", {"arena": next_map})
		_step(15 * int(Wire.HZ))
		var state := room.state()
		var packets := Message.packets(state)
		var ballot := Message.state(packets[0], room.host)
		_check(not ballot.has("poll") and ballot.rules == room.rules and Rules.arena(room.rules) == next_map, "published change")
		_start()
		_check(room.layout.arena == next_map and Rules.scenario(room.rules) == id, "rematch on voted map")
		var received := Message.state(Message.packets(room.state())[0], room.host)
		_check(received.rules == room.rules and not received.objective.marks.is_empty(), "live objective aligns with map")

func _run() -> void:
	_teams()
	_terminal()
	_rotation()
	_solo()
	_ballot()
	_objectives()
	for peer in room.members.keys():
		room.depart(peer)
	if not failures:
		print("PASS ", checks, " party series, swaps, ties, map history, voting, rejoin and fresh identities")
	quit(int(failures > 0))
