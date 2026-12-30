extends SceneTree
## Evacuation uses the real collision layer and a five-runner fireteam.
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

func _initialize() -> void:
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 15:
			printerr("FAIL extract ", why)

func _test() -> void:
	for i in 5:
		var f := room._create_fighter(-1 - i, i)
		group.append(f)
		room._start_life(f, f.last_spawn, Lab.DEFENDERS[i], 0)
		f.body.equip_fixed(1, false)
		room._brains[i]._pilot._rng.seed = 190 + i
	_check(tactics.extract(0, Vector3.INF) == 0, "accepted an invalid exit")
	_check(tactics.rescue(0, Lab.SITES.A) == 5, "no rescue party")
	var medic := tactics.rescuer(0)
	_check(medic >= 0 and tactics.extract(0, Lab.EXIT) == 4 and tactics.rescuer(0) == medic, "abandoned rescue")
	tactics.rescue(0, Vector3.INF)
	_check(tactics.extract(0, Lab.EXIT) == 5, "incomplete group")
	_check(tactics.extract(1, Lab.EXIT) == 0, "enemy orders")
	var target := room._create_fighter(32, 30)
	room._start_life(target, target.last_spawn, Vector3(6.35, 0, 3.5), 0.0)
	target.body.hp = 300
	var together := 0
	var passed := 0
	for i in 1120:
		room.tick += 1
		if i % 35 == 0:
			_check(tactics.extract(0, Lab.EXIT) == 5, "lost a bot")
			_check(tactics.stranded(0).is_empty(), "stranded at the door")
		room.step(DT)
		var present := 0
		for f in group:
			if f.body.position.z > 14.0:
				passed |= 1 << f.slot
			if room.bot_at_goal(f.slot) and f.body.position.distance_to(Lab.EXIT) < 1.85:
				present += 1
		together = together + 1 if present == 5 else 0
		if together >= 70:
			break
	_check(passed == 31, "incomplete passage through the hall")
	_check(together >= 70, "group failed to gather")
	_check(target.body.hp < 300 or target.deaths > 0, "ignored visible enemy")
	for f in group:
		_check(f.body.position.distance_to(Lab.EXIT) < 1.85, "slot %d at %s" % [f.slot, f.body.position])

func _physics_process(_dt: float) -> bool:
	if not started:
		started = true
		room.rules = Room.Rules.defaults()
		room.rules.arena = Board.LAB
		room.rules.bots = false
		room.rules.minutes = 5
		room._rng.seed = 402
		room._launch()
		tactics = Tactics.new(room, Board.LAB)
		return false
	_test()
	if not errors:
		print("PASS TEAM EXTRACT checks=",checks," all five at exit under contact, active medic stays")
	quit(1 if errors else 0)
	return false
