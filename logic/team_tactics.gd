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
var _rescue: Dictionary[int, Dictionary] = {}
var _leaders: Array[Dictionary] = [{}, {}]
var _operators: Dictionary[int, int] = {}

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

func _ours(f: Match.Fighter) -> bool:
	if not _assigned.has(f.slot):
		return false
	var last := _assigned[f.slot]
	var task := _room._brains[f.slot].task
	return f.life == last.life and f.team == last.team and task.role == last.role and task.point == last.point \
			and task.priority == last.priority and task.watch == last.watch

func _tell(f: Match.Fighter, point: Vector3, job: StringName, priority: int,
		watch := Vector3.INF, mobile := false) -> bool:
	var task := _room._brains[f.slot].task
	# A carrier can become an escort immediately. Do not cancel a newer
	# instruction from the mode itself or an allied player's mark.
	if task.priority > priority and _ours(f):
		_room.bot_clear_order(f.slot)
	if not _room.bot_order(f.slot, point, priority, TTL, job, watch):
		return false
	_room._brains[f.slot]._pilot.moving_goal = mobile
	_assigned[f.slot] = {"life": f.life, "team": f.team, "role": job, "point": point,
			"priority": priority, "watch": watch}
	return true

func _cost(f: Match.Fighter, at: Vector3) -> float:
	# A teammate one floor above can be further away than a runner at the
	# end of this corridor. Compare the lengths of walkable routes.
	var pilot := _room._brains[f.slot]._pilot
	var feet := f.body.position
	if feet.distance_squared_to(at) < 0.25:
		return feet.distance_to(at)
	var start := pilot._anchor(_room._space, feet)
	var finish := pilot._anchor(_room._space, at)
	var path := pilot._lanes.get_point_path(start, finish)
	if path.is_empty():
		return INF
	var length := 0.0
	for mark in path:
		length += feet.distance_to(mark)
		feet = mark
	return length + feet.distance_to(at)

func _closest(squad: Array[Match.Fighter], at: Vector3, priority := DIRECT) -> Match.Fighter:
	var best := INF
	var choice: Match.Fighter
	for f in squad:
		if _room._brains[f.slot].task.priority > priority and not _ours(f):
			continue
		var distance := _cost(f, at)
		if distance < best:
			choice = f
			best = distance
	return choice

func _lead(squad: Array[Match.Fighter], job: StringName, at: Vector3, priority := DIRECT,
		moving := false) -> Match.Fighter:
	# Keep the assignment stable while two runners pass one another.
	if squad.is_empty():
		return null
	var leaders := _leaders[squad[0].team]
	if leaders.has(job):
		var current: Dictionary = leaders[job]
		var actor := _room._active_bot(current.slot)
		if actor and actor.life == current.life and actor in squad and (moving or at == current.point) \
				and (_room._brains[actor.slot].task.priority <= priority or _ours(actor)):
			return actor
	var candidate := _closest(squad, at, priority)
	if candidate:
		leaders[job] = {"slot": candidate.slot, "life": candidate.life, "point": at}
	else:
		leaders.erase(job)
	return candidate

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

func _cover(f: Match.Fighter, at: Vector3, toward: Vector3, spacing: float) -> Vector3:
	# Walk a few metres down the selected lane. At a dead end, defenders
	# occupy successive positions along the only entrance to the site.
	var graph := _room._brains[f.slot]._pilot._lanes
	var node := graph.get_closest_point(at)
	var origin := graph.get_point_position(node)
	var path := graph.get_point_path(node, graph.get_closest_point(toward))
	if path.size() < 2:
		return _post(f, at, 1, spacing)
	for i in range(1, path.size()):
		var distance := origin.distance_to(path[i])
		if distance >= spacing:
			return origin.move_toward(path[i], spacing)
		spacing -= distance
		origin = path[i]
	return origin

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

func wave(team: int, at: Vector3, slots := -1) -> int:
	if not at.is_finite():
		return 0
	var squad := _squad(team)
	var count := 0
	for i in squad.size():
		var f := squad[i]
		# The gate determines the approach. A shield carrier closes first,
		# while the support gun sets up further back on the same lane.
		if not (slots & (1 << f.slot)):
			continue
		var support := f.body.weapon == Match.Ballistics.RIVET
		var shield := f.body.armor > 0 and not support
		var post := _post(f, at, 0 if shield else i % 5, 1.4)
		if not _tell(f, post, &"attack", DUTY, _view(f, post, at)):
			continue
		var pilot := _room._brains[f.slot]._pilot
		pilot.form_up(21.0 if support else (7.5 if shield else 13.0))
		_watch_progress(f)
		count += 1
	return count

func _clear_help(team: int) -> void:
	if not _rescue.has(team):
		return
	var orders: Dictionary = _rescue[team].orders
	for slot: int in orders:
		var f := _room._active_bot(slot)
		if f and is_same(orders[slot], _assigned.get(slot)) and _ours(f):
			_room.bot_clear_order(slot)
	_rescue.erase(team)

func rescuer(team: int) -> int:
	if not _rescue.has(team):
		return -1
	var help := _rescue[team]
	var f := _room._active_bot(help.slot)
	if not f or f.team != team or not _ours(f) or not is_same(help.orders.get(f.slot), _assigned.get(f.slot)):
		return -1
	return f.slot

func rescue(team: int, wounded: Vector3, downed_slot := -1) -> int:
	# One designated medic keeps the interaction stable when another
	# defender passes nearby. Only the game mode can revive the target.
	var squad := _squad(team)
	if not wounded.is_finite() or squad.is_empty():
		_clear_help(team)
		return 0
	if downed_slot >= 0:
		for i in range(squad.size() - 1, -1, -1):
			if squad[i].slot == downed_slot:
				squad.remove_at(i)
	var medic: Match.Fighter
	var previous := rescuer(team)
	if previous >= 0 and _rescue[team].target == downed_slot and previous != downed_slot \
			and (downed_slot >= 0 or _rescue[team].point.distance_squared_to(wounded) <= 2.25):
		medic = _room._active_bot(previous)
	if not medic:
		_clear_help(team)
		medic = _closest(squad, wounded)
	if not medic or not _tell(medic, wounded, &"use", DIRECT, _base(1 - team)):
		return 0
	var orders := {medic.slot: _assigned[medic.slot]}
	_rescue[team] = {"slot": medic.slot, "target": downed_slot, "point": wounded, "orders": orders}
	var directions := [_base(1 - team), _goals.a, _goals.b, _base(team)]
	var count := 1
	for f in squad:
		if f == medic:
			continue
		var post := _post(f, wounded, count, 2.0)
		var watch := _view(f, post, directions[(count - 1) % directions.size()])
		if _tell(f, post, &"hold", DUTY, watch):
			orders[f.slot] = _assigned[f.slot]
			count += 1
	return count

func extract(team: int, exit: Vector3) -> int:
	if not exit.is_finite():
		return 0
	var medic := rescuer(team)
	var count := 0
	for f in _squad(team):
		if f.slot == medic:
			continue
		# A short line along the final approach keeps the doorway passable.
		# A live rescue takes precedence until the mode clears its target.
		var post := _post(f, exit, count % 5, 0.30)
		if post.distance_squared_to(exit) > 1.44:
			post = exit
		if _tell(f, post, &"move", DIRECT, _goals.center):
			_watch_progress(f)
			count += 1
	return count

func point(team: int, at: Vector3) -> int:
	# One runner commits to the circle even while taking fire. The first
	# guard watches an alternate approach. Further helpers can answer pings.
	if not at.is_finite():
		return 0
	var squad := _squad(team)
	var lead := _lead(squad, &"point", at)
	if not lead:
		return 0
	var enemy := _base(1 - team)
	var count := int(_tell(lead, at, &"move", DIRECT, _view(lead, at, enemy)))
	var flank: Vector3 = _goals.b if team else _goals.a
	if at.distance_squared_to(flank) < 4.0:
		flank = _goals.center
	var routes := [flank, enemy, _goals.center, _base(team)]
	var i := 0
	for f in squad:
		if f == lead:
			continue
		var route: Vector3 = routes[i % routes.size()]
		var post := _cover(f, at, route, 2.4 + i * 1.35)
		var role := &"hold" if i == 0 else &"attack"
		count += int(_tell(f, post, role, DUTY if i == 0 else FREE, _view(f, post, route)))
		i += 1
	return count

func flag(team: int, own_flag: Vector3, enemy_flag: Vector3, carrier := -1) -> int:
	# carrier is an ally carrying the opposing flag. The other team's
	# carrier is never read. Take only the flag positions the side knows.
	var squad := _squad(team)
	if squad.is_empty():
		return 0
	var home := _base(team)
	var away := _base(1 - team)
	var runner := _ally(team, carrier) if carrier >= 0 else null
	var count := 0
	if runner and runner.bot:
		squad.erase(runner)
		count += int(_tell(runner, home, &"carry", DIRECT, _view(runner, home, away)))
	var recover := own_flag.is_finite() and own_flag.distance_squared_to(home) > 0.25
	if recover:
		var helper := _lead(squad, &"return", own_flag)
		if helper:
			squad.erase(helper)
			count += int(_tell(helper, own_flag, &"carry", DIRECT, away))
	elif runner and not own_flag.is_finite() and runner.body.position.distance_squared_to(home) < 9.0:
		# With both flags in transit a pair of idle home guards would deadlock
		# the match. Check the opposing base, never their hidden carrier.
		var scout := _lead(squad, &"intercept", away, DUTY)
		if scout:
			squad.erase(scout)
			count += int(_tell(scout, away, &"attack", DUTY, _view(scout, away, home)))
	if not runner:
		var destination := enemy_flag if enemy_flag.is_finite() else away
		runner = _lead(squad, &"flag", destination)
		if runner:
			squad.erase(runner)
			count += int(_tell(runner, destination, &"carry", DIRECT, home))
	# Keep one defender at home when the roster has room for an escort.
	if squad.size() >= 2:
		var guard := _lead(squad, &"base", home, DUTY)
		if guard:
			squad.erase(guard)
			var post := _cover(guard, home, _goals.center, 2.4)
			count += int(_tell(guard, post, &"hold", DUTY, _view(guard, post, away)))
	if runner and not squad.is_empty():
		var escort := _closest(squad, runner.body.position, DUTY)
		if escort:
			squad.erase(escort)
			count += int(_tell(escort, runner.body.position, &"escort", DUTY, away))
	for i in squad.size():
		var f := squad[i]
		var flank: Vector3 = _goals.a if i % 2 == team else _goals.b
		count += int(_tell(f, flank, &"attack", FREE, _view(f, flank, away)))
	return count

func charge_actor(team: int) -> int:
	# Only a bot currently assigned to plant or defuse. Ground pickup is
	# still a touch action, and a human operator sends their own input.
	var slot: int = _operators.get(team, -1)
	var f := _room._active_bot(slot)
	if f and f.team == team and _ours(f) and _room._brains[slot].task.role == &"use":
		return slot
	return -1

func charge(team: int, attacking: bool, site := Vector3.INF, carrier := -1,
		dropped := Vector3.INF, planted := false, swapped := false) -> int:
	_operators.erase(team)
	var squad := _squad(team)
	if squad.is_empty() or (planted and not site.is_finite()):
		return 0
	var target: Vector3 = site if site.is_finite() else _goals.a
	var other: Vector3 = _goals.b if target.distance_squared_to(_goals.a) < 4.0 else _goals.a
	var enemy := _base(team if swapped else 1 - team)
	var count := 0
	var worker: Match.Fighter
	var pickup := false
	if attacking and not planted:
		worker = _ally(team, carrier) if carrier >= 0 else null
		if not worker and dropped.is_finite():
			worker = _lead(squad, &"recover_charge", dropped)
			pickup = true
	elif not attacking and planted:
		worker = _lead(squad, &"defuse", target)
	if worker and worker.bot:
		squad.erase(worker)
		if pickup:
			count += int(_tell(worker, dropped, &"carry", DIRECT, target))
		elif _tell(worker, target, &"use", DIRECT, _view(worker, target, enemy)):
			_operators[team] = worker.slot
			count += 1
	if attacking and not planted and worker and not squad.is_empty():
		# Two nearby teammates can exchange the lead every half second.
		# Keep one escort for the life and let the other finish their route.
		var group := _room.fighters.size() > 4
		var escort := _lead(squad, &"charge_escort", worker.body.position, DUTY, true) if group \
				else _closest(squad, worker.body.position, DUTY)
		if escort:
			squad.erase(escort)
			# Face the enemy approach when the carrier reaches the site.
			# Looking at the planter would leave the entrance unguarded.
			var watch := enemy if worker.body.position.distance_squared_to(target) < 49.0 else target
			var rendezvous := worker.body.position
			var task := _room._brains[escort.slot].task
			if group and _ours(escort) and task.role == &"escort" and escort.body.position.distance_squared_to(task.point) > 25.0:
				# Finish the current approach. A new endpoint on every turn
				# would repeatedly send a distant escort to the preceding node.
				rendezvous = task.point
			count += int(_tell(escort, rendezvous, &"escort", DUTY, watch, group))
	for i in squad.size():
		var f := squad[i]
		var guard := target
		if not attacking and not planted:
			# Split coverage until a site is reported. Keep a second-site
			# sentry in a large team until the plant is actually confirmed.
			if (not site.is_finite() and i % 2 == 1) \
					or (site.is_finite() and squad.size() >= 3 and i == squad.size() - 1):
				guard = other
		var approach: Vector3 = enemy if i % 2 == 0 else _goals.center
		var post := _cover(f, guard, approach, 1.65 + 1.35 * i)
		count += int(_tell(f, post, &"hold", DUTY if i < 2 else FREE, _view(f, post, approach)))
	return count

func _ahead(at: Vector3, distance: float) -> Vector3:
	# Work along the surveyed cargo route, not a straight projection through
	# the next wall. Negative distances traverse it from yellow to red.
	var path: Array[Vector3] = _goals.route
	var best := INF
	var leg := 0
	var spot := at
	for i in range(1, path.size()):
		var closest := Geometry3D.get_closest_point_to_segment(at, path[i - 1], path[i])
		var square := closest.distance_squared_to(at)
		if square < best:
			best = square
			leg = i
			spot = closest
	var step := 1 if distance >= 0.0 else -1
	if step < 0:
		leg -= 1
	var left := absf(distance)
	while leg >= 0 and leg < path.size():
		var length := spot.distance_to(path[leg])
		if length >= left:
			return spot.move_toward(path[leg], left)
		left -= length
		spot = path[leg]
		leg += step
	return spot

func payload(team: int, cargo: Vector3, attacking: bool) -> int:
	if not cargo.is_finite():
		return 0
	var squad := _squad(team)
	var lead := _lead(squad, &"cargo", cargo, DIRECT, true)
	if not lead:
		return 0
	squad.erase(lead)
	var forward := 1.0 if (team == 0) == attacking else -1.0
	var watch := _ahead(cargo, 7.0 if team == 0 else -7.0)
	var close := _ahead(cargo, forward * (0.65 if attacking else 1.0))
	var count := int(_tell(lead, close, &"move", DIRECT, watch, true))
	for i in squad.size():
		var f := squad[i]
		var guard := i == 0
		var at := _ahead(cargo, forward * 4.0) if guard else cargo
		var job := &"hold" if guard else &"escort"
		if i >= 2:
			at = _cover(f, cargo, _goals.a if i % 2 == 0 else _goals.b, 4.0)
			job = &"attack"
		count += int(_tell(f, at, job, DUTY if guard else FREE, watch, true))
	return count
