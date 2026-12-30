extends SceneTree
## Walk the actual squad pilot from the spawn bays, on the real collision
## layers. The opposite side is intentionally empty so fighting cannot mask
## a stalled route. --all exercises every lane from every start.
const Match = preload("res://logic/team_match.gd")
const Board = Match.Board
const Runner = Match.Runner
const Brain = Match.Brain
const DT := 1.0 / Match.Wire.HZ

class Course extends Match:
	var board := Board.new()
	func _ready() -> void:
		super._ready()
		add_child(board)
	func _spawn(f: Fighter) -> void:
		var half := board.team_spawn_count() >> 1
		var point := f.team * half + (f.slot % Wire.TEAM_SIZE) % half
		f.body.world_mask(Board.mask(board.arena))
		_start_life(f, point, board.feet(point), board.yaw(point))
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
var arena := 0
var all := "--all" in OS.get_cmdline_user_args()
var empty: Array[Runner] = []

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
		if failures < 40:
			printerr("FAIL team lanes map=", arena, " ", why)

func _one(actor: Runner, brain: Brain, start: int, role: int) -> void:
	actor.reset(room.board.feet(start))
	actor.yaw = room.board.yaw(start)
	brain.reset(0, 0, 1, arena)
	brain.set_routes(room._routes, start, role, 0)
	var checkpoint := actor.position
	var stalled := 0
	var reached := false
	for i in 2000:
		var cmd := brain.decide(actor, empty, empty, DT, room._commands[0])
		actor.run_tick(cmd, DT, room._sound)
		if brain._leg >= brain._lane.size():
			reached = true
			break
		if actor.position.distance_squared_to(checkpoint) > 0.64:
			checkpoint = actor.position
			stalled = 0
		else:
			stalled += 1
			longest = maxi(longest, stalled)
		if stalled > 210 or not room.board.contains(actor.position) or actor.position.y < -7.0:
			break
	checks += 1
	var pilot := brain._pilot
	if not reached:
		_check(false, "start=%d route=%d feet=%s leg=%d goal=%s stalled=%d sub=%d/%d" % [
				start, role, actor.position, brain._leg, brain._lane[brain._leg], stalled,
				pilot._leg, pilot._path.size()])

func _arena() -> void:
	var red := room._create_fighter(-1, 0)
	var yellow := room._create_fighter(-31, Match.Wire.TEAM_SIZE)
	var brain := room._brains[0]
	var other := room._brains[yellow.slot]
	_check(brain._pilot.routes == other._pilot.routes and brain._pilot.routes == room._routes, "shared graph")
	var graph := room._routes.graph
	for key in ["center", "a", "b", "red", "yellow"]:
		var goal: Vector3 = room._routes.goals[key]
		var point := graph.get_closest_point(goal)
		_check(graph.get_point_position(point).distance_to(goal) < 0.05, "missing " + key)
		_check(not graph.get_id_path(0, point).is_empty(), "isolated " + key)
	var options := room._routes.approaches
	for start in options.size():
		if not all and start != 0 and start != room.board.team_spawn_count() >> 1:
			continue
		for role in options[start].size():
			_one(red.body, brain, start, role)
	_roster(red, yellow)
	print("LANES map=",arena," vertices=",graph.get_point_count()," runs=",checks," errors=",failures)

func _roster(red: Match.Fighter, yellow: Match.Fighter) -> void:
	var observer := room._brains[red.slot]
	var center: Vector3 = room._routes.goals.center
	red.body.reset(center + Vector3.LEFT)
	yellow.body.reset(center + Vector3.RIGHT)
	room._refresh_contacts()
	observer._scan_enemies(red.body, room._sides[1].alive, room._sides[0].alive)
	_check(observer._focus == yellow.body, "missed opponent")
	yellow.team = 0
	room.bot_team_changed(yellow)
	room._refresh_contacts()
	_check(not observer._focus and not observer._last_seen.is_finite(), "retained former enemy")
	_check(room._sides[0].alive.size() == 2 and room._sides[1].alive.is_empty(), "wrong side")
	_check(room._brains[yellow.slot]._lane[0] == center, "returned to old spawn after transfer")
	var late := room._create_fighter(-32, Match.Wire.TEAM_SIZE + 1)
	room._refresh_contacts()
	_check(room._sides[1].alive.has(late.body), "missed late opponent")
	room._detach_fighter(late)
	late.body.free()
	room._refresh_contacts()
	_check(room._sides[1].alive.is_empty(), "kept departed opponent")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	if arena > 0:
		_arena()
	arena += 1
	if arena <= Board.LAB:
		room.load_map(arena)
		_check(not room._brains[0]._pilot.routes, "retained graph on map change")
		return false
	if not failures:
		print("PASS TEAM LANES paths=",checks," longest pause ticks=",longest)
	quit(1 if failures else 0)
	return false
