extends RefCounted
## A local opponent using the exact same input and collision rules as a player.
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
const TURN_RATE := 3.2

# Connected lanes in map units [east, north, floor]. Repeated points are
# junctions. Keep both sides of each door and the two levels at CT distinct.
const LANES := [
	# Spawn ridge, outside long and the covered route to top mid.
	[[-1550,-700,128], [-1160,-720,128], [-850,-720,128], [-450,-712,112],
		[-175,-712,44], [55,-715,0], [247,-715,0], [356,-575,0], [357,-200,0], [366,165,0]],
	[[55,-715,0], [55,-562,0], [-412,-560,0], [-426,-403,0], [-416,-128,0],
		[-429,134,0], [-400,400,0]],
	[[366,165,0], [200,280,0], [0,393,0], [-400,400,0]],
	# Long doors, pit and ramp to A.
	[[366,165,0], [535,210,0], [638,317,0], [647,496,0], [583,558,0], [582,884,0],
		[990,954,0], [1248,960,0], [1460,1000,0], [1460,1510,0], [1460,1950,0],
		[1460,2160,0], [1490,2570,67], [1450,2880,128], [1160,2910,128], [1140,2580,96]],
	[[1460,1000,0], [1430,778,0], [1430,508,-84], [1430,181,-192]],
	# Short stairs and bridge.
	[[0,393,0], [-210,612,0], [-200,1100,0], [-161,1440,0], [-75,1490,0],
		[309,1530,0], [320,1820,96], [369,1980,96], [440,2310,96], [427,2570,96],
		[665,2650,96], [998,2624,96], [1140,2580,96], [1160,2410,96]],
	[[-400,400,0], [-210,612,0]],
	# Mid doors and the CT ramp under the bridge.
	[[-400,400,0], [-400,885,-29], [-420,1340,-128], [-340,1500,-128], [-338,1590,-128],
		[-388,1630,-128], [-433,1670,-128], [-414,1800,-128], [-410,2040,-128],
		[-400,2155,-128], [105,2155,-128], [380,2200,-128], [510,2190,-128],
		[1030,2160,0], [1460,2160,0]],
	# Upper tunnels and B platform.
	[[-1550,-700,128], [-1890,-700,128], [-1940,-485,89], [-1940,75,0], [-1720,421,0],
		[-1680,717,32], [-1740,1016,32], [-1720,1230,32], [-1971,1251,32],
		[-1982,1624,32], [-1984,1950,0], [-1900,2170,0], [-1550,2240,0], [-1550,2680,0]],
	[[-1900,2170,0], [-1920,2360,0], [-1920,2590,32], [-1920,2830,32], [-2000,3030,32]],
	# Spiral stairs down to lower tunnels.
	[[-1740,1016,32], [-1500,1140,32], [-1270,1100,32], [-1110,1170,-64],
		[-1092,1378,-112], [-1100,1430,-112], [-766,1450,-112], [-497,1400,-128],
		[-420,1340,-128]],
	# B doors open in opposite directions.
	[[-1550,2240,0], [-1410,2130,0], [-1356,2134,0], [-1312,2176,0], [-1268,2218,0],
		[-1170,2224,0], [-755,2190,-128], [-400,2155,-128]],
]

var heading := Vector2.RIGHT
var hold_range := 13.0
var tracking_speed := 7.5
var reaction_scale := 1.0
var _ray := PhysicsRayQueryParameters3D.new()
var _lanes := AStar3D.new()
var _path := PackedInt64Array()
var _leg := 0
var _destination := Vector3.INF
var _replan := 0.0
var _best := INF
var _stalled := 0.0
var _rng := RandomNumberGenerator.new()
var _focus: Runner
var _aim := Vector3.INF
var _reaction := 0.0
var _pause := 0.0
var _rounds := 0
var _error := Vector2.ZERO
var _adjust := 0.0
var _sidestep := 0.0
var _out_of_sight := 0.0

func _init() -> void:
	_ray.collision_mask = 1
	var ids: Dictionary[Vector3, int] = {}
	for lane: Array in LANES:
		var previous := -1
		for point: Array in lane:
			var spot := Vector3(point[0], point[2], -point[1]) / 40.0
			if not ids.has(spot):
				ids[spot] = ids.size()
				_lanes.add_point(ids[spot], spot)
			if previous >= 0:
				_lanes.connect_points(previous, ids[spot])
			previous = ids[spot]

func reset() -> void:
	_path.clear()
	_leg = 0
	_destination = Vector3.INF
	_replan = 0
	_best = INF
	_stalled = 0
	_focus = null
	_aim = Vector3.INF
	_reaction = 0
	_pause = 0
	_rounds = 0
	_adjust = 0
	_sidestep = 0
	_out_of_sight = 0

func _clear(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	_ray.from = a
	_ray.to = b
	return space.intersect_ray(_ray).is_empty()

func _anchor(space: PhysicsDirectSpaceState3D, feet: Vector3) -> int:
	# A wall or a floor can separate actors whose map icons almost overlap.
	var nearest := _lanes.get_closest_point(feet)
	var closest := _lanes.get_point_position(nearest)
	var best := INF
	if _clear(space, feet + Vector3.UP, closest + Vector3.UP):
		if absf(closest.y - feet.y) < 0.4:
			return nearest
		var rise := closest.y - feet.y
		best = closest.distance_squared_to(feet) + 3.0 * rise * rise
	for id in _lanes.get_point_count():
		var point := _lanes.get_point_position(id)
		var diff := point - feet
		var distance := diff.length_squared() + 3.0 * diff.y * diff.y
		if distance < best and _clear(space, feet + Vector3.UP, point + Vector3.UP):
			best = distance
			nearest = id
	return nearest

func _route(space: PhysicsDirectSpaceState3D, actor: Runner, destination: Vector3, delta: float) -> Vector3:
	_replan -= delta
	var threshold := 0.4 if _leg >= _path.size() else 2.0
	if _replan <= 0 and _destination.distance_squared_to(destination) > threshold * threshold:
		_destination = destination
		_replan = 0.65
		var goal := _anchor(space, _destination)
		# Finish the current door/stair segment before turning onto a new route.
		if _path.is_empty() or _path[-1] != goal:
			var origin := _path[_leg] if _leg < _path.size() else _anchor(space, actor.position)
			_path = _lanes.get_id_path(origin, goal)
			_leg = 0
			_best = INF
			_stalled = 0
	while _leg < _path.size():
		var point := _lanes.get_point_position(_path[_leg])
		var diff := point - actor.position
		if Vector2(diff.x, diff.z).length() > 0.20:
			return point
		_leg += 1
		_best = INF
		_stalled = 0
	return _destination

func _steer(actor: Runner, point: Vector3, cmd: Command, delta: float) -> Vector2:
	var offset := Vector2(point.x - actor.position.x, point.z - actor.position.z)
	var distance := offset.length()
	if distance < _best - 0.15:
		_best = distance
		_stalled = 0
	else:
		_stalled += delta
	if _stalled > 1.65:
		# Find another approach after a bad landing or an interrupted turn.
		_path.clear()
		_destination = Vector3.INF
		_replan = 0
	elif _stalled > 1.1:
		offset = offset.rotated(2.15) if _stalled < 1.4 else offset.rotated(1.25)
	elif _stalled > 0.50 and _stalled <= 0.50 + delta:
		cmd.jump = true
	cmd.sprint = true
	return offset.limit_length(0.65) / 0.65

func _sight(space: PhysicsDirectSpaceState3D, actor: Runner, target: Runner) -> Vector3:
	# Ignore the rear hemisphere until the bot has actually turned around.
	var to_target := target.position - actor.position
	if actor.facing().dot(to_target) < 0.0:
		return Vector3.INF
	var eye := actor.eye()
	var height := Runner.CROUCHED if target.crouched else Runner.STANDING
	var chest := target.position + Vector3.UP * (height * 0.61)
	if _clear(space, eye, chest):
		return chest
	var head := target.position + Vector3.UP * (height - 0.17)
	return head if _clear(space, eye, head) else Vector3.INF

func _track(actor: Runner, visible: Vector3, delta: float) -> Vector2:
	if not _aim.is_finite():
		_aim = visible
		_reaction = _rng.randf_range(0.44, 0.72) * reaction_scale
		_adjust = 0
		_rounds = 0
	_aim = _aim.lerp(visible, 1.0 - exp(-delta * tracking_speed))
	_reaction -= delta
	_adjust -= delta
	if _adjust <= 0:
		_adjust = _rng.randf_range(0.20, 0.38)
		_error = Vector2(_rng.randf_range(-0.027, 0.027), _rng.randf_range(-0.018, 0.018))
	var bearing := (_aim - actor.eye()).normalized()
	# Keep point-blank shots inside the pitch range of the player controller.
	return Vector2(atan2(bearing.z, bearing.x), clampf(asin(bearing.y), -1.45, 1.45)) + _error

func _attack(actor: Runner, cmd: Command, distance: float, aim_error: float) -> void:
	if distance < 4.1 and actor.has_weapon(2) and actor.weapon == 1:
		cmd.switch_to = 2
		_reaction = maxf(0, _reaction) + 0.22
	elif distance > 6.5 and actor.weapon == 2 and actor.has_weapon(1):
		cmd.switch_to = 1
	if _reaction > 0 or _pause > 0 or distance > 25 or aim_error > 0.024:
		return
	if actor.cooldown > 1 or cmd.switch_to != 0:
		return
	cmd.shoot = true
	if _rounds == 0:
		_rounds = _rng.randi_range(2, 3) if actor.weapon in [1, Runner.Ballistics.PISTOL] else 1
	_rounds -= 1
	if _rounds == 0:
		_pause = _rng.randf_range(0.64, 0.96)
		_sidestep = 1.0 if _rng.randf() > 0.5 else -1.0

func _can_step(space: PhysicsDirectSpaceState3D, feet: Vector3, direction: Vector2) -> bool:
	# Leave room to brake before a wall or a drop.
	var ahead := feet + Vector3(direction.x, 0, direction.y)
	return _clear(space, feet + Vector3.UP, ahead + Vector3.UP) and not _clear(
			space, ahead + Vector3.UP * 0.25, ahead - Vector3.UP * 0.45)

func decide(actor: Runner, target: Runner, delta: float) -> Command:
	if actor.hp <= 0 or not target or target.hp <= 0:
		reset()
		return Command.new()
	return pursue(actor, target, target.position, delta)

# A squad member can advance to an objective before spotting an enemy.
func pursue(actor: Runner, target: Runner, destination: Vector3, delta: float,
		cmd: Command = null) -> Command:
	if cmd == null:
		cmd = Command.new()
	if target != _focus:
		_focus = target
		_aim = Vector3.INF
	var space := actor.get_world_3d().direct_space_state
	var point := _route(space, actor, destination, delta)
	var distance := actor.position.distance_to(target.position) if target else INF
	var visible := _sight(space, actor, target) if distance < 40 else Vector3.INF
	var angle := Vector2(atan2(point.z - actor.position.z, point.x - actor.position.x), -0.035)
	_pause = maxf(0, _pause - delta)
	_out_of_sight = 0.0 if visible.is_finite() else _out_of_sight + delta
	# Top up a nearly spent magazine during a lull. A moving target crossing
	# a weapon-switch threshold must not interrupt a reload already underway.
	var rounds := actor.ammo()
	cmd.reload = actor.reload_ticks == 0 and (rounds == 0 or (
			_out_of_sight >= 0.6 and rounds * 3 <= Runner.Ballistics.capacity(actor.weapon)))
	var loading := cmd.reload or actor.reload_ticks > 0
	if loading:
		_rounds = 0
	if visible.is_finite():
		angle = _track(actor, visible, delta)
		if not loading:
			var error := Vector2(wrapf(angle.x - actor.yaw, -PI, PI), angle.y - actor.pitch)
			_attack(actor, cmd, distance, error.length())
	else:
		_aim = Vector3.INF
	cmd.look = Vector2(wrapf(angle.x - actor.yaw, -PI, PI), angle.y - actor.pitch).limit_length(TURN_RATE * delta)
	heading = Vector2.from_angle(actor.yaw + cmd.look.x)
	if loading:
		# Stay behind cover until ready. If exposed, keep moving across
		# the sight line or give ground when an opponent rushes close.
		if visible.is_finite():
			if _sidestep == 0:
				_sidestep = 1.0 if _rng.randf() > 0.5 else -1.0
			if distance < 4 and _can_step(space, actor.position, -heading):
				cmd.move.x = -0.56
			elif _can_step(space, actor.position, -heading.orthogonal() * _sidestep):
				cmd.move.y = _sidestep * 0.58
			else:
				_sidestep = -_sidestep
	elif not visible.is_finite() or distance > hold_range:
		var move := _steer(actor, point, cmd, delta)
		cmd.move = Vector2(heading.dot(move), heading.cross(move))
	elif distance < 1.6:
		# The two player cylinders can cross. Make room instead of aiming straight down.
		if _can_step(space, actor.position, -heading):
			cmd.move.x = -0.55
		elif _can_step(space, actor.position, heading.orthogonal()):
			cmd.move.y = -0.45
	elif _pause > 0.30 and distance > 4:
		if _can_step(space, actor.position, -heading.orthogonal() * _sidestep):
			cmd.move.y = _sidestep * 0.42
	return cmd
