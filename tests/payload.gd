extends SceneTree
## The timing cases place human defenders on fixed marks. A separate match at
## the end uses real bot decisions, gunfire and physics on the terminal floor.
const Room = preload("res://logic/party_match.gd")
const Rules = Room.Rules
const Wire = Room.Wire
const Lobby = preload("res://logic/party_wire.gd")
const Cargo = preload("res://logic/payload_match.gd")
const DT := 1.0 / Wire.HZ
const DURATION := 180 * Cargo.HZ
var room := Room.new()
var mode: Cargo
var scene := 0
var checks := 0
var failures := 0
var packets := 0
var shots := 0
var contested := 0
var moving := 0
var messages := 0
var runs := 0
var extended := "--all" in OS.get_cmdline_user_args()

func _initialize() -> void:
	root.add_child(room)
	room.outgoing.connect(_listen)
	room.changed.connect(_message)

func _message() -> void:
	messages += 1

func _listen(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT:
		shots += 1

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 15:
			printerr("FAIL payload ",scene," tick=",room.tick," ",why)

func _step(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _state() -> Dictionary:
	var parts := Lobby.packets(room.state())
	_check(parts.size() == 1, "fragmented lobby")
	var state := Lobby.state(parts[0], room.host)
	_check(state.has("objective") and state.objective.stage == mode.attack + 1, "missing objective")
	_check(state.objective.marks.size() == 2 and state.objective.marks[0] == mode.cargo,
			"cart marker not synchronized")
	_check(state.objective.total == roundi(mode.path_length * 100)
			and state.objective.progress == roundi(mode._distance(mode.attack) * 100), "progress units")
	packets += 1
	return state

func _place(f: Room.Fighter, at: Vector3) -> void:
	f.body.position = at
	f.body.velocity = Vector3.ZERO

func _park() -> void:
	for f: Room.Fighter in room.fighters.values():
		var i := f.slot % Wire.TEAM_SIZE + f.team * 3
		_place(f, Vector3(i * 2.0 - 5.0, 0, 10.35))

func _start() -> void:
	for peer in room.members.keys():
		room.depart(peer)
	room._rng.seed = 7213
	_check(room.admit(100, "Первый") == 1, "host")
	var rules := Rules.preset(Rules.PAYLOAD)
	_check(Rules.valid(rules) and Rules.capacity(rules) == 6 and rules.bots, "card")
	_check(room.act(100, "config", rules).is_empty(), "configuration")
	for i in range(1, 6):
		_check(room.admit(100 + i, "Гость %d" % i) == i + 1, "full roster")
		_check(room.act(100 + i, "ready", {"ready": true}).is_empty(), "ready")
	_check(not room.admit(107, "Лишний"), "seventh player")
	_check(room.act(100, "start", {}).is_empty(), "launch")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(mode and room.fighters.size() == 6 and room.layout.arena == Room.Layout.TERMINAL, "wrong scenario")
	for f: Room.Fighter in room.fighters.values():
		_check(not f.bot and f.body.weapon == 1 and f.body.has_weapon(Room.Ballistics.PISTOL)
				and f.body.credits == 0, "kit")
	_check(not room.buy(room.fighters[100], Wire.buy(room.fighters[100].life, 2)), "shop available")
	_check(room._seconds == 180 and room.scores == [0, 0] and mode.status.until == room.tick + DURATION, "clock")
	_check(mode._threshold.size() == 3 and mode._threshold.back() == ceili(mode.path_length * 70 / 1.8),
			"length or checkpoints")
	var state := _state()
	_check(state.objective.title == "Груз 1/2" and mode.cargo == mode._path.front(), "start marker")
	_park()

func _escort(count: int, two := false) -> void:
	var side := mode.attack
	var first := room.fighters[100 + side]
	var previous: int = room.scores[side]
	var start := mode.travel[side]
	for tick in count:
		if room.phase != Rules.LIVE or mode.changing:
			_check(false, "early result")
			return
		var point := mode.cargo
		_place(first, point)
		if two:
			_place(room.fighters[102 + side], point + Vector3.BACK * 0.8)
		_step()
		_check(mode.travel[side] == start + tick + 1, "cart speed or blocked passage")
		if mode.changing:
			break
		_check(point.distance_to(mode.cargo) <= Cargo.SPEED * DT + 0.00001, "cut a corner")
		if previous != room.scores[side]:
			previous = room.scores[side]
			_check(mode.travel[side] == mode._threshold[previous - 1], "wrong checkpoint tick")
			var state := _state()
			_check(state.objective.marks[1] == mode._checkpoints[mini(2, previous)], "next checkpoint")
		if tick % 137 == 0:
			_state()

func _timeout() -> void:
	# Leave the protected area and skip idle waiting. Still run the actual
	# final simulation tick, including the last contact and winner checks.
	_park()
	room.tick = mode.status.until - 1
	_step()

func _changeover() -> void:
	_check(mode.changing and mode.attack == 1 and room.phase == Rules.LIVE, "missing turnaround")
	var state := _state()
	_check(state.objective.title == "Смена" and state.objective.until == room.tick + Cargo.TURN, "pause")
	_check(mode.cargo == Room.Layout.objectives(room.layout.arena).yellow and mode.status.progress == 0,
			"second side did not start at yellow")
	for f: Room.Fighter in room.fighters.values():
		_check(mode.frozen(f) and f.body.hp == 100 and f.body.ammo() == Room.Ballistics.capacity(1)
				and ((f.body.position.x < 0.0) == (f.team == 0)), "pause spawn or kit")
	var red := room.fighters[100]
	var at := red.body.position
	var cmd := Room.Command.new()
	cmd.move.x = 1.0
	cmd.shoot = true
	red.queue.append({"cmd": cmd, "seq": 1, "seen": room.tick})
	room._apply_hit(room.fighters[101], red, 30, 0, Vector3.ZERO)
	_step(Cargo.TURN - 1)
	_check(red.ack == 1 and red.queue.is_empty() and red.body.position == at and red.body.hp == 100,
			"inputs or damage during pause")
	_check(mode.changing and not mode.travel[1], "early restart")
	_step()
	_check(not mode.changing and mode.status.frozen == 0 and mode.status.title == "Груз 2/2", "late restart")
	_park()
	runs += 1

func _zone() -> void:
	_start()
	var driver := room.fighters[100]
	var guard := room.fighters[101]
	_place(driver, mode.cargo + Vector3.BACK * 3.05)
	_place(guard, mode.cargo)
	_step(75)
	_check(mode.motion == Cargo.Motion.WAIT and mode.travel[0] == 0 and mode.status.points[guard.slot] == 0,
			"uncontested defense earned points")
	_park()
	_escort(141, true)
	_check(absf(mode._distance(0) - 141.0 * 1.8 / 70) < 0.001 and mode.status.points[0] == 2
			and mode.status.points[1] == 2, "multiple escorts or award")
	_park()
	_place(driver, mode.cargo)
	_place(guard, Vector3(-18.30, 0, -1.62))
	_check(guard.body.position.distance_to(mode.cargo) < 3.0, "wall fixture")
	_step()
	_check(mode.motion == Cargo.Motion.PUSH, "guard stopped cart through steel")
	_place(guard, mode.cargo + Vector3.BACK * 0.8)
	_step(71)
	_check(mode.motion == Cargo.Motion.BLOCK and mode.travel[0] == 142, "defender did not block")
	_check(_state().objective.points[guard.slot] == 1 and mode.status.points[0] == 2, "block credit")
	room._apply_hit(driver, guard, 200, 0, driver.body.eye())
	_step()
	_check(driver.kills == 1 and room.scores == [0, 0] and mode.travel[0] == 143, "frag changed score")
	var key := room.suspend(100, 500)
	var saved := mode.cargo
	_step(15)
	_check(key < 0 and mode.cargo == saved, "absent defender counted")
	_check(room.reclaim(key, 150, 1000) and _state().objective.points[0] == 2, "return credit")
	_step()
	_check(mode.travel[0] == 144, "did not resume escort")
	room.depart(150)
	_check(room._active_bot(0) != null and mode.status.points[0] == 0 and mode._serving[0] == 0,
			"replacement inherited time")

func _delivered() -> void:
	_start()
	var ticks: int = mode._threshold.back()
	_step(44)
	_escort(ticks)
	_changeover()
	_check(room.scores == [3, 0] and mode.status.until == room.tick + ticks + 44, "reference clock")
	_escort(ticks)
	var state := _state()
	_check(state.phase == Rules.RESULTS and state.winner == 1 and state.red == 3 and state.yellow == 3,
			"faster delivery")
	_check("быстрее" in state.objective.reason and room.fighters.is_empty(), "finish reason or actors")
	_check(mode.elapsed[0] - mode.elapsed[1] == 44, "timer drift on reverse")

func _last_tick() -> void:
	_start()
	var ticks: int = mode._threshold.back()
	_escort(ticks)
	_changeover()
	_escort(ticks - 1)
	_check(room.phase == Rules.LIVE and room.tick + 1 == mode.status.until, "short final tick")
	_escort(1)
	var state := _state()
	_check(state.phase == Rules.RESULTS and state.winner == -1 and state.objective.title == "Ничья",
			"last tick tie")
	for i in range(1, 6):
		_check(room.act(100 + i, "again", {}).is_empty(), "vote")
	_check(room.act(100, "again", {}).is_empty(), "rematch")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(room.scores == [0, 0] and mode.attack == 0 and not mode.changing and mode.travel == [0, 0],
			"previous run carried over")

func _partial() -> void:
	_start()
	var ticks: int = mode._threshold[0] + 42
	_escort(ticks)
	_timeout()
	_changeover()
	_check(mode.status.until - room.tick == DURATION, "shortened second attempt after partial")
	_step(20)
	_escort(ticks)
	_check(room.phase == Rules.LIVE, "equal distance ended second leg")
	_escort(1)
	var state := _state()
	_check(state.phase == Rules.RESULTS and state.winner == 1 and room.scores == [1, 1]
			and "дальше" in state.objective.reason, "partial distance not compared")
	_start()
	_escort(105)
	_timeout()
	_changeover()
	_step(40)
	_escort(105)
	_timeout()
	state = _state()
	_check(state.winner == 0 and "быстрее" in state.objective.reason, "partial time not compared")
	_start()
	_timeout()
	_changeover()
	_timeout()
	_check(room.phase == Rules.RESULTS and _state().winner == -1, "empty draw")

func _messages() -> void:
	_start()
	messages = 0
	for tick in Cargo.HZ:
		var offset := Vector3.ZERO if tick % 2 == 0 else Vector3.BACK * 3.05
		_place(room.fighters[100], mode.cargo + offset)
		_step()
	_check(mode.travel[0] == 35 and messages <= 6, "zone edge spam")
	var saved := mode.cargo
	_park()
	_step(Cargo.NOTICE)
	var state := _state()
	_check(state.objective.marks[0] == saved and "ждёт" in state.objective.detail, "last motion missed")
	for peer in room.members.keys():
		room.depart(peer)
	_check(room.admit(100, "Первый") == 1, "solo host")
	_check(room.act(100, "config", Rules.preset(Rules.PAYLOAD)).is_empty(), "solo setup")
	_check(room.act(100, "start", {}).is_empty(), "solo launch")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	state = _state()
	var bots := 0
	for row in state.players:
		bots += int(row.id == 0)
	_check(bots == 5 and room.fighters.size() == 6 and not room.fighters[100].bot, "vacancies")
	var snapshot := Wire.state(room.tick, room.fighters.values(), room.scores)
	_check(Wire.players(snapshot, true).size() == 6, "mixed snapshot")

func _battle() -> void:
	for peer in room.members.keys():
		room.depart(peer)
	room.rules = Rules.preset(Rules.PAYLOAD)
	room._rng.seed = 319
	for slot in Wire.TEAM_SLOTS:
		room._brains[slot]._pilot._rng.seed = 188 + 391 * slot
	room._launch()
	mode = room.variant
	var duration := DURATION * 2 + Cargo.TURN + 2 if extended else 45 * Cargo.HZ
	for i in duration:
		_step()
		if mode.motion == Cargo.Motion.BLOCK:
			contested += 1
		if mode.motion == Cargo.Motion.PUSH:
			moving += 1
		if room.phase == Rules.RESULTS:
			break
	_check(shots > 10 and contested > 0 and moving > 0, "no actual exchange at the cargo")
	if extended:
		_check(room.phase == Rules.RESULTS and mode.attack == 1 and mode.travel.min() > 0, "bots did not finish")
	print("CARGO arrived_ticks=", mode.elapsed, " travel_ticks=", mode.travel, " score=", room.scores)

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	scene += 1
	match scene:
		1: _zone()
		2: _delivered()
		3: _last_tick()
		4: _partial()
		5: _messages()
		6: _battle()
		_:
			if not failures:
				print("PASS PAYLOAD checks=", checks, " states=", packets, " reverse=", runs,
						" contested_ticks=", contested, " moving_ticks=", moving, " shots=", shots)
			quit(1 if failures else 0)
	return false
