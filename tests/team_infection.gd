extends SceneTree
## The fixture supplies mode kits. AI issues movement and combat inputs only.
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
var maps := [Board.FACTORY, Board.SITE_B, Board.TERMINAL, Board.ROOFS, Board.LAB]
var index := -1
var battles := 0
var encounters := 0
var attacks := 0
var conversions := 0
var covered := false

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	room.set_smoke_test(_smoke)
	room.outgoing.connect(_listen)

func _listen(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Room.Wire.Kind.SHOT:
		attacks += 1

func _smoke(_a: Vector3, _b: Vector3) -> bool:
	return covered

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 15:
			printerr("FAIL infection arena=",arena," ",why)

func _kit(f: Match.Fighter) -> void:
	f.body.equip_fixed(Match.Ballistics.BLADE if f.team else 1, f.team == 0)
	if f.team:
		f.body.hp = 125
	room._brains[f.slot]._pilot._rng.seed = 1101 + f.slot + arena

func _fixture() -> void:
	var player := room._create_fighter(10, 0)
	var guard := room._create_fighter(-2, 1)
	var hunter := room._create_fighter(-31, 30)
	var wing := room._create_fighter(-32, 31)
	_check(not room.bot_melee(wing.slot), "granted a knife")
	for f in [guard, hunter, wing]:
		_kit(f)
	var goals := Board.objectives(arena)
	covered = true
	_check(tactics.infection(1, true) == 2, "wrong hunter count")
	var first := room._brains[30].task.point
	var second := room._brains[31].task.point
	_check(first != second, "hunters took same route")
	player.body.position = goals.a
	_check(tactics.infection(0, false) == 1, "wrong survivor count")
	_check(room._brains[1].task.point == goals.a, "survivor did not group around human")
	player.body.position = goals.b
	_check(tactics.infection(1, true) == 2 and room._brains[30].task.point == first \
			and room._brains[31].task.point == second, "tracked a hidden player")
	_check(room.bot_mark(1, goals.yellow, 1.25, 2) == 2, "hunters refused marker")
	_check(tactics.infection(1, true) == 0 and room._brains[30].task.role == &"mark", "overrode allied mark")
	room.bot_clear_order(30)
	room.bot_clear_order(31)
	tactics.infection(1, true, goals.a)
	_check(room._brains[30].task.point == goals.a, "ignored reported rally")
	guard.team = 1
	room.bot_team_changed(guard)
	_kit(guard)
	_check(tactics.infection(1, true) == 3 and room._brains[1].melee_only, "late conversion")
	_check(room._brains[1].task.role == &"attack", "defensive order leaked through conversion")
	guard.team = 0
	room.bot_team_changed(guard)
	_kit(guard)
	covered = false
	room._start_life(guard, guard.last_spawn, Vector3.ZERO, 0.0)
	_kit(guard)
	room._start_life(hunter, hunter.last_spawn, Vector3(3, 0, 0), PI)
	_kit(hunter)
	tactics.infection(0, false, Vector3.ZERO)
	for i in 12:
		room._move(guard, DT)
	_check(room.bot_has_contact(guard.slot), "guard did not see hunter")
	tactics.infection(0, false, Vector3.ZERO)
	var alarm := room._brains[1].task.alert
	_check(alarm.distance_to(hunter.body.position) < 0.01, "no retreat from visible threat")
	covered = true
	hunter.body.position.x += 1.5
	for i in 35:
		room._move(guard, DT)
	tactics.infection(0, false, Vector3.ZERO)
	_check(room._brains[1].task.alert == alarm and guard.body.position.x < -0.75, "tracked hidden threat or failed retreat")
	covered = false
	room._reset_round()

func _battle() -> void:
	for team in 2:
		for i in 3:
			var slot: int = team * Match.Wire.TEAM_SIZE + i
			var f := room._create_fighter(-1 - slot, slot)
			_kit(f)
	var before := attacks
	var shifts := 0
	for i in 1050:
		room.tick += 1
		if i % 35 == 0:
			tactics.infection(1, true)
			tactics.infection(0, false)
		room.step(DT)
		for f: Match.Fighter in room.fighters.values():
			if f.body.hp <= 0 and f.respawn > 0.0:
				if f.team == 0:
					f.team = 1
					room.bot_team_changed(f)
					shifts += 1
				f.respawn = 0
				f.eliminated = true
		if room.scores[0] == 3 or shifts == 3:
			break
	var kills := room.scores[0] + room.scores[1]
	conversions += shifts
	_check(attacks > before and kills > 0, "teams did not engage")
	print("INFECTION arena=",arena," attacks=",attacks-before," rounds=",room.scores," conversions=",shifts)
	encounters += kills
	battles += 1
	room._reset_round()

func _setup() -> void:
	room.rules = Room.Rules.defaults()
	room.rules.bots = false
	room.rules.arena = arena
	room.rules.minutes = 5
	room.rules.limit = 0
	room._rng.seed = 28 + arena
	room.start_tick = room.tick
	room._launch()
	tactics = Tactics.new(room, arena)

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	if index >= 0:
		if index == 0:
			_fixture()
			_setup()
		_battle()
	index += 1
	if index < maps.size():
		arena = maps[index]
		_setup()
		return false
	if not errors:
		print("PASS TEAM INFECTION checks=",checks," battles=",battles," shots=",attacks," kills=",encounters," conversions=",conversions)
	quit(1 if errors else 0)
	return false
