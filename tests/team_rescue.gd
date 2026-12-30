extends SceneTree
## The AI can approach and guard a downed runner. Medical state, interruption
## on damage, and the 2.5 s revival timer are authoritative mode decisions.
const Tactics = preload("res://logic/team_tactics.gd")
const Match = Tactics.Match
const Board = Tactics.Board
const Lab = Match.Routes.Lab
const Room = preload("res://logic/party_match.gd")
const DT := 1.0 / Match.Wire.HZ
var room := Room.new()
var tactics: Tactics
var errors := 0
var checks := 0
var started := false
var group: Array[Room.Fighter] = []
var down: Room.Fighter

func _initialize() -> void:
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 15:
			printerr("FAIL rescue ", why)

func _place(f: Room.Fighter, at: Vector3) -> void:
	room._start_life(f, f.last_spawn, at, 0)
	room._brains[f.slot]._pilot._rng.seed = 420 + f.slot

func _test() -> void:
	down = room._create_fighter(42, 3)
	_place(down, Lab.SITES.A)
	down.body.hp = 0
	down.eliminated = true
	for i in 3:
		group.append(room._create_fighter(-1 - i, i))
	_place(group[0], Lab.SITES.B)
	_place(group[1], Lab.SITES.C)
	_place(group[2], Lab.EXIT)
	var target := down.body.position
	_check(tactics.rescue(0, target, down.slot) == 3, "missing rescue party")
	_check(tactics.rescuer(0) == 1 and tactics.rescuer(1) < 0, "wrong or cross-team medic")
	_check(room._brains[0].task.role == &"hold" and room._brains[2].task.role == &"hold", "lack of cover")
	_check(room._brains[0].task.point != room._brains[2].task.point, "guards stacked")
	# Passing the casualty should not steal another bot's in-progress action.
	_place(group[0], target)
	tactics.rescue(0, target, down.slot)
	_check(tactics.rescuer(0) == 1, "medic changed on approach")
	_place(group[0], Lab.SITES.B)
	var held := 0
	for i in 840:
		room.tick += 1
		if i % 35 == 0:
			tactics.rescue(0, target, down.slot)
		room.step(DT)
		var slot := tactics.rescuer(0)
		_check(slot == 1, "assignment expired mid-rescue")
		if room.bot_at_goal(slot) and not room.bot_has_contact(slot):
			held += 1
		else:
			held = 0
		if held == 175:
			break
	_check(held == 175 and down.body.hp == 0 and not room._commands[1].interact, "timed action or unearned revival")
	room._die(group[1], null)
	_check(tactics.rescuer(0) == -1, "dead medic retained action")
	_check(tactics.rescue(0, target, down.slot) == 2, "replacement medic")
	var next := tactics.rescuer(0)
	_check(next == 0 or next == 2, "no replacement")
	_check(room.bot_order(next, Lab.EXIT, 90, 2.0, &"carry"), "mode override")
	_check(tactics.rescue(0, target, down.slot) == 1 and tactics.rescuer(0) != next, "ignored stronger order")
	tactics.rescue(0, Vector3.INF)
	_check(tactics.rescuer(0) == -1 and room._brains[next].task.priority == 90, "cancelled other command")
	room.bot_clear_order(next)
	tactics.rescue(0, target, next)
	_check(tactics.rescuer(0) >= 0 and tactics.rescuer(0) != next, "wounded bot revived itself")
	var medic := group[tactics.rescuer(0)]
	medic.team = 1
	room.bot_team_changed(medic)
	_check(tactics.rescuer(0) == -1 and tactics.rescue(0, target, next) == 0, "converted bot retained aid role")

func _physics_process(_dt: float) -> bool:
	if not started:
		started = true
		room.rules = Room.Rules.defaults()
		room.rules.arena = Board.LAB
		room.rules.bots = false
		room.rules.minutes = 5
		room._rng.seed = 602
		room._launch()
		tactics = Tactics.new(room, Board.LAB)
		return false
	_test()
	if not errors:
		print("PASS TEAM RESCUE checks=",checks," route, 175 stationary ticks, protection, succession, conversion")
	quit(1 if errors else 0)
	return false
