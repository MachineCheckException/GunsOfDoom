extends "res://logic/match_variant.gd"
## One portable case and one delivery. The spectator snapshot is also the
## opponent's view. Movement packets must never become objective signals.
const Orders = preload("res://logic/escape_orders.gd")
const Plan = preload("res://logic/escape_plan.gd")
const HOLD := 18 * HZ
const REACH := 1.4
const REFRESH := HZ / 5
var depot: Vector3
var exits: Array[Vector3] = []
var slot := -1
var team := -1
var cargo := Vector3.ZERO
var _ready_at := 0
var _next_update := 0
var _orders_due := 0
var _last_stage := -1
var _ray := PhysicsRayQueryParameters3D.new()

func begin() -> void:
	custom_score = true
	separate_views = true
	var plan := Layout.objectives(room.layout.arena)
	depot = plan.center
	exits = [plan.a, plan.b]
	_ray.collision_mask = room._shot_ray.collision_mask
	_ray.hit_from_inside = true
	status = {"stage": Plan.DEPOT, "marks": [depot, exits[0], exits[1]], "carrier": -1,
		"until": 0, "points": {}, "progress": 0, "total": 0}
	_reset()

func joined() -> void:
	tactics = Orders.new(room, room.layout.arena)
	for f in room.fighters.values():
		status.points[f.slot] = 0

func for_side(side: int) -> Dictionary:
	var obj := summary()
	if slot < 0 or side < 0 or side != team:
		return obj
	obj.carrier = slot
	obj.marks[0] = cargo
	if status.stage == Plan.TRANSIT:
		obj.title = "ГРУЗ У НАС"
		obj.detail = "A · насосная %d с     B · галерея %d с" % Plan.SECONDS
	elif Plan.blocked(status.stage):
		obj.detail = "Выбейте врага из круга"
	else:
		obj.detail = "Прикройте груз до вывоза"
	return obj

func _clear_pad() -> void:
	status.total = 0
	status.progress = 0

func _reset() -> void:
	_clear_pad()
	slot = -1
	team = -1
	cargo = depot
	status.marks[0] = depot
	status.stage = Plan.DEPOT
	status.until = 0
	status.title = "ГРУЗ В ЦЕХУ"
	status.detail = "Заберите кейс и выведите через A или B"
	_ready_at = room.tick + HZ / 2

func _present(f) -> bool:
	return f and (f.bot or f.id > 0) and not f.eliminated and f.body.hp > 0 and f.respawn <= 0

func _clear(start: Vector3, end: Vector3) -> bool:
	_ray.from = start
	_ray.to = end
	return room._space.intersect_ray(_ray).is_empty()

func _touch(f, point: Vector3, radius: float) -> bool:
	var feet: Vector3 = f.body.position
	if absf(feet.y - point.y) > 1.1 or feet.distance_squared_to(point) > radius * radius:
		return false
	return _clear(f.body.eye(), point + Vector3.UP * .52)

func _take() -> void:
	var nearest = null
	var distance := INF
	for f in room.fighters.values():
		if not _present(f) or not _touch(f, cargo, REACH):
			continue
		# Two opposing simultaneous touches lock pickup. A lower team slot
		# or an earlier packet in the same simulation tick has no advantage.
		if nearest and nearest.team != f.team:
			return
		var d: float = f.body.position.distance_squared_to(cargo)
		if d < distance or (d == distance and f.slot < nearest.slot):
			distance = d
			nearest = f
	if nearest:
		slot = nearest.slot
		team = nearest.team
		cargo = nearest.body.position
		_transit()
		_next_update = room.tick
		publish()

func _transit() -> void:
	_clear_pad()
	status.stage = Plan.TRANSIT
	status.title = "ПЕРЕХВАТ"
	status.detail = "Последняя отметка груза · прикройте выходы"
	status.until = 0

func _drop(f) -> void:
	if done or f.slot != slot:
		return
	slot = -1
	team = -1
	_clear_pad()
	var origin: Vector3 = f.body.position + Vector3.UP * .4
	_ray.from = origin
	_ray.to = origin - Vector3.UP * 8
	var floor_hit: Dictionary = room._space.intersect_ray(_ray)
	if floor_hit.is_empty() or floor_hit.normal.y < .65:
		_reset()
	else:
		cargo = floor_hit.position
		status.marks[0] = cargo
		status.stage = Plan.DROPPED
		status.title = "ГРУЗ НА ЗЕМЛЕ"
		status.detail = "Подберите кейс до возврата в цех"
		status.until = room.tick + HOLD
		_ready_at = room.tick + HZ / 3
	publish()

func _credit(f, amount: int) -> void:
	status.points[f.slot] = status.points.get(f.slot, 0) + amount

func death(victim, attacker) -> void:
	if not done and victim.slot == slot and attacker and victim.team != attacker.team:
		_credit(attacker, 1)
	_drop(victim)

func disconnected(f) -> void:
	_drop(f)

func leave(f, _member: Dictionary) -> void:
	_drop(f)
	status.points.erase(f.slot)

func _seen(at: Vector3) -> bool:
	var point := at + Vector3.UP * .94
	for f in room.fighters.values():
		if f.team == team or not _present(f):
			continue
		var eye: Vector3 = f.body.eye()
		var yaw: float = f.body.yaw
		var pitch: float = f.body.pitch
		var look := Vector3(cos(yaw) * cos(pitch), sin(pitch), sin(yaw) * cos(pitch))
		if look.dot(eye.direction_to(point)) < .62 or not _clear(eye, point):
			continue
		if room.pings.smoke.is_valid() and room.pings.smoke.call(eye, point):
			continue
		return true
	return false

func _signal(at: Vector3) -> void:
	var changed := cargo.distance_squared_to(at) >= .04
	cargo = at
	var known: Vector3 = status.marks[0]
	if known.distance_squared_to(at) >= .04 and _seen(at):
		status.marks[0] = at
		changed = true
	if changed:
		publish()

func _deliver(runner, exit_id: int) -> void:
	var point := exits[exit_id]
	var enemy := false
	var partner = null
	for f in room.fighters.values():
		if f.slot == slot or not _present(f):
			continue
		if f.team == team:
			if _touch(f, point, Plan.RADIUS + 2.0):
				partner = f
		elif _touch(f, point, Plan.RADIUS):
			enemy = true
	var stage: int = (Plan.BLOCK_A if enemy else Plan.EXTRACT_A) + exit_id
	var changed: bool = status.stage != stage
	if changed:
		if Plan.site(status.stage) != exit_id:
			_clear_pad()
			room.noise(-1, point, 64.0)
		status.stage = stage
		status.total = Plan.SECONDS[exit_id] * HZ
		# The public signal is fixed at the door, never on a hidden runner.
		status.marks[0] = point
		status.title = ("СПОР  " if enemy else "ВЫВОЗ  ") + Plan.SITES[exit_id]
		status.detail = "Удерживайте круг" if enemy else "Остановите вывоз · встаньте в круг"
	if not enemy:
		status.progress += 1
	if status.progress >= status.total:
		room.scores[team] = 1
		_credit(runner, 3)
		if partner:
			_credit(partner, 1)
		status.stage = Plan.OUT
		status.title = "ГРУЗ ВЫВЕЗЕН"
		status.detail = Plan.NAMES[exit_id]
		slot = -1
		finish(team, "Побег через " + Plan.SITES[exit_id])
	elif changed or room.tick >= _next_update:
		cargo = runner.body.position
		_next_update = room.tick + REFRESH
		publish()

func before() -> void:
	if _last_stage == status.stage and room.tick < _orders_due:
		return
	_last_stage = status.stage
	_orders_due = room.tick + HZ / 2
	for side in 2:
		(tactics as Orders).escape(side, for_side(side))

func after() -> void:
	if done:
		return
	if slot < 0:
		if status.until and room.tick >= status.until:
			_reset()
			publish()
		elif room.tick >= _ready_at:
			_take()
		return
	var f = by_slot(slot)
	if not f:
		_reset()
		publish()
		return
	if not _present(f):
		_drop(f)
		return
	for i in 2:
		if _touch(f, exits[i], Plan.RADIUS):
			_deliver(f, i)
			return
	if status.stage != Plan.TRANSIT:
		_transit()
		cargo = f.body.position
		publish()
	if room.tick >= _next_update:
		_next_update = room.tick + REFRESH
		_signal(f.body.position)
