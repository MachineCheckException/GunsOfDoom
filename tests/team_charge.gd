extends "res://tests/team_drill.gd"
## Simulate approach, pickup and continuous presence at a switch. Plant,
## defuse, ownership and win conditions are intentionally left to the mode.
var plants := 0
var disarms := 0
var recoveries := 0
var squad: Array[Room.Fighter] = []

func _find(job: StringName) -> Room.Fighter:
	for f in squad:
		if f.bot and f.body.hp > 0 and room._brains[f.slot].task.role == job:
			return f
	return null

func _hold(site: Vector3, attacking: bool, slot := -1) -> void:
	var duration := 210 if attacking else 350
	var held := 0
	for i in 3150:
		if i % 35 == 0:
			tactics.charge(0, attacking, site, slot, Vector3.INF, not attacking)
		_tick()
		var current := tactics.charge_actor(0)
		if current < 0:
			_check(false, "no assigned bot")
			break
		if room.bot_at_goal(current) and not room.bot_has_contact(current):
			held += 1
		else:
			held = 0
		if held == duration:
			_check(not room._commands[current].interact and not room._commands[current].shoot,
					"AI activated item directly")
			break
	_check(held == duration, "failed hold at %s role=%s held=%d" % [site, attacking, held])
	if held == duration:
		if attacking:
			plants += 1
		else:
			disarms += 1

func _interruption() -> void:
	var f := squad[0]
	room._start_life(f, f.last_spawn, Vector3.ZERO, 0)
	tactics.charge(0, true, Vector3.ZERO, 0)
	for i in 45:
		_tick()
	_check(room.bot_at_goal(0) and not room.bot_has_contact(0), "initial hold")
	var enemy := room._create_fighter(630, 30)
	var ahead := Vector2.from_angle(f.body.yaw)
	room._start_life(enemy, enemy.last_spawn, Vector3(ahead.x, 0.0, ahead.y) * 2.6, PI)
	for i in 15:
		_tick()
	_check(tactics.charge_actor(0) == 0 and room.bot_has_contact(0), "failed to interrupt visible threat")
	room._detach_fighter(enemy)
	enemy.body.free()
	_tick()
	_check(not room.bot_has_contact(0), "stale contact blocked a new action")

func _exercise() -> void:
	squad = _spawn(0, 3)
	if arena == Board.FACTORY:
		_interruption()
	_check(tactics.charge(0, false) == 3 and tactics.charge_actor(0) == -1, "blind defence")
	var guard_a := room._brains[0].task.point
	var guard_b := room._brains[1].task.point
	_check(guard_a.distance_to(goals.a) < 3.5 and guard_b.distance_to(goals.b) < 4.5, "no coverage at both sites")
	var runner := squad[0]
	tactics.charge(0, true, goals.a, runner.slot)
	_check(tactics.charge_actor(0) == 0 and _find(&"escort") != null and _find(&"hold") != null, "escort missing")
	room._die(runner, null)
	runner.eliminated = true
	_check(tactics.charge_actor(0) < 0, "dead planter")
	tactics.charge(0, true, goals.a, -1, goals.center)
	_check(tactics.charge_actor(0) < 0, "cannot plant before pickup")
	var replacement := _find(&"carry")
	_check(replacement != null and replacement != runner, "lost charge")
	if not replacement:
		return
	for i in 2450:
		if i % 35 == 0:
			tactics.charge(0, true, goals.a, -1, goals.center)
		_tick()
		if room.bot_at_goal(replacement.slot):
			recoveries += 1
			break
	_check(room.bot_at_goal(replacement.slot), "failed to get dropped charge")
	for site: Vector3 in [goals.a, goals.b]:
		_hold(site, true, replacement.slot)
		tactics.charge(0, true, site, -1, Vector3.INF, true)
		_check(tactics.charge_actor(0) < 0 and not _find(&"use") and _find(&"hold"), "post-plant role")
		# Send the defenders from the stage before the plant to the other site.
		var other: Vector3 = goals.b if site == goals.a else goals.a
		for i in 350:
			if i % 35 == 0:
				tactics.charge(0, false, other)
			_tick()
		_hold(site, false)
		_check(tactics.charge_actor(0) != runner.slot, "last-life restriction ignored")
	room._replace(replacement, 511)
	tactics.charge(0, true, goals.a, replacement.slot)
	_check(tactics.charge_actor(0) == -1 and _find(&"escort") != null, "human carrier overridden")
	_check(tactics.charge(0, false, Vector3.INF, -1, Vector3.INF, true) == 0, "unknown planted site")

func _result() -> String:
	return "CHARGE approaches=%d plant_holds=%d defuse_holds=%d" % [recoveries, plants, disarms]
