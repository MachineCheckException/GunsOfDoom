extends "res://logic/match_variant.gd"
## Two mirrored escort runs. Count active simulation ticks instead of adding
## small float offsets at each corner. Both sides then cover exactly the same
## distance in the same time, including on the ramps.
const TURN := 5 * HZ
const SPEED := 1.8
const RADIUS := 3.0
const GATES := 3
const NOTICE := HZ / 5
const TEAMS := ["Красные", "Жёлтые"]
enum Motion { WAIT, PUSH, BLOCK }
const ACTIVITY := ["ждёт", "идёт", "блок"]

var attack := 0
var cargo := Vector3.ZERO
var motion := Motion.WAIT
var changing := false
var travel: Array[int] = [0, 0]
var elapsed: Array[int] = [0, 0]
var path_length := 0.0
var _path: Array[Vector3] = []
var _threshold: Array[int] = []
var _checkpoints: Array[Vector3] = []
var _serving := PackedInt32Array()
var _near: Array[int] = [0, 0]
var _started := 0
var _next_notice := 0
var _dirty := false
var _ray := PhysicsRayQueryParameters3D.new()

func begin() -> void:
	custom_clock = true
	custom_score = true
	_ray.collision_mask = Layout.mask(room.layout.arena)
	_path = Layout.objectives(room.layout.arena).route
	for i in range(1, _path.size()):
		path_length += _path[i - 1].distance_to(_path[i])
	for i in range(1, GATES + 1):
		_threshold.append(ceili(path_length * HZ * i / (SPEED * GATES)))
	_serving.resize(Wire.TEAM_SLOTS)
	status = {"stage": 1, "frozen": 0, "points": {}, "progress": 0, "total": roundi(path_length * 100.0)}
	_reset_track()

func joined() -> void:
	for f in room.fighters.values():
		status.points[f.slot] = 0
	_go()

func _at(metres: float) -> Vector3:
	for i in range(1, _path.size()):
		var length := _path[i - 1].distance_to(_path[i])
		if metres < length:
			return _path[i - 1].move_toward(_path[i], metres)
		metres -= length
	return _path[-1]

func _distance(side: int) -> float:
	return minf(path_length, travel[side] * SPEED / HZ)

func _reset_track() -> void:
	cargo = _path[0]
	motion = Motion.WAIT
	_checkpoints.clear()
	for i in range(1, GATES):
		_checkpoints.append(_at(path_length * i / GATES))
	_checkpoints.append(_path[-1])
	status.stage = attack + 1
	status.progress = 0
	status.marks = [cargo, _checkpoints[0]]

func _go() -> void:
	changing = false
	_started = room.tick
	_next_notice = _started
	_dirty = false
	var duration: int = room.rules.minutes * 60 * HZ
	# Matching a completed run can force a draw on its last tick. No time
	# after that could improve the second team's result.
	if attack and room.scores[0] == GATES:
		duration = elapsed[0]
	status.frozen = 0
	status.until = _started + duration
	room._seconds = ceili(float(duration) / HZ)
	room._invalidate_contacts()
	_label()
	publish()

func _label() -> void:
	status.title = "Груз %d/2" % (attack + 1)
	status.detail = "%s · %s · %d/3" % [TEAMS[attack], ACTIVITY[motion], room.scores[attack]]
	if attack:
		status.detail += " · цель " + _target()

func _target() -> String:
	if room.scores[0] == GATES:
		return "%.2f с" % (float(elapsed[0]) / HZ)
	return "%.2f м" % _distance(0)

func _swap() -> void:
	attack = 1
	changing = true
	_path.reverse()
	_reset_track()
	status.title = "Смена"
	status.detail = "Атакуют жёлтые · цель " + _target()
	status.until = room.tick + TURN
	room._seconds = TURN / HZ
	# A fresh life resets pending shots, reloads and lag history. The same
	# team keeps its original base and colour when the route reverses.
	for f in room.fighters.values():
		release(f)
		status.frozen |= 1 << f.slot
		f.respawn_bonus = false
		f.body.hp = 0
	for f in room.fighters.values():
		room._spawn(f)
	room._invalidate_contacts()
	publish()

func vulnerable(_f) -> bool:
	return not done and not changing

func leave(f, _member: Dictionary) -> void:
	# The replacement bot starts from zero even when it takes the same seat.
	status.points[f.slot] = 0
	_serving[f.slot] = 0

func before() -> void:
	if changing and room.tick >= status.until:
		_go()
	room._seconds = maxi(0, ceili(float(status.until - room.tick) / HZ))
	if changing:
		return
	if (room.tick - _started) % (HZ / 2) == 0:
		tactics.payload(attack, cargo, true)
		tactics.payload(1 - attack, cargo, false)

func _presence() -> void:
	_near.fill(0)
	_ray.to = cargo + Vector3.UP * 0.85
	for f in room.fighters.values():
		if f.eliminated or f.body.hp <= 0 or (f.id < 0 and not f.bot):
			continue
		if f.body.position.distance_squared_to(cargo) > RADIUS * RADIUS:
			continue
		# A player behind the container wall by the gate can be inside
		# the radius without actually being able to reach the cart.
		_ray.from = f.body.eye()
		if room._space.intersect_ray(_ray).is_empty():
			_near[f.team] |= 1 << f.slot

func _credit(slots: int) -> void:
	# One point per accumulated second escorting or stopping an escort.
	# Waiting in an empty zone earns no points.
	for f in room.fighters.values():
		if slots & (1 << f.slot):
			_serving[f.slot] += 1
			if _serving[f.slot] == HZ:
				_serving[f.slot] = 0
				status.points[f.slot] += 1

func _push() -> void:
	travel[attack] += 1
	elapsed[attack] = room.tick - _started
	var distance := _distance(attack)
	cargo = _at(distance)
	status.progress = roundi(distance * 100.0)
	status.marks[0] = cargo
	if travel[attack] >= _threshold[room.scores[attack]]:
		room.scores[attack] += 1
		status.marks[1] = _checkpoints[mini(GATES - 1, room.scores[attack])]

func _result() -> void:
	if travel[0] != travel[1]:
		var side := 0 if travel[0] > travel[1] else 1
		var gap := absf(_distance(1) - _distance(0))
		finish(side, "%s дальше на %.2f м" % [TEAMS[side], gap])
	elif elapsed[0] != elapsed[1]:
		var side := 0 if elapsed[0] < elapsed[1] else 1
		var gap := float(absi(elapsed[1] - elapsed[0])) / HZ
		finish(side, "%s быстрее на %.2f с" % [TEAMS[side], gap])
	else:
		finish(-1, "Одинаковый путь и время")
	status.title = "Ничья" if winner < 0 else "Финиш"
	status.detail = status.reason
	status.until = 0

func after() -> void:
	if changing or room.tick <= _started:
		return
	var prior := motion
	var previous: int = room.scores[attack]
	_presence()
	if not _near[attack]:
		motion = Motion.WAIT
	elif _near[1 - attack]:
		motion = Motion.BLOCK
		_credit(_near[1 - attack])
	else:
		motion = Motion.PUSH
		_credit(_near[attack])
		_push()
	# Count motion on the final tick before settling the leg. A second
	# team ahead of an incomplete run has already won.
	if (attack and travel[1] > travel[0]) or room.scores[attack] == GATES or room.tick >= status.until:
		if attack:
			_result()
		else:
			_swap()
		return
	if motion != prior or previous != room.scores[attack]:
		_label()
		_dirty = true
	# Reconnects see the current position. Coalesce ordinary movement
	# and gate-edge jitter into five notices per second, except milestones.
	if motion == Motion.PUSH:
		_dirty = true
	if previous != room.scores[attack] or (_dirty and room.tick >= _next_notice):
		_dirty = false
		_next_notice = room.tick + NOTICE
		publish()
