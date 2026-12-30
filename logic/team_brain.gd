extends RefCounted
## Squads enter a lane in waves, then patrol a circuit between objectives.
## The duel pilot supplies navigation, aim error and live line-of-sight checks.
const Pilot = preload("res://logic/arena_bot.gd")
const Routes = preload("res://logic/team_routes.gd")
const Order = preload("res://logic/team_order.gd")
const Pair = preload("res://logic/team_pair.gd")
const Runner = preload("res://logic/runner.gd")
const Guns = Runner.Ballistics
const Flight = preload("res://logic/ordnance.gd")
const Command = preload("res://logic/controls.gd")
const Landmarks = preload("res://logic/net_spawns.gd")
const Wire = preload("res://logic/net_wire.gd")
const LANES := [
	[15, 7],          # Mid doors
	[3, 5],           # Upper tunnel to B
	[3, 4],           # Lower tunnel
	[13, 12],         # Long A
	[14, 16, 9, 10],  # Short stairs and bridge
]
# Connect the last marker of each approach back to its first via a flank.
# No need to know the positions of players hidden behind walls.
const FLANKS := [[5, 3, 4], [7, 15, 4], [15, 7, 5], [11, 10, 9, 16, 14], [11, 12, 13]]
const SCAN_TICKS := 10
const HOLD_RANGES := [13.0, 17.0, 23.0, 11.0, 19.0, 27.0]
enum Skill { PRACTICE, STANDARD, EXPERT }
# In whole 70 Hz simulation ticks, rounded into the roadmap's reaction windows.
const DELAYS := [Vector2i(42, 63), Vector2i(25, 38), Vector2i(14, 24)]
const TRACKING := [6.8, 12.5, 15.0]
const AIM_ERROR := [1.90, 1.0, 0.77]
const MEMORY := [1.45, 2.2, 2.8]

class SquadPilot extends Pilot:
	var departing := true
	var routes: Routes
	var fixed_goal := false
	var directed := false
	var moving_goal := false
	var shortcut := false
	var shortcut_time := 0.0
	var steering_point := Vector3.INF
	var formation_range := 13.0
	var loadout := 0
	var skill := Skill.STANDARD
	var smoke_test := Callable()
	var flash_blind := false
	var _eye := Vector3.ZERO
	var _forward := Vector3.ZERO
	var _right := Vector3.ZERO
	var _up := Vector3.ZERO
	var _tan := 0.0
	var scanned: Runner
	var sample := Vector3.INF

	func prepare_view(actor: Runner) -> void:
		# One camera basis for all candidates. Use the same hip FOV and
		# scoped magnification on every difficulty, at a fixed 16:9 aspect.
		scanned = null
		_eye = actor.eye()
		var kick := actor.ballistics.aim()
		var face := Vector2.from_angle(actor.yaw + kick.x)
		var pitch := clampf(actor.pitch + kick.y, -1.55, 1.55)
		_right = Vector3(-face.y, 0, face.x)
		var flat := cos(pitch)
		_forward = Vector3(face.x * flat, sin(pitch), face.y * flat)
		_up = _right.cross(_forward)
		_tan = Runner.HIP_TAN / actor.magnification()

	func sightline(space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3) -> bool:
		if not smoke_test.is_null() and smoke_test.is_valid() and smoke_test.call(start, end):
			return false
		return _clear(space, start, end)

	func _sight(space: PhysicsDirectSpaceState3D, _actor: Runner, target: Runner) -> Vector3:
		# A scan and the movement decision are synchronous. Reuse its winner
		# for that decision only. An actual shot still tests the final ray.
		if flash_blind:
			return Vector3.INF
		if target == scanned:
			return sample
		if target.hp <= 0:
			return Vector3.INF
		var height := Runner.CROUCHED if target.crouched else Runner.STANDING
		var line := target.position - _eye
		var lateral := absf(_right.dot(line)) * (9.0 / 16.0)
		var depth := _forward.dot(line)
		var vertical := _up.dot(line)
		# The body and head share a horizontal coordinate. Reject either
		# sample outside the camera before doing a smoke test or a ray.
		var y := height * 0.61
		var reach := (depth + _forward.y * y) * _tan
		var chest := target.position + Vector3.UP * y
		if lateral <= reach and absf(vertical + _up.y * y) <= reach and sightline(space, _eye, chest):
			return chest
		y = height - 0.17
		reach = (depth + _forward.y * y) * _tan
		if lateral > reach or absf(vertical + _up.y * y) > reach:
			return Vector3.INF
		var head := target.position + Vector3.UP * y
		return head if sightline(space, _eye, head) else Vector3.INF

	func _track(actor: Runner, visible: Vector3, delta: float) -> Vector2:
		var acquired := not _aim.is_finite()
		var before := _aim
		var angle := super._track(actor, visible, delta)
		if Guns.in_flight(actor.weapon):
			# Only successive visible samples inform lead. Don't use a
			# target's velocity from behind a wall or a previous target.
			var observed := Vector3.ZERO if acquired else (_aim - before) / maxf(delta, 0.001)
			observed.y = 0
			angle = flight_angles(actor.weapon, _aim - actor.eye(), observed) + _error
		if acquired:
			var bounds: Vector2i = DELAYS[skill]
			_reaction = _rng.randi_range(bounds.x, bounds.y) / Wire.HZ - 0.000001
		return angle + _error * (AIM_ERROR[skill] - 1.0)

	func flight_angles(weapon: int, offset: Vector3, observed: Vector3) -> Vector2:
		var speed := Flight.speed(weapon)
		var lead: float = [0.0, 0.58, 0.88][skill]
		var aim := offset + observed.limit_length(7.5) * minf(0.85, offset.length() / speed) * lead
		var planar := Vector2(aim.x, aim.z).length()
		var pitch := atan2(aim.y, planar)
		if weapon == Guns.HAMMER and planar > 0.1:
			# Lower of the two launch angles through this point.
			var g := Flight.gravity(weapon)
			var v2 := speed * speed
			var discriminant := v2*v2 - g * (g * planar*planar + 2.0 * aim.y * v2)
			if discriminant >= 0.0:
				pitch = atan2(v2 - sqrt(discriminant), g * planar)
		return Vector2(atan2(aim.z, aim.x), clampf(pitch, -1.45, 1.45))

	func _straight(space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3) -> bool:
		# A moving escort must not walk back to its previous graph node on
		# every update. Check a short corridor at body width, including
		# support along the full segment and changes of floor elevation.
		var line := end - start
		if absf(line.y) > 1.5 or line.length_squared() > 36.0:
			return false
		var side := Vector3(-line.z, 0, line.x).normalized() * (Runner.RADIUS + 0.025)
		var lift := Vector3.UP * 0.56
		if not _clear(space, start + lift, end + lift) \
				or not _clear(space, start + lift + side, end + lift + side) \
				or not _clear(space, start + lift - side, end + lift - side):
			return false
		var samples := maxi(1, ceili(line.length() / 0.45))
		for i in range(1, samples + 1):
			var spot := start.lerp(end, float(i) / samples)
			if _clear(space, spot + Vector3.UP * 0.48, spot - Vector3.UP * 0.48):
				return false
		return true

	func _route(space: PhysicsDirectSpaceState3D, actor: Runner, destination: Vector3,
			delta: float) -> Vector3:
		if directed and moving_goal:
			shortcut_time -= delta
			if shortcut_time <= 0.0 or (steering_point != destination and shortcut):
				shortcut_time = 0.15
				var direct := _stalled < 0.48 and _straight(space, actor.position, destination)
				if shortcut != direct:
					_path.clear()
					_replan = 0.0
					_destination = Vector3.INF
					_stalled = 0.0
					_best = INF
				shortcut = direct
			if shortcut:
				steering_point = destination
				return destination
		else:
			shortcut = false
			shortcut_time = 0.0
		if routes or directed:
			# Crossing a surveyed corner must not inherit the 650 ms
			# pursuit cooldown for a moving enemy. Never cut the first door.
			if fixed_goal and _destination != destination and (not directed or (not moving_goal and _replan <= 0.0)
					or _destination.distance_squared_to(destination) > 4.0):
				_path.clear()
				_replan = 0.0
				_destination = Vector3.INF
			steering_point = super._route(space, actor, destination, delta)
			return steering_point
		var point := super._route(space, actor, destination, delta)
		if not departing:
			return point
		departing = false
		# A squad is spread across the flat spawn. Do not herd everyone
		# through its centre before heading for an unobstructed exit.
		if _leg == 0 and _path.size() > 1:
			var exit := _lanes.get_point_position(_path[1])
			var motion := exit - actor.position
			if absf(motion.y) < 0.1 and motion.length_squared() < 15 * 15:
				motion.y = 0
				var middle := actor.position + motion * 0.5
				if not actor.test_move(actor.global_transform, motion) and not _clear(
						space, middle + Vector3.UP * 0.25, middle - Vector3.UP * 0.45):
					_leg = 1
					return exit
		return point

	func form_up(distance: float) -> void:
		formation_range = distance
		hold_range = distance
		loadout = 0

	func select_range(weapon: int) -> void:
		# Compare the useful engagement range to the reach in Ballistics.
		# A fixed shotgun kit should close rather than spend every round
		# outside the damage falloff. A scoped rifle should keep its lane.
		loadout = weapon
		match weapon:
			2: hold_range = 7.5
			3: hold_range = 13.0
			Guns.PIKE: hold_range = 34.0
			Guns.BLADE: hold_range = Guns.shot_range(weapon)
			Guns.JUDGE: hold_range = 21.0
			Guns.TRIDENT: hold_range = 26.0
			Guns.DOUBLE: hold_range = 6.0
			Guns.FANG: hold_range = 24.0
			Guns.WHISPER: hold_range = 16.0
			Guns.TWIN: hold_range = 10.0
			Guns.BOLT: hold_range = 29.0
			Guns.HAMMER: hold_range = 19.0
			_: hold_range = formation_range
		hold_range = minf(hold_range, Guns.shot_range(weapon))

	func _attack(actor: Runner, cmd: Command, distance: float, aim_error: float) -> void:
		if actor.weapon == Runner.Ballistics.BLADE:
			cmd.shoot = distance <= Runner.Ballistics.shot_range(actor.weapon) and aim_error <= 0.11 \
					and actor.cooldown <= 1 and _reaction <= 0 and _pause <= 0
			return
		if actor.weapon == Guns.PIKE:
			cmd.aim = distance >= 4.0 and distance <= hold_range
			if cmd.aim and (actor.aim_blend < 1.0 or actor.ballistics.deviation() > deg_to_rad(0.35)):
				return
		elif actor.weapon in [Guns.RIVET, Guns.JUDGE, Guns.TRIDENT, Guns.FANG, Guns.BOLT]:
			cmd.aim = distance >= 6 and distance <= hold_range
		if distance < 4.4 and actor.has_weapon(2) and actor.weapon == 1:
			cmd.switch_to = 2
		elif distance > 6 and actor.weapon == 2 and actor.has_weapon(1):
			cmd.switch_to = 1
		if cmd.switch_to:
			_rounds = 0
			return
		if actor.cooldown > 1 or _pause > 0 or _reaction > 0:
			return
		if distance > hold_range or aim_error > 0.024:
			return
		# Brake before opening fire. Running spread matters even on round one.
		cmd.shoot = actor.is_on_floor() and (distance < 9 or actor.ballistics.pace < 0.2)

	func confirm_shot(actor: Runner) -> void:
		if actor.weapon == Runner.Ballistics.BLADE:
			return
		# Only count an actual shot. An ally crossing the muzzle must not
		# consume a round or put the bot into a full burst recovery.
		if _rounds == 0:
			if actor.weapon == Runner.Ballistics.RIVET:
				_rounds = _rng.randi_range(8, 12)
			elif actor.weapon in [3, Guns.WHISPER, Guns.TWIN]:
				_rounds = _rng.randi_range(3, 5)
			else:
				_rounds = _rng.randi_range(2, 3) if actor.weapon in [1, Runner.Ballistics.PISTOL] else 1
		_rounds -= 1
		if _rounds == 0:
			_pause = _rng.randf_range(0.52, 0.76)

var _pilot := SquadPilot.new()
var task := Order.new()
var pair: Pair
var melee_only := false
var _full_map := _pilot._lanes
var _lane := PackedVector3Array()
var _patrol := PackedVector3Array()
var _waypoint := 0
var _leg := 0
var _scan := 0
var _focus: Runner
var _last_seen := Vector3.INF
var _pursuit := 0.0
var _heard := Vector3.INF
var _audibility := 0.0
var _heard_kind := &""
var _glance := false
var _glance_delay := 0.0
var _arena_id := 0
var _side := 1.0
var _stagger := 0.0
var _shift := 0.0
var _nearby: Array[Runner] = []
var _shelter := Vector3.INF
var _duck := false
var _searched := false

func reset(slot: int, deaths := 0, skill := Skill.STANDARD, arena_id := 0) -> void:
	task.reset()
	melee_only = false
	_pilot.reset()
	_pilot.flash_blind = false
	_pilot.directed = false
	_pilot.moving_goal = false
	_pilot.shortcut = false
	_pilot.shortcut_time = 0.0
	_pilot.routes = null
	_pilot.fixed_goal = false
	_pilot._lanes = _full_map
	_pilot.scanned = null
	_pilot.departing = true
	_pilot.skill = clampi(skill, Skill.PRACTICE, Skill.EXPERT)
	_pilot.tracking_speed = TRACKING[_pilot.skill]
	_arena_id = arena_id
	_nearby.clear()
	var member := slot % Wire.TEAM_SIZE
	# Keep expert partners in the same lane for their first two lives.
	# A second defeat sends the bot down a different approach.
	pair = Pair.new() if _pilot.skill == Skill.EXPERT else null
	var group := member / 2 if pair else member
	var role := (group + 2 * (deaths / 2 if pair else deaths)) % LANES.size()
	_lane.clear()
	_patrol.clear()
	for index: int in LANES[role]:
		_lane.append(Landmarks.feet(index))
	for index: int in FLANKS[role]:
		_patrol.append(Landmarks.feet(index))
	if Wire.side(slot) == 1:
		_lane.reverse()
		_patrol.reverse()
	_patrol.append_array(_lane)
	_waypoint = 0
	_leg = 0
	_focus = null
	_expire()
	_glance_delay = 0.0
	_shift = 0
	_shelter = Vector3.INF
	_searched = false
	_duck = false
	_scan = slot % SCAN_TICKS
	_side = 1.0 if member % 2 == 0 else -1.0
	var wave := group / LANES.size()
	# Front pairs close the gap, the next pair supplies covering fire.
	_pilot.form_up(HOLD_RANGES[wave % HOLD_RANGES.size()])
	_stagger = [0.55, 0.0, 1.05, 0.0, 1.05][role] + 0.42 * wave
	if pair and member % 2:
		_stagger += 0.35

func set_routes(routes: Routes, start: int, member: int, deaths: int, joining := false) -> void:
	_pilot.routes = routes
	_pilot._lanes = routes.graph
	_pilot._ray.collision_mask = Routes.Board.mask(routes.arena)
	var options := routes.approaches[clampi(start, 0, routes.approaches.size() - 1)]
	var role := posmod(member / 2 + deaths / 2 if pair else member + deaths, options.size())
	_lane = options[role].duplicate() # reset() clears the pilot's private copy.
	_patrol = routes.patrol(_lane, role)
	if joining:
		# A live transfer must not send a runner back to its former spawn.
		_lane = PackedVector3Array([routes.goals.center, _lane[-1]])
	_stagger = 0.18 * (member / options.size())
	if pair and member % 2:
		_stagger += 0.35

func drop_contact(actor: Runner) -> void:
	forget(actor)
	_nearby.erase(actor)
	if pair and pair.partner == actor:
		pair.assign(null, false)

func order(point: Vector3, priority := 50, ttl := 2.0, role := &"move", watch := Vector3.INF) -> bool:
	var new_task := role != task.role or priority != task.priority
	if not task.set_goal(point, priority, ttl, role, watch):
		return false
	_pilot.moving_goal = false
	if new_task:
		_pilot.shortcut = false
		_pilot.shortcut_time = 0.0
		_pilot._destination = Vector3.INF
		_pilot._path.clear()
		_pilot._replan = 0.0
	return true

func mark(point: Vector3, ttl := 4.0) -> bool:
	return order(point, Order.MARK, ttl, &"mark")

func forget(target: Runner) -> void:
	if _pilot.scanned == target:
		_pilot.scanned = null
	if _pilot._focus == target:
		_pilot._focus = null
		_pilot._aim = Vector3.INF
	if _focus == target:
		_focus = null
		_expire()

func hear(actor: Runner, at: Vector3, radius: float, kind: StringName) -> void:
	# A sound is only a bearing at the instant of emission. It carries no
	# target or team reference, so it can never grant aim through cover.
	if _focus or actor.hp <= 0 or radius <= 0.0 or not at.is_finite():
		return
	var eye := actor.eye()
	var diff := at - eye
	var square := diff.length_squared()
	if square >= radius * radius or square < 0.01:
		return
	if square > 14.0 * 14.0 and _glance_delay > 0.0:
		return
	var weight := 1.0 - square / (radius * radius)
	if kind == &"step" or kind == &"land":
		weight *= 1.30
	if weight <= _audibility or (_last_seen.is_finite() and _pursuit > 0.5):
		return
	var space := actor.get_world_3d().direct_space_state
	# Stop just short of the emission surface. An impact on this side of a
	# wall, or a foot on a floor, must not count as an intervening obstacle.
	var covered := not _pilot._clear(space, eye, at - diff.normalized() * 0.02)
	if covered:
		if square >= radius * radius * 0.25 or weight * 0.55 <= _audibility:
			return
		weight *= 0.55
	var direction := Vector2(diff.x, diff.z).normalized()
	if direction.is_zero_approx():
		return
	var bias := _pilot._rng.randf_range(0.055, 0.135) * _side
	direction = direction.rotated(bias * (2.1 if covered else 1.0))
	var distance := clampf(snappedf(sqrt(square), 2.0), 2.0, 10.0)
	_heard = actor.position + Vector3(direction.x, 0, direction.y) * distance
	_heard_kind = kind
	_last_seen = Vector3.INF
	_audibility = weight
	# Don't pull every squad off its lane to chase a shot across the arena.
	# A muffled report or a distant fight only prompts a look in that direction.
	_glance = covered or square > 14.0 * 14.0
	_glance_delay = 2.4
	_pursuit = 1.1 if _glance else 1.4

func _remember(target: Runner) -> void:
	if _heard.is_finite():
		_expire()
	_last_seen = target.position
	_pursuit = MEMORY[_pilot.skill]

func _expire() -> void:
	_pursuit = 0.0
	_glance = false
	_last_seen = Vector3.INF
	_heard = Vector3.INF
	_heard_kind = &""
	_audibility = 0.0

func _blocked(origin: Vector3, line: Vector3, allies: Array[Runner], spread := 0.0) -> bool:
	# Project each friendly cylinder onto the line of fire. Account for the
	# complete pellet cone and leave a little room for a moving teammate.
	var path := Vector2(line.x, line.z)
	var length_sq := maxf(path.length_squared(), 0.0001)
	for ally in allies:
		var offset := ally.position - origin
		var point := Vector2(offset.x, offset.z)
		var t := path.dot(point) / length_sq
		if t <= 0 or t >= 1:
			continue
		var margin := 0.12 + spread * t
		var radius := Runner.RADIUS + margin
		if point.distance_squared_to(path * t) > radius * radius:
			continue
		var height := Runner.CROUCHED if ally.crouched else Runner.STANDING
		var hit_y := line.y * t - offset.y
		if hit_y >= -margin and hit_y <= height + margin:
			return true
	return false

func _scan_enemies(actor: Runner, enemies: Array[Runner], allies: Array[Runner]) -> void:
	var space := actor.get_world_3d().direct_space_state
	var eye := actor.eye()
	_pilot.prepare_view(actor)
	var best := INF
	var choice: Runner
	for enemy in enemies:
		if enemy == actor:
			continue
		var offset := enemy.position - actor.position
		var square := offset.length_squared()
		if square >= 40.0 * 40.0 or square > (best + 7.5) * (best + 7.5):
			continue
		var aim := _pilot._sight(space, actor, enemy)
		if not aim.is_finite():
			continue
		var distance := sqrt(square)
		var score := distance
		# Prefer a muzzle pointed at us to a slightly closer retreating foe.
		if enemy.facing().dot(-offset) > 0.93 * distance:
			score -= 4.0
		if enemy == _focus:
			score -= 3.5
		if score >= best:
			continue
		if _blocked(eye, aim - eye, allies):
			score += 18.0
		if score < best:
			best = score
			choice = enemy
			_pilot.sample = aim
	_focus = choice
	_pilot.scanned = choice
	if choice:
		_remember(choice)

func _destination(actor: Runner, enemies: Array[Runner]) -> Vector3:
	_pilot.fixed_goal = false
	_pilot.directed = task.time > 0.0 and not ((_focus or (_last_seen.is_finite() and _pursuit > 0.0))
			and (melee_only or actor.weapon == Runner.Ballistics.BLADE or task.role in [&"attack", &"mark"]))
	if task.role == &"attack" and _heard.is_finite() and not _glance:
		_pilot.directed = false
	if _pilot.directed:
		_pilot.fixed_goal = true
		return task.point
	if _pursuit > 0 and not _glance:
		var point := _last_seen if _last_seen.is_finite() else _heard
		if actor.position.distance_squared_to(point) > 0.65:
			return point
		_expire()
	_pilot.fixed_goal = true
	while _leg < _lane.size():
		var marker := _lane[_leg]
		var bypass := task.remaining > 0.0 and _leg + 1 < _lane.size() and marker.distance_to(task.alert) < task.reach
		if not bypass and not _reached(actor.position, marker):
			return marker
		_leg += 1
	if enemies.is_empty():
		return actor.position if task.remaining > 0.0 else Vector3.INF
	if _reached(actor.position, _patrol[_waypoint]):
		_waypoint = (_waypoint + 1) % _patrol.size()
	if task.remaining > 0.0:
		for i in _patrol.size():
			if _patrol[_waypoint].distance_to(task.alert) >= task.reach:
				break
			_waypoint = (_waypoint + 1) % _patrol.size()
	return _patrol[_waypoint]

func _reached(feet: Vector3, marker: Vector3) -> bool:
	var diff := feet - marker
	if not _pilot.routes:
		return diff.length_squared() <= 1.5
	return absf(diff.y) < 0.9 and Vector2(diff.x, diff.z).length_squared() <= 0.04

func _find_angle(actor: Runner) -> void:
	# During the gap between bursts, favour a step behind cover. Check the
	# floor as well as the wall, especially on the bridge and short stairs.
	var space := actor.get_world_3d().direct_space_state
	var lateral := -_pilot.heading.orthogonal() * _side
	var can_move := _pilot._can_step(space, actor.position, lateral)
	if not can_move or _pilot._clear(space, _focus.eye(), actor.eye() + Vector3(lateral.x, 0, lateral.y)):
		if _pilot._can_step(space, actor.position, -lateral):
			_side = -_side
	_pilot._sidestep = _side

func _space_out(actor: Runner, cmd: Command) -> void:
	var face := _pilot.heading
	var direction := face * cmd.move.x - face.orthogonal() * cmd.move.y
	var pace := 0.69 if _stagger > 0 else 1.0
	for ally in _nearby:
		if not is_instance_valid(ally) or ally.hp <= 0:
			continue
		var offset := ally.position - actor.position
		if offset.length_squared() > 5.76 or absf(offset.y) > 1:
			continue
		var ahead := Vector2(offset.x, offset.z)
		if not cmd.sprint:
			# Two shooters stopping at the same corner must make room for one another.
			if ahead.length_squared() < 1:
				var away := -ahead.normalized() if not ahead.is_zero_approx() else face.orthogonal() * _side
				if _pilot._can_step(actor.get_world_3d().direct_space_state, actor.position, away):
					cmd.move = Vector2(face.dot(away), face.cross(away)) * 0.52
					return
			continue
		if direction.dot(ahead) <= 0 or absf(direction.cross(ahead)) >= 0.9:
			continue
		var gap := ahead.length()
		if gap < 1.15 and ally.velocity.length_squared() < 0.08 and _pilot._stalled < 0.5:
			# Pass a stationary shooter on the open side. Leave tight door
			# manoeuvres to the pilot if this does not get us moving.
			var side := direction.orthogonal().normalized()
			if side.dot(ahead) > 0:
				side = -side
			if _pilot._can_step(actor.get_world_3d().direct_space_state, actor.position, side):
				var pass_by := direction * 0.25 + side * 0.64
				cmd.move = Vector2(face.dot(pass_by), face.cross(pass_by))
				return
		pace = minf(pace, clampf((gap - 0.60) / 1.5, 0.33, 1))
	cmd.move *= pace

func _watch(actor: Runner, cmd: Command, at: Vector3, delta: float) -> void:
	var offset := at - actor.position
	if absf(offset.x) + absf(offset.z) < 0.05:
		return
	var turn := wrapf(atan2(offset.z, offset.x) - actor.yaw, -PI, PI)
	var yaw := clampf(turn, -Pilot.TURN_RATE * delta, Pilot.TURN_RATE * delta)
	# Preserve world-space steering while looking across the route.
	cmd.move = cmd.move.rotated(cmd.look.x - yaw)
	cmd.look.x = yaw
	_pilot.heading = Vector2.from_angle(actor.yaw + yaw)

func _local_move(cmd: Command, direction: Vector2) -> void:
	cmd.move = Vector2(_pilot.heading.dot(direction), _pilot.heading.cross(direction))
	cmd.sprint = true

func _sheltered(actor: Runner, threat: Vector3, offset: Vector3) -> bool:
	var space := actor.get_world_3d().direct_space_state
	var point := actor.position + offset
	# Check the edge facing the open lane as well as the centre. A thin
	# post hiding only the crosshair is not sufficient shelter.
	var edge := point - offset.normalized() * 0.28
	if _pilot._clear(space, threat, edge + Vector3.UP * 1.06) \
			or _pilot._clear(space, threat, point + Vector3.UP * 0.57):
		return false
	if not offset.is_zero_approx():
		for ally in _nearby:
			if ally.hp > 0 and ally.position.distance_squared_to(point) < 1.0:
				return false
		if not _pilot._straight(space, actor.position, point) or actor.test_move(actor.global_transform, offset):
			return false
	_duck = _pilot._clear(space, threat, edge + Vector3.UP * Runner.EYE)
	_shelter = point
	return true

func _seek_shelter(actor: Runner, threat: Vector3) -> void:
	# Probe once when reloading in contact. Retain a world-space position
	# after breaking sight, never a hidden enemy's current position.
	_searched = true
	if _sheltered(actor, threat, Vector3.ZERO):
		return
	var toward := threat - actor.position
	var flank := Vector3(-toward.z, 0, toward.x).normalized() * _side
	for distance: float in [1.15, 2.2, 3.25]:
		if _sheltered(actor, threat, flank * distance) or _sheltered(actor, threat, -flank * distance):
			return

func _reload_move(actor: Runner, cmd: Command, delta: float) -> void:
	if task.remaining > 0.0 or task.role in [&"use", &"move", &"carry", &"flank"]:
		_shelter = Vector3.INF
		return
	if not _searched and _focus and _pilot._reaction <= 0.0 and actor.is_on_floor():
		_seek_shelter(actor, _focus.eye())
	if not _shelter.is_finite():
		return
	if not _focus and _last_seen.is_finite():
		_watch(actor, cmd, _last_seen, delta)
	cmd.jump = false
	var motion := _shelter - actor.position
	if motion.length_squared() <= 0.04:
		cmd.move = Vector2.ZERO
		cmd.sprint = false
		# Brake before ducking. A sprint straight into crouch starts a slide.
		cmd.crouch = _duck and actor.velocity.length_squared() < 0.2
	else:
		_local_move(cmd, Vector2(motion.x, motion.z).limit_length(0.9) / 0.9)

func _follow_order(actor: Runner, cmd: Command, delta: float) -> void:
	if task.arrived(actor.position):
		cmd.move = Vector2.ZERO
		cmd.sprint = false
		cmd.jump = false
		if not _focus:
			if _heard.is_finite() and not _glance:
				_watch(actor, cmd, _heard, delta)
			elif task.watch.is_finite():
				_watch(actor, cmd, task.watch, delta)
			else:
				cmd.look.x = 0.0
				_pilot.heading = Vector2.from_angle(actor.yaw)
		return
	# Couriers have to touch the item or reach the base even under fire.
	# Escorts and guards can stop to return fire, then rejoin the group.
	if not cmd.sprint and task.role in [&"carry", &"move", &"flank"]:
		_local_move(cmd, _pilot._steer(actor, _pilot.steering_point, cmd, delta))

func _close_in(actor: Runner, cmd: Command) -> void:
	var diff := _focus.position - actor.position
	var direction := Vector2(diff.x, diff.z)
	if direction.length_squared() <= 1.10:
		cmd.move = Vector2.ZERO
		cmd.sprint = false
		return
	# A visible enemy can still stand on the far side of a railing or pit.
	# Keep following the route if the next metre is not walkable.
	direction = direction.normalized()
	if _pilot._can_step(actor.get_world_3d().direct_space_state, actor.position, direction):
		_local_move(cmd, direction)
	elif not cmd.sprint:
		var point := _pilot._lanes.get_point_position(_pilot._path[_pilot._leg]) \
				if _pilot._leg < _pilot._path.size() else _pilot._destination
		var move := Vector2(point.x - actor.position.x, point.z - actor.position.z)
		if move.is_finite():
			_local_move(cmd, move.limit_length(0.65) / 0.65)

func _rejoin(actor: Runner, space: PhysicsDirectSpaceState3D) -> bool:
	# After circling the hazard the old path can still point to its centre.
	# Skip only threatened vertices and only if the visible, level floor now
	# leads to the following corner. Never cut across a railing or drop.
	var next := _pilot._leg
	while next < _pilot._path.size():
		var point := _pilot._lanes.get_point_position(_pilot._path[next])
		if point.distance_to(task.alert) > task.reach + 0.40:
			break
		next += 1
	if next == _pilot._leg:
		return false
	var goal := _pilot._lanes.get_point_position(_pilot._path[next]) if next < _pilot._path.size() else _pilot._destination
	var motion := goal - actor.position
	if absf(motion.y) > 0.3 or motion.length_squared() > 144.0 or motion.dot(actor.position - task.alert) < 0:
		return false
	motion.y = 0.0
	if actor.test_move(actor.global_transform, motion):
		return false
	var samples := maxi(1, ceili(motion.length() / 0.55))
	for i in range(1, samples + 1):
		var step := actor.position + motion * (float(i) / samples)
		if _pilot._clear(space, step + Vector3.UP * 0.25, step - Vector3.UP * 0.45):
			return false
	_pilot._leg = next
	task.escape = Vector2(motion.x, motion.z).normalized()
	return true

func _avoid(actor: Runner, cmd: Command) -> void:
	var diff := actor.position - task.alert
	var away := Vector2(diff.x, diff.z)
	var distance := diff.length()
	if distance > task.reach + 1.45 or absf(diff.y) >= task.reach:
		return
	var intended := _pilot.heading * cmd.move.x - _pilot.heading.orthogonal() * cmd.move.y
	away = away.normalized() if not away.is_zero_approx() else _pilot.heading
	# A bot already outside the area can leave freely, but may not follow
	# its next patrol waypoint straight back into the same active hazard.
	if distance > task.reach + 0.40 and intended.dot(away) >= -0.02:
		return
	_pilot._stalled = 0.0
	_pilot._best = INF
	if task.retry <= 0.0:
		task.retry = 0.085
		task.escape = Vector2.ZERO
		var space := actor.get_world_3d().direct_space_state
		if distance > task.reach and _rejoin(actor, space):
			_local_move(cmd, task.escape)
			return
		var best := -INF
		var desired := away if distance <= task.reach else away.orthogonal() * _side
		for angle: float in [0.0, 0.58, -0.58, 1.14, -1.14, 1.57, -1.57]:
			var heading := desired.rotated(angle * _side)
			var gain := heading.dot(away)
			var score := 2.0 * gain + 0.45 * heading.dot(intended) if distance <= task.reach else \
					heading.dot(intended) + 0.25 * heading.dot(desired)
			if gain < -0.01 or score <= best or not _pilot._can_step(space, actor.position, heading):
				continue
			if actor.test_move(actor.global_transform, Vector3(heading.x, 0, heading.y) * 0.55):
				continue
			task.escape = heading
			best = score
	if task.escape.is_zero_approx():
		cmd.move = Vector2.ZERO
		cmd.sprint = false
	else:
		_local_move(cmd, task.escape)
	cmd.jump = false

func decide(actor: Runner, enemies: Array[Runner], allies: Array[Runner], delta: float,
		cmd: Command = null) -> Command:
	if cmd == null:
		cmd = Command.new()
	else:
		cmd.look = Vector2.ZERO
		cmd.move = Vector2.ZERO
		cmd.jump = false
		cmd.interact = false
		cmd.crouch = false
		cmd.sprint = false
		cmd.shoot = false
		cmd.aim = false
		cmd.reload = false
		cmd.switch_to = 0
	if actor.hp <= 0:
		return cmd
	if task.time > 0.0 or task.remaining > 0.0:
		task.advance(delta)
	if melee_only and actor.weapon != Runner.Ballistics.BLADE:
		if actor.has_weapon(Runner.Ballistics.BLADE):
			cmd.switch_to = Runner.Ballistics.BLADE
		return cmd
	_stagger -= delta
	_shift -= delta
	_glance_delay -= delta
	if _searched and not actor.reload_ticks:
		_searched = false
		_shelter = Vector3.INF
	if _pursuit > 0.0:
		_pursuit -= delta
		_audibility = maxf(0.0, _audibility - 0.78 * delta)
		if _pursuit <= 0:
			_expire()
	# Spread the scans over ten ticks. The selected enemy's sight line is
	# still tested by the pilot on every physics tick before any shot.
	if _focus and _focus not in enemies:
		forget(_focus)
	if _scan <= 0:
		_scan_enemies(actor, enemies, allies)
		_scan = SCAN_TICKS
		# Even two sprinting players close <2.2 m between scans. Only
		# neighbours inside five metres can enter the 2.4 m spacing radius.
		_nearby.clear()
		for ally in allies:
			if ally != actor and actor.position.distance_squared_to(ally.position) < 25:
				_nearby.append(ally)
	elif _focus:
		_pilot.prepare_view(actor)
	_scan -= 1
	var goal := _destination(actor, enemies)
	if not goal.is_finite():
		return cmd
	if not _focus and _pursuit > 0 and not _glance and not _pilot.directed and task.remaining <= 0.0 \
			and not _shelter.is_finite() and not (pair and pair.retreat > 0.0):
		# Turn to investigate a sound before continuing down the old route.
		# Seeing the target still requires a fresh scan and reaction time.
		var turn := wrapf(atan2(goal.z - actor.position.z, goal.x - actor.position.x) - actor.yaw, -PI, PI)
		if absf(turn) > 0.25:
			_pilot._aim = Vector3.INF
			cmd.look.x = clampf(turn, -Pilot.TURN_RATE * delta, Pilot.TURN_RATE * delta)
			return cmd
	if _pilot.loadout != actor.weapon:
		_pilot.select_range(actor.weapon)
	_pilot.pursue(actor, _focus, goal, delta, cmd)
	_pilot.scanned = null
	if _glance and not _focus and not _pilot.directed:
		_watch(actor, cmd, _heard, delta)
	if _focus:
		if _pilot._aim.is_finite():
			_remember(_focus)
		else:
			_focus = null
			_pilot._focus = null
	if cmd.shoot:
		var angles := Vector2(actor.yaw, actor.pitch) + cmd.look + actor.ballistics.aim()
		var direction := Vector3(cos(angles.x) * cos(angles.y), sin(angles.y), sin(angles.x) * cos(angles.y))
		var range_m := actor.position.distance_to(_focus.position)
		var cone := tan(actor.ballistics.deviation())
		if actor.weapon == 2:
			cone += Runner.Ballistics.PELLET_CONE
		elif actor.weapon == Guns.DOUBLE:
			cone += Guns.DOUBLE_CONE
		var eye := actor.eye()
		var end := eye + direction * maxf(0.1, range_m - Runner.RADIUS)
		if _blocked(eye, direction * range_m, allies, cone * range_m) \
				or not _pilot.sightline(actor.get_world_3d().direct_space_state, eye, end):
			cmd.shoot = false
			_pilot._pause = 0.62
			_shift = 0.46
		else:
			_pilot.confirm_shot(actor)
			if _pilot._pause > 0:
				_find_angle(actor)
	if _shift > 0 and not cmd.sprint and cmd.move.x >= 0:
		# Keep going in one direction until the line clears. Alternating
		# after each attempt can leave a pair stuck behind one another.
		var side := -_pilot.heading.orthogonal() * _side
		if _pilot._can_step(actor.get_world_3d().direct_space_state, actor.position, side):
			cmd.move.y = _side * 0.68
		else:
			_side = -_side
			cmd.move.y = 0
		_pilot._sidestep = _side
	if _stagger > 0.0 or not _nearby.is_empty():
		_space_out(actor, cmd)
	if _pilot.directed:
		_follow_order(actor, cmd, delta)
	if _focus and actor.weapon == Runner.Ballistics.BLADE:
		_close_in(actor, cmd)
	if pair:
		pair.move(self, actor, cmd, delta, _scan == SCAN_TICKS - 1)
	if (cmd.reload or actor.reload_ticks) and _pilot.skill >= Skill.STANDARD and not actor.one_round:
		_reload_move(actor, cmd, delta)
	if task.remaining > 0.0:
		_avoid(actor, cmd)
	return cmd
