extends SceneTree
## Offline simulation using the map collision and actual 30v30 match rules.
## Add "-- --all" to walk every role from every possible starting position.
const Wire = preload("res://logic/net_wire.gd")
const Match = preload("res://logic/team_match.gd")
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
const Bases = preload("res://logic/team_spawns.gd")
const Landmarks = preload("res://logic/net_spawns.gd")
var arena := Match.new()
var bodies: Array[Runner] = []
var failures := 0
var routes := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(arena)

func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", reason)

func _bases(delta: float) -> void:
	var actor := bodies[0]
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 1
	query.shape = actor.collider.shape
	for team in 2:
		_check(Bases.feet(team, 0) == Landmarks.feet(team * 8), "wrong base")
		for index in Bases.POINTS[team].size():
			var position := Bases.feet(team, index)
			actor.reset(position)
			actor.yaw = Bases.yaw(team, index)
			query.transform = actor.collider.global_transform
			_check(arena._space.intersect_shape(query, 1).is_empty(), "spawn in wall %d/%d" % [team, index])
			var cmd := Command.new()
			cmd.move.x = 1
			for i in 20:
				actor.run_tick(cmd, delta, arena._sound)
			_check(actor.is_on_floor() and absf(actor.position.y - position.y) < 0.3
				and actor.position.distance_to(position) > 0.85, "blocked spawn %d/%d" % [team, index])
		for trial in 40:
			var occupied: Array[Vector3] = []
			for slot in Wire.TEAM_SIZE:
				var previous: int = (slot + trial) % Bases.POINTS[team].size()
				var index := Bases.pick(team, occupied, arena._rng, previous)
				_check(index != previous, "repeated spawn")
				var point := Bases.feet(team, index)
				for other in occupied:
					_check(point.distance_to(other) >= (2.0 if slot < 5 else 1.49), "crowded spawn")
				occupied.append(point)

func _walk(team: int, rotation: int, delta: float) -> void:
	var members: Array[Runner] = []
	var empty: Array[Runner] = []
	for n in 5:
		var slot := team * Wire.TEAM_SIZE + n
		var point: int = (rotation + n * 5) % Bases.POINTS[team].size()
		bodies[slot].reset(Bases.feet(team, point))
		bodies[slot].yaw = Bases.yaw(team, point)
		arena._brains[slot].reset(slot)
		members.append(bodies[slot])
	for i in 2240:
		var done := true
		for n in 5:
			var brain := arena._brains[team * Wire.TEAM_SIZE + n]
			if brain._leg >= brain._lane.size():
				continue
			done = false
			var allies := members.duplicate()
			allies.remove_at(n)
			var cmd := brain.decide(members[n], empty, allies, delta)
			members[n].run_tick(cmd, delta, arena._sound)
		if done:
			break
	for n in 5:
		var brain := arena._brains[team * Wire.TEAM_SIZE + n]
		routes += 1
		_check(brain._leg == brain._lane.size(), "lane %d/%d from rotation %d at %s" % [
			team, n, rotation, members[n].position])

func _aim(delta: float) -> void:
	var actor := bodies[0]
	var brain := arena._brains[0]
	var enemies: Array[Runner] = [bodies[Wire.TEAM_SIZE]]
	var allies: Array[Runner] = [bodies[1]]
	actor.reset(Landmarks.feet(12))
	actor.yaw = -PI / 2
	bodies[Wire.TEAM_SIZE].reset(actor.position + Vector3.FORWARD * 12)
	bodies[1].reset(actor.position + Vector3.FORWARD * 6)
	brain.reset(0)
	for stage in 4:
		if stage == 1:
			bodies[Wire.TEAM_SIZE + 1].reset(bodies[Wire.TEAM_SIZE].position + Vector3.LEFT * 3)
			enemies.append(bodies[Wire.TEAM_SIZE + 1])
		elif stage == 2:
			enemies.pop_back()
			allies.clear()
		elif stage == 3:
			actor.reset(Landmarks.feet(8))
			bodies[Wire.TEAM_SIZE].reset(Landmarks.feet(9))
		var fired := false
		for i in 175:
			var cmd := brain.decide(actor, enemies, allies, delta)
			cmd.move = Vector2.ZERO # Hold the test positions.
			cmd.jump = false
			actor.run_tick(cmd, delta, arena._sound)
			if cmd.shoot:
				fired = true
				_check(brain._focus == bodies[Wire.TEAM_SIZE + int(stage == 1)], "wrong target")
				break
		_check(fired == (stage in [1, 2]), "line of fire stage %d" % stage)

func _battle(delta: float) -> void:
	for fighter in arena.fighters.values():
		arena._spawn(fighter)
	var before := Time.get_ticks_usec()
	for i in 3150:
		arena.tick += 1
		arena._advance(delta)
	var elapsed := Time.get_ticks_usec() - before
	var deaths := 0
	var kills := 0
	for fighter in arena.fighters.values():
		deaths += fighter.deaths
		kills += fighter.kills
	_check(kills == deaths and kills == arena.scores[0] + arena.scores[1], "score or fall")
	_check(arena.scores.min() > 0, "no kills on one side")
	print("Team scores ", arena.scores, " simulation usec/tick ", elapsed / 3150.0)

func _physics_process(delta: float) -> bool:
	if arena.get_physics_process_delta_time() <= 0:
		return false
	arena._rng.seed = 22771
	for slot in Wire.TEAM_SLOTS:
		bodies.append(arena._create_fighter(-slot - 1, slot).body)
		arena._brains[slot]._pilot._rng.seed = 2345 + slot
	_bases(delta)
	for team in 2:
		for rotation in (Bases.POINTS[team].size() if "--all" in OS.get_cmdline_user_args() else 1):
			_walk(team, rotation, delta)
	_aim(delta)
	_battle(delta)
	print("PASS" if failures == 0 else "FAIL", " team routes=", routes, " failures=", failures)
	quit(1 if failures else 0)
	return false
