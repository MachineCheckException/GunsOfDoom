extends SceneTree
## The four laboratory gates, side floors, a shield carrier and a support gun.
const Tactics = preload("res://logic/team_tactics.gd")
const Match = Tactics.Match
const Board = Tactics.Board
const Lab = Match.Routes.Lab
const Room = preload("res://logic/party_match.gd")
const DT := 1.0 / Match.Wire.HZ
var room := Room.new()
var tactics: Tactics
var errors := 0
var started := false
var group: Array[Room.Fighter] = []
var passages := 0
var longest := 0

func _initialize() -> void:
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	if not ok:
		errors += 1
		if errors <= 15:
			printerr("FAIL wave ", why)

func _place(gate: int) -> void:
	for i in group.size():
		var f := group[i]
		var at: Vector3 = Lab.WAVES[gate][i]
		room._start_life(f, f.last_spawn, at, atan2(-at.z, -at.x))
		f.body.equip_fixed(Room.Ballistics.RIVET if i == 2 else 1, false)
		f.body.armor = 50 if i == 1 else 0
		room._brains[f.slot]._pilot._rng.seed = 1921 + f.slot + gate

func _route(gate: int, target: Vector3) -> void:
	_place(gate)
	var reached := 0
	for i in 1155:
		if i % 35 == 0:
			_check(tactics.wave(1, target) == 3, "missing attacker")
			_check(tactics.stranded(1).is_empty(), "false stranded alert at gate " + str(gate))
		room.tick += 1
		room.step(DT)
		for j in group.size():
			var f := group[j]
			if room.bot_at_goal(f.slot):
				reached |= 1 << j
		if reached == 7:
			longest = maxi(longest, i + 1)
			break
	for j in group.size():
		var f := group[j]
		_check((reached & (1 << j)) != 0, "gate=%d target=%s slot=%d feet=%s" % [gate, target, f.slot, f.body.position])
		_check(not room._commands[f.slot].shoot and f.kills == 0 and f.body.hp == 100, "combat without enemy")
		passages += 1
	_check(group[1].body.armor == 50 and room._brains[31]._pilot.hold_range < room._brains[30]._pilot.hold_range,
			"shield role changed stats or did not lead")
	_check(group[2].body.weapon == Match.Ballistics.RIVET and room._brains[32]._pilot.hold_range > 17.0,
			"support role")

func _obstruction() -> void:
	_place(0)
	var f := group.front() as Room.Fighter
	var original := f.body.position
	var life := f.life
	var score := room.scores.duplicate()
	# Hold one runner in place and keep generating real movement orders.
	# Two resting teammates must never appear in the relocation candidates.
	for i in 9:
		room.tick += 35
		tactics.wave(1, Vector3.ZERO)
		room._next_command(f, DT)
		for j in [1, 2]:
			room._commands[group[j].slot].sprint = false
		if i <= 5:
			_check(tactics.stranded(1).is_empty(), "early obstruction")
	_check(tactics.stranded(1) == PackedInt32Array([f.slot]), "missing obstruction")
	_check(tactics.stranded(0).is_empty(), "wrong side")
	_check(f.body.position == original and f.life == life and score == room.scores, "AI changed match results")
	_place(2)
	_check(tactics.stranded(1).is_empty(), "reused a stale life")
	_check(tactics.wave(1, Vector3.INF) == 0, "nonfinite target")

func _physics_process(_dt: float) -> bool:
	if not started:
		started = true
		room.rules = Room.Rules.defaults()
		room.rules.arena = Board.LAB
		room.rules.bots = false
		room.rules.minutes = 5
		room._rng.seed = 904
		room._launch()
		tactics = Tactics.new(room, Board.LAB)
		return false
	for i in 3:
		group.append(room._create_fighter(-31 - i, 30 + i))
	for gate in Lab.WAVES.size():
		for target: Vector3 in [Lab.SITES.C, Lab.SITES.A, Lab.SITES.B]:
			_route(gate, target)
	_obstruction()
	if not errors:
		print("PASS TEAM WAVE gates=4 goals=3 runs=",passages," longest_ticks=",longest," stall report and recovery")
	quit(1 if errors else 0)
	return false
