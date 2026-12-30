extends "res://logic/match_variant.gd"
## One life per seat, a single transferable charge and two mutually exclusive
## clocks. The combat ledger belongs to the room, round cash to Budget.
const Budget = preload("res://logic/charge_budget.gd")
const Bases = preload("res://logic/team_spawns.gd")
# Surveyed triangles on both Full bases. Everyone starts within trade range.
const TRIOS := [[46, 50, 56], [44, 51, 53]]
const SHIFT := [[5, 4, 5, 6, 7], [4, 5, 4, 2, 3]]
enum Phase { BUY, FIGHT, PLANT, ARMED, DEFUSE, RESULT }
const BUY := 15 * HZ
const BATTLE := 90 * HZ
const PLANT := 3 * HZ
const BURN := 35 * HZ
const DISARM := 5 * HZ
const RESULT := 5 * HZ
const SITE_REACH := 2.1
const DEFUSE_REACH := 1.65
const PICKUP := 1.4
const TEAMS := ["Красные", "Жёлтые"]

var budget := Budget.new()
var attack := 0
var sites: Array[Vector3] = []
var dual := false
var dropped := Vector3.INF
var site := -1
var _safe := Vector3.INF
var _dropped_at := 0
var _next_order := 0
var _buy_replacement := -1
var _dirty := false
var _ray := PhysicsRayQueryParameters3D.new()

func begin() -> void:
	custom_clock = true
	custom_score = true
	separate_views = true
	_ray.collision_mask = Layout.mask(room.layout.arena)
	var goals := Layout.objectives(room.layout.arena)
	dual = room.layout.arena != Layout.TERMINAL
	sites = [goals.a, goals.b if dual else goals.a]
	status = {"stage": Phase.BUY, "out": 0, "frozen": 0, "points": {}, "carrier": -1,
			"star": -1, "progress": 0, "total": 0, "marks": sites.duplicate()}

func summary() -> Dictionary:
	# Reconnects, spectators and unknown sides must only receive public
	# information. Even an in-progress plant would reveal a timing cue.
	var view := super.summary()
	if view.stage < Phase.ARMED:
		view.carrier = -1
		view.marks.resize(2)
		if view.stage == Phase.PLANT:
			view.stage = Phase.FIGHT
			view.title = "Раунд %d" % budget.number
			view.progress = 0
			view.total = 0
	return view

func for_side(team: int) -> Dictionary:
	return status.duplicate(true) if team == attack else summary()

func joined() -> void:
	for f in room.fighters.values():
		status.points[f.slot] = 0
	_new_round()

func base_team(f) -> int:
	# Team identity and personal statistics persist after the change of ends.
	return f.team ^ attack

func spawn(f) -> bool:
	# Replacing a departed player never gives the seat another life.
	if status.out & (1 << f.slot):
		f.eliminated = true
		f.respawn = 0
		f.body.hp = 0
		return true
	var member: int = f.slot % Wire.TEAM_SIZE
	var base := base_team(f)
	f.body.world_mask(Layout.mask(room.layout.arena))
	if room.layout.arena == Layout.FULL:
		var index: int = TRIOS[base][member]
		room._start_life(f, index, Bases.feet(base, index), Bases.yaw(base, index))
	elif room.layout.arena == Layout.FACTORY:
		# Three players in the central bay and two at a side gate. Use the
		# central door's surveyed exit for the third, staggered spawn too.
		# Rotate who starts at the side door. An early win should not repeat
		# the very same weapon matchups on every approach of the half.
		var turn := maxi(0, budget.number - 1) % (Budget.SWITCH - 1)
		member = (member + turn) % int(room.rules.size)
		if room.rules.size == 4 and member >= 2:
			member += 1 # Keep a complete pair on each side of the assembly area.
		var index: int = base * (room.layout.team_spawn_count() >> 1) + SHIFT[base][member]
		var at: Vector3 = room.layout.feet(index)
		if member == 2:
			at.x += 1.65 if base == 0 else -1.65
			at.z = 0.0
		room._start_life(f, index, at, room.layout.yaw(index))
	else:
		# Opposite docking lanes give attackers a short approach to A.
		var half: int = room.layout.team_spawn_count() >> 1
		var index := half - 2 + member if base == 0 else half + 1 - member
		room._start_life(f, index, room.layout.feet(index), room.layout.yaw(index))
	if f.slot == _buy_replacement:
		_buy_replacement = -1
		f.body.credits = Budget.OPENING
		budget.equip_bot(f)
	return true

func _clock(duration: int) -> void:
	status.until = room.tick + duration
	room._seconds = duration / HZ

func _freeze() -> void:
	room.ground.clear()
	room.trade.pending.clear()
	if room.devices:
		room.devices.reset_round()
	for f in room.fighters.values():
		status.frozen |= 1 << f.slot
		release(f)
	room._invalidate_contacts()

func _new_round() -> void:
	if not budget.start(budget.number + 1, room.fighters.values()):
		return
	attack = int(budget.number >= Budget.SWITCH)
	status.out = 0
	status.reason = ""
	status.carrier = -1
	status.marks = sites.duplicate()
	site = -1
	dropped = Vector3.INF
	_phase(Phase.BUY)
	_clock(BUY)
	_freeze()
	var eligible: Array[int] = []
	for f in room.fighters.values():
		if budget.number > 1:
			var keep := budget.keeps(f)
			room.keep_devices(keep)
			room._spawn(f)
			if keep:
				room.keep_devices(false)
				budget.restore(f)
		budget.equip_bot(f)
		if f.team == attack and _active(f):
			eligible.append(f.slot)
	if not eligible.is_empty():
		eligible.sort()
		var first := 1 if attack == 0 else Budget.SWITCH
		_take(by_slot(eligible[(budget.number - first) % eligible.size()]))
	else:
		# A whole side can be suspended while its last round concludes.
		for f in room.fighters.values():
			if f.team == attack:
				_safe = f.body.position
				_drop()
				break

func _fight() -> void:
	status.frozen = 0
	room.ground.enabled = true
	room.trade.pending.clear()
	room._invalidate_contacts()
	for f in room.fighters.values():
		release(f)
		f.body.shop_mask = 0
	_phase(Phase.FIGHT)
	_clock(BATTLE)

func _phase(next: int) -> void:
	status.stage = next
	status.progress = 0
	status.total = PLANT if next == Phase.PLANT else (DISARM if next == Phase.DEFUSE else 0)
	status.star = -1
	var mark := "B" if site == 1 else "A"
	var names := ["Закупка", "Раунд %d" % budget.number, "Установка", "Заряд " + mark, "Снятие", "Итог %d" % budget.number]
	status.title = names[next]
	status.detail = "%s атакуют %s" % [TEAMS[attack], "A или B" if dual else "A"]
	if next in [Phase.ARMED, Phase.DEFUSE]:
		status.detail = "%s · обезвредьте заряд на %s" % [TEAMS[1 - attack], mark]
	_dirty = true
	_next_order = 0

func _active(f) -> bool:
	return f and not f.eliminated and f.body.hp > 0 and (f.bot or f.id > 0)

func vulnerable(_f) -> bool:
	return status.stage != Phase.BUY and status.stage != Phase.RESULT

func shop(f) -> bool:
	return status.stage == Phase.BUY and _active(f)

func reward(f, reason: int) -> bool:
	return budget.reward(room, f, reason)

func _near(f, at: Vector3, radius: float) -> bool:
	var pos: Vector3 = f.body.position
	if absf(pos.y - at.y) > 1.2 or pos.distance_squared_to(at) > radius * radius:
		return false
	_ray.from = f.body.eye()
	_ray.to = at + Vector3.UP * 0.55
	return room._space.intersect_ray(_ray).is_empty()

func _remember(f) -> void:
	var pos: Vector3 = f.body.position
	if not pos.is_finite() or pos.length() > 200.0 or room.layout.fell(pos):
		return
	_ray.from = pos + Vector3.UP * 0.34
	_ray.to = pos - Vector3.UP * 2.0
	var hit: Dictionary = room._space.intersect_ray(_ray)
	if not hit.is_empty() and hit.normal.y > 0.65 and not room.layout.fell(hit.position):
		_safe = hit.position

func _take(f) -> void:
	status.carrier = f.slot
	status.marks = sites.duplicate()
	dropped = Vector3.INF
	_safe = f.body.position
	_next_order = 0
	_dirty = true

func _drop() -> void:
	status.carrier = -1
	dropped = _safe
	_dropped_at = room.tick
	status.marks = [sites[0], sites[1], dropped]
	_next_order = 0
	_dirty = true

func _recover() -> void:
	if not dropped.is_finite() or room.tick <= _dropped_at:
		return
	var closest
	var distance := INF
	for f in room.fighters.values():
		if f.team != attack or not _active(f) or not _near(f, dropped, PICKUP):
			continue
		var d: float = f.body.position.distance_squared_to(dropped)
		if d < distance or (d == distance and f.slot < closest.slot):
			distance = d
			closest = f
	if closest:
		_take(closest)

func _cancel(f) -> void:
	release(f)
	if status.stage == Phase.PLANT:
		site = -1
		_phase(Phase.FIGHT)
	elif status.stage == Phase.DEFUSE:
		_phase(Phase.ARMED)

func disconnected(f) -> void:
	if f.slot == status.carrier:
		_remember(f)
		_cancel(f)
		_drop()
	elif f.slot == status.star:
		_cancel(f)

func death(victim, _attacker) -> void:
	victim.eliminated = true
	victim.respawn = 0
	victim.respawn_bonus = false
	status.out |= 1 << victim.slot
	disconnected(victim)
	_next_order = 0
	_dirty = true

func leave(f, _member: Dictionary) -> void:
	disconnected(f)
	status.points[f.slot] = 0
	if status.stage == Phase.BUY:
		_buy_replacement = f.slot
	else:
		status.out |= 1 << f.slot
	_dirty = true

func _ready(f) -> bool:
	if not _active(f) or f.body.mantle.remaining or f.body.salvo or f.body.reload_ticks:
		return false
	if f.bot:
		return tactics.charge_actor(f.team) == f.slot and room.bot_at_goal(f.slot) and not room.bot_has_contact(f.slot)
	return interacting(f)

func _reachable(f, placing: bool) -> int:
	# Lock the hold to a single site. An interrupted attempt must start
	# from zero even when a new input arrives at the other objective.
	var radius := SITE_REACH if placing else DEFUSE_REACH
	if site >= 0:
		return site if _near(f, sites[site], radius) else -1
	if placing:
		if _near(f, sites[0], radius):
			return 0
		if dual and _near(f, sites[1], radius):
			return 1
	return -1

func command(f, cmd) -> void:
	if not vulnerable(f):
		return
	var placing: bool = f.slot == status.carrier
	var removing: bool = f.team != attack and (status.stage == Phase.ARMED or f.slot == status.star)
	if not (placing or removing) or not _ready(f):
		return
	if _reachable(f, placing) < 0:
		return
	# Movement is allowed. Leaving the radius cancels the hold immediately.
	cmd.shoot = false
	cmd.aim = false
	cmd.reload = false
	cmd.switch_to = 0

func _hold(f, placing: bool) -> void:
	var at := _reachable(f, placing) if _ready(f) and f.body.is_on_floor() else -1
	if at < 0:
		if status.total:
			_cancel(f)
		return
	if not status.total:
		_phase(Phase.PLANT if placing else Phase.DEFUSE)
		if placing:
			site = at
		else:
			status.star = f.slot
	status.progress += 1
	if status.progress % (HZ / 5) == 0:
		_dirty = true
	if status.progress < status.total:
		return
	status.points[f.slot] += 1
	release(f)
	if placing:
		status.carrier = -1
		status.marks = [sites[0], sites[1], sites[site]]
		_phase(Phase.ARMED)
		_clock(BURN)
	else:
		_resolve(1 - attack, "Заряд обезврежен")

func _defender():
	if status.star >= 0:
		return by_slot(status.star)
	var best
	for f in room.fighters.values():
		if f.team == attack or not _ready(f) or not f.body.is_on_floor() or not _near(f, sites[site], DEFUSE_REACH):
			continue
		if not best or (best.bot and not f.bot) or (best.bot == f.bot and f.slot < best.slot):
			best = f
	return best

func _resolve(team: int, why: String) -> void:
	if not budget.settle(budget.number, team, room.fighters.values()):
		return
	room.scores[team] += 1
	_freeze()
	_phase(Phase.RESULT)
	_clock(RESULT)
	status.carrier = -1
	status.marks = sites.duplicate()
	dropped = Vector3.INF
	status.reason = "%s · %s" % [TEAMS[team], why]
	status.detail = "Красные +%d · жёлтые +%d" % [budget.payout[0], budget.payout[1]]
	if budget.number == Budget.SWITCH - 1:
		status.detail += " · смена сторон"

func before() -> void:
	if room.tick >= status.until:
		if status.stage == Phase.BUY:
			_fight()
		elif status.stage == Phase.RESULT:
			if room.rules.limit in room.scores:
				status.until = 0
				finish(room.scores.find(room.rules.limit), status.reason)
				return
			_new_round()
	room._seconds = maxi(0, ceili(float(status.until - room.tick) / HZ))
	if not vulnerable(null) or room.tick < _next_order:
		return
	_next_order = room.tick + HZ / 2
	var armed: bool = status.stage >= Phase.ARMED
	var aim := _destination()
	tactics.charge(attack, true, aim, status.carrier, dropped, armed, attack == 1)
	# Give the defence both public sites, never the carrier's identity,
	# chosen route, dropped charge or the current plant attempt.
	var known := aim if armed or not dual else Vector3.INF
	tactics.charge(1 - attack, false, known, -1, Vector3.INF, armed, attack == 1)

func _destination() -> Vector3:
	if site >= 0:
		return sites[site]
	if not dual:
		return sites[0]
	# Split openings across the two sites. A human leader can redirect
	# the escort by approaching the other site.
	var runner = by_slot(status.carrier)
	if runner and not runner.bot:
		for at in sites:
			if runner.body.position.distance_squared_to(at) <= 16.0 * 16.0:
				return at
	return sites[(budget.number - 1) % 2]

func _battle() -> void:
	var alive := 0
	for f in room.fighters.values():
		if not f.eliminated and f.body.hp > 0:
			alive |= 1 << f.team
	var armed: bool = status.stage >= Phase.ARMED
	if not armed and not (alive & (1 << attack)):
		_resolve(1 - attack, "Атака выбыла")
	elif not (alive & (1 << (1 - attack))):
		_resolve(attack, "Защита выбыла")
	elif armed:
		var defender = _defender()
		if defender:
			_hold(defender, false)
		# Complete the hold on the very last tick before allowing the fuse
		# to decide the round. The settlement guard also rejects duplicates.
		if room.tick >= status.until:
			_resolve(attack, "Заряд взорвался")
	else:
		var carrier = by_slot(status.carrier)
		if carrier:
			if room.tick % 5 == 0:
				_remember(carrier)
			_hold(carrier, true)
		if room.tick >= status.until:
			_resolve(1 - attack, "Время вышло")

func after() -> void:
	if dropped.is_finite():
		_recover()
	if vulnerable(null):
		_battle()
	if _dirty:
		_dirty = false
		publish()
