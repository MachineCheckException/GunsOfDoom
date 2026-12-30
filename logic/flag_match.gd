extends "res://logic/match_variant.gd"
## Flags are indexed by their original team. A neutral snapshot contains
## only bases, publicly dropped flags and a carrier's last confirmed sighting.
const RETURN := 15 * HZ
const REACH := 1.55
const INTERVAL := 14
const LIMIT := 3
var home: Array[Vector3] = []
var known: Array[Vector3] = []
var actual: Array[Vector3] = []
var carried: Array[int] = [-1, -1]
var expires: Array[int] = [0, 0]
var safe: Array[int] = [0, 0]
var _next_update := 0
var _next_orders := 0

func begin() -> void:
	custom_score = true
	separate_views = true
	var plan := Layout.objectives(room.layout.arena)
	home = [plan.red, plan.yellow]
	actual = home.duplicate()
	known = home.duplicate()
	status = {"title": "ДО ТРЁХ", "detail": "Доставьте флаг на свою базу", "stage": 0,
			"marks": [home[0], home[1], home[0], home[1]], "points": {}, "carrier": -1, "star": -1}

func joined() -> void:
	for f in room.fighters.values():
		status.points[f.slot] = 0

func for_side(team: int) -> Dictionary:
	var obj := summary()
	if team not in [0, 1]:
		return obj
	var enemy := 1 - team
	if carried[enemy] >= 0:
		obj.marks[enemy] = actual[enemy]
		obj["carrier" if enemy else "star"] = carried[enemy]
		obj.title = "ДОМОЙ"
		obj.detail = "Сначала верните свой флаг" if _missing(team) else "Проводите носителя на базу"
	elif _missing(team):
		obj.title = "ВЕРНУТЬ"
		obj.detail = "Коснитесь флага" if expires[team] else "Отмечено последнее место"
	return obj

func _missing(side: int) -> bool:
	return carried[side] >= 0 or expires[side] > 0

func _update() -> void:
	status.stage = 0
	status.until = 0
	for side in 2:
		if carried[side] >= 0:
			status.stage |= 1 << side
		elif expires[side]:
			status.stage |= 4 << side
			status.until = mini(expires[side], status.until) if status.until else expires[side]
		status.marks[side] = known[side]
	publish()

func _reset(side: int) -> void:
	actual[side] = home[side]
	known[side] = home[side]
	carried[side] = -1
	expires[side] = 0
	safe[side] = room.tick + HZ
	_update()

func _credit(f, points: int) -> void:
	status.points[f.slot] = status.points.get(f.slot, 0) + points

func _touch(f, point: Vector3) -> bool:
	if f.body.position.distance_squared_to(point) > REACH * REACH:
		return false
	var ray := PhysicsRayQueryParameters3D.create(f.body.eye(), point + Vector3.UP * 0.62, room._shot_ray.collision_mask)
	return room._space.intersect_ray(ray).is_empty()

func _closest(team: int, point: Vector3):
	var best = null
	var distance := INF
	for f in room.fighters.values():
		if f.team != team or (not f.bot and f.id <= 0) or f.body.hp <= 0 or f.eliminated or not _touch(f, point):
			continue
		var d: float = point.distance_squared_to(f.body.position)
		if d < distance or (d == distance and f.slot < best.slot):
			distance = d
			best = f
	return best

func _drop(f) -> void:
	var side: int = 1 - f.team
	if side not in [0, 1] or carried[side] != f.slot:
		return
	var from: Vector3 = f.body.position + Vector3.UP * 0.45
	var hit: Dictionary = room._space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 8, room._shot_ray.collision_mask))
	if hit.is_empty() or hit.normal.y < 0.5:
		_reset(side)
		return
	actual[side] = hit.position
	known[side] = hit.position
	carried[side] = -1
	expires[side] = room.tick + RETURN
	_update()

func death(victim, _attacker) -> void:
	_drop(victim)

func disconnected(f) -> void:
	_drop(f)

func leave(f, _member: Dictionary) -> void:
	_drop(f)
	status.points.erase(f.slot)

func _seen(side: int, point: Vector3) -> bool:
	var target := point + Vector3.UP * 0.94
	for f in room.fighters.values():
		if f.team != side or (not f.bot and f.id < 0) or f.body.hp <= 0 or f.eliminated:
			continue
		var eye: Vector3 = f.body.eye()
		var yaw: float = f.body.yaw
		var pitch: float = f.body.pitch
		var look := Vector3(cos(yaw) * cos(pitch), sin(pitch), sin(yaw) * cos(pitch))
		if look.dot(eye.direction_to(target)) < 0.62:
			continue
		if room.pings.smoke.is_valid() and room.pings.smoke.call(eye, target):
			continue
		if room._space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, target, room._shot_ray.collision_mask)).is_empty():
			return true
	return false

func before() -> void:
	if room.tick < _next_orders:
		return
	for team in 2:
		var enemy := 1 - team
		var goal := known[team]
		if carried[team] >= 0 and goal.distance_squared_to(home[team]) < 0.25:
			goal = Vector3.INF
		tactics.flag(team, goal, actual[enemy], carried[enemy])
	_next_orders = room.tick + HZ / 2

func after() -> void:
	var refresh: bool = room.tick >= _next_update
	if refresh:
		_next_update = room.tick + INTERVAL
	# Returns win simultaneous touches, including a return on the last tick.
	for side in 2:
		if expires[side]:
			var defender = _closest(side, actual[side])
			if defender or room.tick >= expires[side]:
				if defender:
					_credit(defender, 1)
				_reset(side)
		if carried[side] < 0 and room.tick >= safe[side]:
			var runner = _closest(1 - side, actual[side])
			if runner:
				carried[side] = runner.slot
				actual[side] = runner.body.position
				expires[side] = 0
				_update()
	for side in 2:
		if carried[side] < 0:
			continue
		var f = by_slot(carried[side])
		if not f:
			_reset(side)
			continue
		var team := 1 - side
		if not _missing(team) and _touch(f, home[team]):
			room.scores[team] += 1
			_credit(f, 3)
			_reset(side)
			if room.scores[team] >= LIMIT:
				finish(team, "Три доставки флага")
				return
		elif refresh:
			var at: Vector3 = f.body.position
			if actual[side].distance_squared_to(at) >= 0.05 or known[side].distance_squared_to(at) >= 0.05:
				var previous := actual[side]
				actual[side] = at
				if _seen(side, at):
					known[side] = at
					_update()
				elif previous.distance_squared_to(at) >= 0.05:
					publish()
