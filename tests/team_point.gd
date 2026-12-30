extends "res://tests/team_drill.gd"
## Exercise the same point interface for fixed and moving capture areas.
var held := 0
var battles := 0
var contested := 0
var claims := 0

func _capture(team: int, group: Array[Room.Fighter], at: Vector3) -> void:
	_check(tactics.point(team, at) == 3, "missing role")
	var lead: Room.Fighter
	var posts: Array[Vector3] = []
	for f in group:
		var task := room._brains[f.slot].task
		if task.role == &"move":
			lead = f
		posts.append(task.point)
	_check(lead != null and posts.count(at) == 1, "too many on the circle")
	_check(room.bot_mark(team, at, 1.0, 3) == 1, "no free helper")
	_check(tactics.point(team, at) == 2, "overrode allied signal")
	var together := 0
	for i in 2450:
		if i % 35 == 0:
			tactics.point(team, at)
		_tick()
		if room.bot_at_goal(lead.slot) and lead.body.position.distance_to(at) < 1.0:
			together += 1
		else:
			together = 0
		if together >= 70:
			break
	_check(together >= 70, "failed to occupy %s at %s" % [at, lead.body.position])
	held += int(together >= 70)

func _exercise() -> void:
	var red := _spawn(0, 3)
	_check(tactics.point(-1, goals.center) == 0 and tactics.point(1, Vector3.INF) == 0, "invalid target")
	for at: Vector3 in [goals.center, goals.a, goals.b]:
		_capture(0, red, at)
	var leader := tactics._lead(red, &"point", goals.b)
	room._die(leader, null)
	tactics.point(0, goals.b)
	var next := tactics._lead(tactics._squad(0), &"point", goals.b)
	_check(next and next != leader and room._brains[next.slot].task.role == &"move", "dead leader kept post")
	var yellow := _spawn(1, 3)
	_check(yellow.size() == 3, "missing second team")
	var kill_start := room.scores[0] + room.scores[1]
	var ownership := 0
	for i in 2100:
		if i % 35 == 0:
			tactics.point(0, goals.center)
			tactics.point(1, goals.center)
		_tick()
		var mask := 0
		for f: Room.Fighter in room.fighters.values():
			if f.body.hp > 0 and f.body.position.distance_to(goals.center) < 2.0:
				mask |= 1 << f.team
		if mask == 3:
			contested += 1
		if mask == 1 or mask == 2:
			ownership += 1
	var kills := room.scores[0] + room.scores[1] - kill_start
	_check(kills > 0, "no combat for point")
	_check(ownership >= 70, "no control")
	claims += ownership
	battles += 1
	print("CAPTURE arena=",arena," claims=",ownership," kills=",kills)

func _result() -> String:
	return "POINT held=%d battles=%d control_ticks=%d contest_ticks=%d" % [held, battles, claims, contested]
