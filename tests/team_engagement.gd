extends SceneTree
## Use PartyMatch's own spawning, tick and damage rules. Treat a commanded
## move without sustained progress as a stall, not a deliberate firing stop.
const Room = preload("res://logic/party_match.gd")
const Wire = Room.Wire
const Board = Room.Layout
const DT := 1.0 / Wire.HZ
var room := Room.new()
var arena := 0
var failures := 0
var incidents := 0
var total_shots := 0
var elapsed := 0
var guns := [0, 0]
var first := [0, 0]
var series := 0
var extended := "--all" in OS.get_cmdline_user_args()

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Room.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	room.outgoing.connect(_listen)

func _listen(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT:
		var team := Wire.side(data[1])
		guns[team] += 1
		total_shots += 1
		if not first[team]:
			first[team] = elapsed

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL arena battle ", arena, " ", why)

func _battle() -> void:
	room.rules = Room.Rules.defaults()
	room.rules.arena = arena
	room.rules.size = 3 if series == 0 else mini(5, Board.DATA[arena].SPAWNS.size() >> 1)
	room.rules.cash = 400
	room.rules.limit = 0
	room.rules.skill = [1, 0, 2][series]
	room._rng.seed = 3071 + arena + series * 128
	for slot in Wire.TEAM_SLOTS:
		room._brains[slot]._pilot._rng.seed = 889 * arena + slot + series * 37
	room.start_tick = room.tick
	var setup := Time.get_ticks_usec()
	room._launch()
	setup = Time.get_ticks_usec() - setup
	var marks := {}
	var stalls := {}
	var longest := 0
	var left_spawn := 0
	var players := room.fighters.values()
	guns.fill(0)
	first.fill(0)
	for f: Room.Fighter in players:
		marks[f.slot] = f.body.position
		stalls[f.slot] = 0
		_check(room._brains[f.slot]._pilot.routes != null, "wrong routes")
	for i in 1750:
		elapsed = i + 1
		room.tick += 1
		room.step(DT)
		for f: Room.Fighter in players:
			var body := f.body
			var cmd := room._commands[f.slot]
			if i == 350 and body.position.distance_to(room.layout.feet(f.last_spawn)) > 2.0:
				left_spawn += 1
			if body.hp <= 0 or f.life_start == room.tick or body.position.distance_squared_to(marks[f.slot]) > .64:
				marks[f.slot] = body.position
				stalls[f.slot] = 0
			elif cmd.sprint and not cmd.move.is_zero_approx():
				stalls[f.slot] += 1
				longest = maxi(longest, stalls[f.slot])
				if stalls[f.slot] == 210:
					incidents += 1
					var brain := room._brains[f.slot]
					var pilot := brain._pilot
					print("BLOCKED map=",arena, " slot=", f.slot, " at=",body.position,
							" goal=",pilot._destination," point=",pilot._lanes.get_point_position(pilot._path[pilot._leg])
							if pilot._leg < pilot._path.size() else pilot._destination)
			else:
				stalls[f.slot] = 0
	_check(guns.min() > 0 and first.max() <= 1050, "teams did not meet")
	_check(room.scores[0] + room.scores[1] > 0, "no kills")
	_check(left_spawn >= players.size() * 0.6, "failed to leave base")
	_check(longest < 210, "stalled for 3 seconds")
	print("BATTLE map=",arena," skill=", room.rules.skill," setup_us=",setup," left=", left_spawn," fire_ticks=", first,
		" shots=",guns," score=",room.scores," max_stall_ticks=",longest)
	room._reset_round()

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	arena += 1
	_battle()
	if arena < Board.LAB:
		return false
	if extended and series < 2:
		series += 1
		arena = 0
		return false
	if not failures:
		print("PASS TEAM BATTLES maps=",arena," runs=",arena * (series + 1)," shots=",total_shots," stalls=",incidents)
	quit(1 if failures else 0)
	return false
