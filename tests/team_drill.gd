extends SceneTree
## Shared local fixture for objective AI. Spawn and step through PartyMatch
## on real collision layers without creating a host, peer or socket.
const Tactics = preload("res://logic/team_tactics.gd")
const Match = Tactics.Match
const Board = Tactics.Board
const Room = preload("res://logic/party_match.gd")
const DT := 1.0 / Match.Wire.HZ

var room := Room.new()
var tactics: Tactics
var errors := 0
var checks := 0
var arena := 0
var goals: Dictionary
var maps := [Board.SITE_B, Board.FACTORY, Board.MALL]
var trial := -1
var extended := "--all" in OS.get_cmdline_user_args()

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	if extended:
		maps = range(Board.LAB + 1)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 15:
			printerr("FAIL team drill map=",arena," ",why)

func _spawn(team: int, count: int) -> Array[Room.Fighter]:
	var result: Array[Room.Fighter] = []
	for i in count:
		var slot: int = team * Match.Wire.TEAM_SIZE + i
		var f := room._create_fighter(-1 - slot, slot)
		f.body.equip_fixed(1)
		room._brains[slot]._pilot._rng.seed = 190 + slot + 70 * arena
		result.append(f)
	return result

func _tick() -> void:
	room.tick += 1
	room.step(DT)

func _exercise() -> void:
	pass

func _result() -> String:
	return "drill"

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	if trial >= 0:
		_exercise()
		room._reset_round()
	trial += 1
	if trial < maps.size():
		arena = maps[trial]
		room.rules = Room.Rules.defaults()
		room.rules.arena = arena
		room.rules.bots = false
		room.rules.minutes = 15
		room.rules.limit = 0
		room._rng.seed = 420 + arena
		room.start_tick = room.tick
		room._launch()
		tactics = Tactics.new(room, arena)
		goals = Board.objectives(arena)
		return false
	if not errors:
		print("PASS TEAM ",_result()," checks=",checks," maps=",maps.size())
	quit(1 if errors else 0)
	return false
