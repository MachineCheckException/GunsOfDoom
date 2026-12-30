extends "res://tests/team_drill.gd"
## Give only the location of loose flags and the slot of our own carrier.
## The fixture checks actual arrival, not just the task selected by the AI.
var deliveries := 0
var returns := 0
var substitutions := 0
var squad: Array[Room.Fighter] = []

func _find(role: StringName, at := Vector3.INF) -> Room.Fighter:
	for f in squad:
		var task := room._brains[f.slot].task
		if f.bot and f.body.hp > 0 and task.role == role and (not at.is_finite() or task.point == at):
			return f
	return null

func _walk(at: Vector3, own: Vector3, other: Vector3, carrier := -1) -> Room.Fighter:
	for i in 3150:
		if i % 35 == 0:
			tactics.flag(0, own, other, carrier)
		_tick()
		var runner := _find(&"carry", at)
		if runner and room.bot_at_goal(runner.slot) and runner.body.position.distance_to(at) < 0.8:
			return runner
	var missed := _find(&"carry", at)
	_check(false, "missed flag at %s from %s" % [at, missed.body.position if missed else Vector3.INF])
	return null

func _exercise() -> void:
	squad = _spawn(0, 3)
	_check(tactics.flag(0, goals.red, goals.yellow) == 3, "missing assignment")
	_check(_find(&"hold") != null and _find(&"escort") != null, "needs defender and escort")
	var runner := _walk(goals.yellow, goals.red, goals.yellow)
	if not runner:
		return
	_check(tactics.flag(0, goals.red, Vector3.INF, runner.slot) == 3, "carrier not recognized")
	_check(_find(&"carry", goals.red) == runner and _find(&"escort", runner.body.position) != null,
			"wrong carrier or escort")
	# The carrier falls with the item. The nearest available runner now
	# has a new pickup instead of tracking a dead or respawned player.
	var dropped := runner.body.position
	room._die(runner, null)
	tactics.flag(0, goals.red, dropped)
	var replacement := _find(&"carry", dropped)
	_check(replacement != null and replacement != runner, "failed pickup assignment")
	if not replacement:
		return
	substitutions += 1
	_check(_walk(dropped, goals.red, dropped) == replacement, "swapped an active runner")
	if _walk(goals.red, goals.red, Vector3.INF, replacement.slot) == replacement:
		deliveries += 1
		tactics.flag(0, Vector3.INF, Vector3.INF, replacement.slot)
		_check(_find(&"attack", goals.yellow) != null, "mutual carrier deadlock")
	else:
		_check(false, "failed to deliver")
	# Defend a loose home flag while another runner is on the other side.
	tactics.flag(0, goals.center, goals.yellow)
	var defender := _find(&"carry", goals.center)
	var forward := _find(&"carry", goals.yellow)
	_check(defender and forward and defender != forward, "home recovery lost offensive role")
	if _walk(goals.center, goals.center, goals.yellow):
		returns += 1
	room._replace(replacement, 200)
	tactics.flag(0, goals.red, Vector3.INF, replacement.slot)
	_check(_find(&"escort", replacement.body.position) != null and _find(&"carry") == null,
			"human carrier not escorted")
	var outsider := room._create_fighter(201, Room.Wire.TEAM_SIZE)
	outsider.body.position = goals.a
	tactics.flag(0, Vector3.INF, Vector3.INF, outsider.slot)
	outsider.body.position = goals.b
	tactics.flag(0, Vector3.INF, Vector3.INF, outsider.slot)
	_check(_find(&"carry", goals.yellow) != null and _find(&"escort", goals.b) == null,
			"followed a hidden enemy carrier")

func _result() -> String:
	return "FLAG deliveries=%d returns=%d replacements=%d" % [deliveries, returns, substitutions]
