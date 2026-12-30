extends "res://tests/short_modes.gd"
## Run the objective against actual factory collisions, players and packets
## independently of the mode selector and its bot orders.
const Escape = preload("res://logic/escape_match.gd")
const Plan = Escape.Plan
const HZ := Escape.HZ
var mode: Escape
var runner: Match.Fighter
var rival: Match.Fighter
var partner: Match.Fighter
var largest := 0

func _start() -> void:
	var rules := Rules.defaults()
	rules.merge({"size": 2, "arena": Escape.Layout.FACTORY, "bots": false}, true)
	begin(rules, 4)
	mode = Escape.new(room)
	room.variant = mode
	mode.begin()
	mode.joined()
	room.score_on_kill = false
	runner = room.fighters[1]
	rival = room.fighters[2]
	partner = room.fighters[3]
	check(runner.team == 0 and rival.team == 1 and partner.team == 0, "teams")
	for f in room.fighters.values():
		f.body.position = Vector3(12 if f.team else -12, 0, 0)
		f.body.velocity = Vector3.ZERO
		f.body.yaw = 0 if f.team else PI
	room.tick += HZ

func _packet(side: int) -> Dictionary:
	var state := room.state()
	if side >= 0:
		state.objective = mode.for_side(side)
	var frames := Packet.packets(state)
	check(frames.size() == 1, "one room frame")
	if frames.size() != 1:
		return {}
	largest = maxi(largest, frames[0].size())
	var data := Packet.state(frames[0], room.host)
	check(data.has("objective") and data.objective.marks.size() == 3, "decode")
	return data.get("objective", {})

func _advance(count := 1) -> void:
	for i in count:
		room.tick += 1
		mode.after()

func _grab() -> void:
	runner.body.position = mode.depot
	_advance()
	check(mode.slot == runner.slot and mode.status.stage == Plan.TRANSIT, "single case picked up")

func _visibility() -> void:
	_start()
	check(_packet(-1).stage == Plan.DEPOT, "loose case")
	runner.body.position = mode.depot
	rival.body.position = mode.depot + Vector3.RIGHT
	_advance()
	check(mode.slot == -1, "simultaneous pickup contested")
	rival.body.position = Vector3(9,0,0)
	_grab()
	runner.body.position = Vector3(5,0,0)
	_advance(Escape.REFRESH)
	var ours := _packet(0)
	var other := _packet(1)
	check(ours.carrier == runner.slot and ours.marks[0] == runner.body.position, "escort latest")
	check(other.carrier == -1 and other.marks[0] == mode.depot, "no rear spot")
	check(_packet(-1).marks[0] == mode.depot and _packet(-1).carrier == -1, "neutral")
	rival.body.yaw = PI
	room.pings.smoke = func(_from, _to): return true
	_advance(Escape.REFRESH)
	check(_packet(1).marks[0] == mode.depot, "smoke")
	room.pings.smoke = Callable()
	rival.body.pitch = 1.4
	_advance(Escape.REFRESH)
	check(_packet(1).marks[0] == mode.depot, "vertical cone")
	rival.body.pitch = 0
	_advance(Escape.REFRESH)
	var sighting := runner.body.position
	check(_packet(1).marks[0] == sighting and _packet(1).carrier == -1, "new sighting")
	runner.body.position = Vector3(-6.3,0,-10.5)
	rival.body.yaw = Vector2(-15.3,-10.5).angle()
	_advance(Escape.REFRESH)
	check(_packet(1).marks[0] == sighting, "factory cover")
	check(_packet(0).marks[0] == runner.body.position, "private movement")
	ours.marks[1] = Vector3(0,200,0)
	check(mode.status.marks[1] == mode.exits[0], "separate snapshots")

func _drop() -> void:
	_start()
	_grab()
	runner.body.position = mode.exits[1]
	_advance(20)
	room._die(runner, rival)
	var loose := _packet(0)
	check(loose.stage == Plan.DROPPED and loose.progress == 0 and loose.total == 0, "intercept during pickup")
	check(loose.marks[0].distance_to(mode.exits[1]) < .02 and loose.until == room.tick + Escape.HOLD, "gallery floor")
	check(room.scores == [0,0] and loose.points[rival.slot] == 1, "interception credit only")
	rival.body.position = loose.marks[0]
	_advance(HZ/3)
	check(mode.slot == rival.slot and mode.team == rival.team and mode.status.progress == 0, "other pair recovers")
	room._move_connection(2, 22)
	check(mode.slot < 0 and mode.status.stage == Plan.DROPPED, "connection migration")
	_advance(HZ/3)
	var reserve := room.suspend(22, 400)
	check(mode.slot < 0 and room.reclaim(reserve, 42, 405), "no retained carrier on reconnect")
	_advance(HZ/3)
	check(mode.slot == rival.slot, "new connection can collect")
	room.depart(42)
	check(mode.slot < 0 and mode.status.stage == Plan.DROPPED and not mode.status.points.has(rival.slot), "leave")
	room.tick = mode.status.until - 2
	_advance()
	check(mode.status.stage == Plan.DROPPED, "not early")
	_advance()
	check(mode.status.stage == Plan.DEPOT and mode.cargo == mode.depot and not mode.status.until, "return at deadline")
	_start()
	_grab()
	runner.body.position.y = -10
	room._die(runner, null)
	check(mode.status.stage == Plan.DEPOT and mode.cargo == mode.depot, "invalid fall returns")

func _exits() -> void:
	for i in 2:
		_start()
		_grab()
		runner.body.position = mode.exits[i]
		rival.body.position = mode.exits[i] + Vector3.RIGHT
		_advance(HZ)
		var contested := _packet(1)
		check(Plan.blocked(contested.stage) and Plan.site(contested.stage) == i and contested.progress == 0, "block exit")
		rival.body.position = Vector3(16,0,0)
		_advance(HZ)
		var alarm := _packet(1)
		check(alarm.marks[0] == mode.exits[i] and alarm.carrier == -1, "public door only")
		check(alarm.progress == HZ and alarm.total == HZ * Plan.SECONDS[i], "different durations")
		rival.body.position = mode.exits[i] + Vector3.LEFT
		_advance(HZ)
		check(mode.status.progress == HZ and Plan.blocked(mode.status.stage), "contested pauses")
		runner.body.position = mode.depot
		_advance()
		check(mode.status.stage == Plan.TRANSIT and mode.status.progress == 0, "withdraw forfeits progress")
		rival.body.position = Vector3(16,0,0)
		runner.body.position = mode.exits[1-i]
		partner.body.position = mode.exits[1-i] + Vector3.RIGHT
		_advance(Plan.SECONDS[1-i] * HZ - 1)
		check(not mode.done and room.scores == [0,0], "no early finish")
		_advance()
		check(mode.done and mode.winner == 0 and room.scores == [1,0], "single extraction wins")
		check(mode.status.points[runner.slot] == 3 and mode.status.points[partner.slot] == 1, "team credit")
		_advance()
		check(mode.status.points[runner.slot] == 3 and _packet(0).carrier == -1, "no repeat")
		room.step(DT)
		check(room.phase == Rules.RESULTS and room.state().winner == 0, "standings")
	_start()
	_grab()
	runner.body.position = mode.exits[1]
	_advance(Plan.SECONDS[1] * HZ - 1)
	room.tick = room.start_tick + 300 * HZ
	room.step(DT)
	check(room.phase == Rules.RESULTS and room.state().winner == -1 and room.state().reason == Rules.TIME, "five minutes")

func _run() -> void:
	_visibility()
	_drop()
	_exits()
	if not failed:
		print("PASS escape objective checks=",checks," largest_frame=",largest," both exits, privacy, contested pickup, recovery")
	quit(int(failed))
