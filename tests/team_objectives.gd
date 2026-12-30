extends SceneTree
## A bot receives one objective, no waypoint list and no player contacts.
## Walk every base and branch in both directions, including both floors.
const Match = preload("res://logic/team_match.gd")
const Board = Match.Board
const Lab = Match.Routes.Lab
const DT := 1.0 / Match.Wire.HZ

class Course extends Match:
	var board := Board.new()
	func _ready() -> void:
		super._ready()
		add_child(board)
	func _spawn(f: Fighter) -> void:
		f.body.world_mask(Board.mask(board.arena))
		var at := board.feet(0) if board.arena != Board.FULL else Bases.feet(0, 0)
		_start_life(f, 0, at, 0.0)
	func load_map(id: int) -> void:
		for f: Fighter in fighters.values():
			f.body.free()
		fighters.clear()
		_invalidate_contacts()
		board.configure(id, false)
		_shot_ray.collision_mask = Board.mask(id)
		configure_bots(1, id, board)

var room := Course.new()
var checks := 0
var failures := 0
var longest := 0
var slowest := 0
var arena := -1
var all := "--all" in OS.get_cmdline_user_args()
var actor: Match.Fighter

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		if failures < 30:
			printerr("FAIL team objectives map=", arena, " ", why)

func _walk(at: Vector3, goal: Vector3, role: StringName) -> void:
	var body := actor.body
	body.reset(at)
	room._setup_brain(actor, false)
	_check(room.bot_order(0, goal, 50, 60.0, role), "invalid order")
	var saved := at
	var stalled := 0
	var finished := false
	for i in 3150:
		room.tick += 1
		var cmd := room._next_command(actor, DT)
		body.run_tick(cmd, DT, room._sound)
		if room.bot_at_goal(0):
			_check(not cmd.shoot and not cmd.interact and not room.bot_has_contact(0), "false contact")
			finished = true
			slowest = maxi(slowest, i + 1)
			break
		if body.position.distance_squared_to(saved) > 0.64:
			saved = body.position
			stalled = 0
		else:
			stalled += 1
			longest = maxi(longest, stalled)
		if stalled >= 210 or body.position.y < -7.0:
			break
	checks += 1
	if not finished:
		var pilot := room._brains[0]._pilot
		_check(false, "from=%s to=%s feet=%s leg=%d/%d next=%s pause=%d" % [
				at, goal, body.position, pilot._leg, pilot._path.size(), pilot.steering_point, stalled])

func _arena() -> void:
	actor = room._create_fighter(-1, 0)
	var points := Board.objectives(arena)
	var sites := [points.center, points.a, points.b, points.red, points.yellow]
	for start in sites:
		for finish in sites:
			if start != finish and (all or start == points.red or start == points.yellow):
				_walk(start, finish, &"carry")
	if all:
		for side in 2:
			var size: int = room.board.team_spawn_count() >> 1 if arena else Match.Bases.POINTS[side].size()
			for i in size:
				var at := room.board.feet(i + side * size) if arena else Match.Bases.feet(side, i)
				_walk(at, sites[i % 3], &"use")
	if arena == Board.LAB:
		for gate: Array in Lab.WAVES:
			for mark in gate:
				_walk(mark, points.center, &"attack")
		_walk(points.center, Lab.EXIT, &"escort")
		_walk(Lab.EXIT, points.center, &"hold")
	print("ORDERS arena=",arena," routes=",checks," errors=",failures)

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	if arena >= 0:
		_arena()
	arena += 1
	if arena <= Board.LAB:
		room.load_map(arena)
		return false
	if not failures:
		print("PASS TEAM OBJECTIVES maps=",arena," paths=",checks," slowest_ticks=",slowest," max_pause=",longest)
	quit(1 if failures else 0)
	return false
