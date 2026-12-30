extends RefCounted
## A room calls this at ~2 Hz and on a change of objective. Read only allies,
## published map positions and a runner's own confirmed sightings. The mode
## retains authority over equipment, damage, ownership and scoring.
const Match = preload("res://logic/team_match.gd")
const Board = Match.Board
const DIRECT := 70
const DUTY := 45
const FREE := 25
const TTL := 1.25

var _room: Match
var _goals: Dictionary
var _search: Dictionary[int, Vector2i] = {}
var _assigned: Dictionary[int, Dictionary] = {}
var _progress: Dictionary[int, Dictionary] = {}

func _init(room: Match, arena_id: int) -> void:
	_room = room
	_goals = Board.objectives(arena_id)

func _base(team: int) -> Vector3:
	return _goals.red if team == 0 else _goals.yellow

func _squad(team: int) -> Array[Match.Fighter]:
	var result: Array[Match.Fighter] = []
	if team not in [0, 1] or _goals.is_empty():
		return result
	for f: Match.Fighter in _room.fighters.values():
		if f.team == team and f.bot and not f.eliminated and f.body.hp > 0:
			result.append(f)
	result.sort_custom(func(a: Match.Fighter, b: Match.Fighter) -> bool: return a.slot < b.slot)
	return result

func _ally(team: int, slot := -1) -> Match.Fighter:
	for f: Match.Fighter in _room.fighters.values():
		if f.team != team or f.eliminated or f.body.hp <= 0:
			continue
		if (slot == -1 and not f.bot) or slot == f.slot:
			return f
	return null

func _tell(f: Match.Fighter, point: Vector3, job: StringName, priority: int, watch := Vector3.INF) -> bool:
	var task := _room._brains[f.slot].task
	# A carrier can become an escort immediately. Do not cancel a newer
	# instruction from the mode itself or an allied player's mark.
	if task.priority > priority and _assigned.has(f.slot):
		var last := _assigned[f.slot]
		if f.life == last.life and task.role == last.role and task.point == last.point \
				and task.priority == last.priority and task.watch == last.watch:
			_room.bot_clear_order(f.slot)
	if not _room.bot_order(f.slot, point, priority, TTL, job, watch):
		return false
	_assigned[f.slot] = {"life": f.life, "role": job, "point": point, "priority": priority, "watch": watch}
	return true

func _post(f: Match.Fighter, point: Vector3, index: int, spacing := 1.65) -> Vector3:
	# Spread defenders down different surveyed approaches to the objective.
	# An arbitrary radial offset could send a guard through a wall or floor.
	if index == 0:
		return point
	var graph := _room._brains[f.slot]._pilot._lanes
	var node := graph.get_closest_point(point)
	var base := graph.get_point_position(node)
	var exits := graph.get_point_connections(node)
	if exits.is_empty() or point.distance_squared_to(base) > 9.0:
		return point
	var next := graph.get_point_position(exits[(index - 1) % exits.size()])
	var distance := spacing * (1 + (index - 1) / exits.size())
	return base.move_toward(next, distance)

func _view(f: Match.Fighter, post: Vector3, toward: Vector3) -> Vector3:
	var graph := _room._brains[f.slot]._pilot._lanes
	var path := graph.get_id_path(graph.get_closest_point(post), graph.get_closest_point(toward))
	for id in path:
		var point := graph.get_point_position(id)
		if point.distance_squared_to(post) > 2.25:
			return point
	return toward

func _hunt(f: Match.Fighter, index: int, rally: Vector3) -> bool:
	if not _room.bot_melee(f.slot):
		return false
	var patrol := [_goals.center, _goals.a, _base(1 - f.team), _goals.b]
	var current := _search.get(f.slot, Vector2i(-1, 0)) as Vector2i
	var step := current.y
	if current.x != f.life:
		step = (index + f.deaths) % patrol.size()
	elif _room.bot_at_goal(f.slot) and _room._brains[f.slot].task.role == &"attack":
		step = (step + 1) % patrol.size()
	_search[f.slot] = Vector2i(f.life, step)
	# One hunter checks a reported position while others sweep the flanks.
	var goal: Vector3 = rally if index == 0 and rally.is_finite() else patrol[step]
	return _tell(f, goal, &"attack", FREE)

func infection(team: int, infected: bool, rally := Vector3.INF) -> int:
	var squad := _squad(team)
	if squad.is_empty():
		return 0
	var count := 0
	var meeting := rally
	if not infected and not meeting.is_finite():
		var human := _ally(team)
		meeting = human.body.position if human else _goals.center
	var directions := [_base(1 - team), _goals.a, _goals.b, _base(team)]
	for i in squad.size():
		var f := squad[i]
		if infected:
			count += int(_hunt(f, i, rally))
			continue
		_room.bot_melee(f.slot, false)
		var post := _post(f, meeting, i)
		var watch := _view(f, post, directions[i % directions.size()])
		count += int(_tell(f, post, &"hold", FREE, watch))
		if _room.bot_has_contact(f.slot):
			var brain := _room._brains[f.slot]
			var near := brain._last_seen
			if near.is_finite() and near.distance_squared_to(f.body.position) < 25.0:
				# Retreat from the last visible threat while still covering
				# the group. No tracking after that threat leaves sight.
				brain.task.avoid(f.body.position, near, 3.8, 0.8)
	return count

func _watch_progress(f: Match.Fighter) -> void:
	var cmd := _room._commands[f.slot]
	if not cmd.sprint or cmd.move.is_zero_approx() or _room.bot_has_contact(f.slot) \
			or _room.bot_at_goal(f.slot) or _room._brains[f.slot].task.remaining > 0.0:
		_progress.erase(f.slot)
		return
	var last: Dictionary = _progress.get(f.slot, {})
	if last.is_empty() or f.life != last.life or _room.tick - last.sample > Match.Wire.HZ \
			or f.body.position.distance_squared_to(last.position) >= 0.64:
		last = {"life": f.life, "position": f.body.position, "since": _room.tick}
		_progress[f.slot] = last
	last.sample = _room.tick

func stranded(team: int) -> PackedInt32Array:
	# Report candidates only. The mode still has to verify a clear, distant
	# gate and relocate the same life without granting a kill or an assist.
	var result := PackedInt32Array()
	for f in _squad(team):
		var last: Dictionary = _progress.get(f.slot, {})
		if not last.is_empty() and f.life == last.life and _room.tick - last.sample <= Match.Wire.HZ \
				and _room.tick - last.since >= 3 * Match.Wire.HZ \
				and f.body.position.distance_squared_to(last.position) < 0.64 and not _room.bot_has_contact(f.slot):
			result.append(f.slot)
	return result

func wave(team: int, at: Vector3) -> int:
	if not at.is_finite():
		return 0
	var squad := _squad(team)
	var count := 0
	for i in squad.size():
		var f := squad[i]
		# The gate determines the approach. A shield carrier closes first,
		# while the support gun sets up further back on the same lane.
		var support := f.body.weapon == Match.Ballistics.RIVET
		var shield := f.body.armor > 0 and not support
		var post := _post(f, at, 0 if shield else i % 5, 1.4)
		if not _tell(f, post, &"attack", DUTY, _view(f, post, at)):
			continue
		var pilot := _room._brains[f.slot]._pilot
		pilot.hold_range = 21.0 if support else (7.5 if shield else 13.0)
		_watch_progress(f)
		count += 1
	return count
