extends RefCounted
## High-difficulty bots share a route and watch each other's crossings.
## One paired ally, static map geometry and local sightings. There is no
## shared target reference or shared line of fire.
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
var partner: Runner
var following := false
var hold := 0.0
var retreat := 0.0
var watch := Vector3.INF
var fallback := Vector3.INF
var _junction := -1

func assign(ally: Runner, second: bool) -> void:
	if partner != ally:
		hold = 0.0
		_junction = -1
	partner = ally
	following = second

func lost(brain, actor: Runner, fallen: Runner) -> void:
	if fallen != partner or actor.position.distance_squared_to(fallen.position) > 100.0:
		return
	if brain.task.time > 0.0 or actor.weapon == Runner.Ballistics.BLADE or not actor.is_on_floor():
		return
	# Withdraw from the last observed threat or the fallen ally. Never use
	# the attacker's actual position or rotate toward an unseen killer.
	var known: Vector3 = brain._last_seen
	watch = known if known.is_finite() else fallen.position
	var back := Vector2(actor.position.x - watch.x, actor.position.z - watch.z)
	if back.length_squared() < 0.16:
		back = -Vector2.from_angle(actor.yaw)
	back = back.normalized()
	var space := actor.get_world_3d().direct_space_state
	for distance: float in [2.65, 1.4]:
		for angle: float in [0.0, -0.75, 0.75]:
			var step := back.rotated(angle) * distance
			var motion := Vector3(step.x, 0, step.y)
			var at := actor.position + motion
			if not brain._pilot._straight(space, actor.position, at) or actor.test_move(actor.global_transform, motion):
				continue
			fallback = at
			retreat = 1.15
			return

func _crossing(pilot, feet: Vector3) -> Vector3:
	# The second member checks a side passage once as the pair crosses.
	# Consult only the edges of the next junction, not the whole graph.
	var leg: int = pilot._leg
	if leg < 1 or leg + 1 >= pilot._path.size():
		return Vector3.INF
	var node: int = pilot._path[leg]
	if node == _junction or pilot._lanes.get_point_position(node).distance_squared_to(feet) > 2.25:
		return Vector3.INF
	_junction = node
	for exit_id in pilot._lanes.get_point_connections(node):
		if exit_id != pilot._path[leg - 1] and exit_id != pilot._path[leg + 1]:
			return pilot._lanes.get_point_position(exit_id)
	return Vector3.INF

func _assist(brain, actor: Runner) -> void:
	if actor.position.distance_squared_to(partner.position) > 81.0:
		return
	var angle := Vector3.INF
	if partner.reload_ticks:
		angle = partner.position + partner.facing() * 14.0
	elif following and hold <= 0.0:
		angle = _crossing(brain._pilot, actor.position)
	if not angle.is_finite():
		return
	if not brain._pilot.sightline(actor.get_world_3d().direct_space_state, actor.eye(), partner.eye()):
		return
	watch = angle
	hold = 0.38 if partner.reload_ticks else 0.90

func move(brain, actor: Runner, cmd: Command, delta: float, scan: bool) -> void:
	retreat = maxf(0.0, retreat - delta)
	hold = maxf(0.0, hold - delta)
	if brain.task.time > 0.0 or brain.task.remaining > 0.0 or actor.weapon == Runner.Ballistics.BLADE:
		hold = 0.0
		retreat = 0.0
		return
	if actor.reload_ticks or cmd.reload:
		return
	if retreat > 0.0:
		var step := Vector2(fallback.x - actor.position.x, fallback.z - actor.position.z)
		cmd.jump = false
		cmd.sprint = step.length_squared() > 0.04
		if cmd.sprint:
			brain._local_move(cmd, step.limit_length(0.9) / 0.9)
		else:
			cmd.move = Vector2.ZERO
		if not brain._focus:
			brain._watch(actor, cmd, watch, delta)
		return
	if not is_instance_valid(partner) or partner.hp <= 0:
		return
	if scan and not brain._focus:
		_assist(brain, actor)
	if hold > 0.0 and not brain._focus:
		cmd.jump = false
		cmd.sprint = false
		cmd.move = Vector2.ZERO
		brain._watch(actor, cmd, watch, delta)
	elif following and cmd.sprint:
		# Allow the leading runner to clear a narrow turn. Keep some
		# forward motion so an occupied junction never stops the pair.
		var gap := partner.position - actor.position
		var forward: Vector2 = brain._pilot.heading
		if gap.length_squared() < 6.25 and forward.dot(Vector2(gap.x, gap.z)) > 0.0:
			cmd.move *= 0.60
