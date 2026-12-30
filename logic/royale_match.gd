extends "res://logic/match_variant.gd"
## Short free-for-all. Check the last survivor after a full tick, including
## every zone casualty. Simultaneous losses share their placement.
const Zone = preload("res://logic/royale_zone.gd")
const SUPPLIES := [1, 3, Guns.TRIDENT, Guns.WHISPER, Guns.FANG, 1, 3, Guns.TRIDENT, 3, 1, Guns.WHISPER, Guns.FANG]
const LATE := [Guns.PIKE, Guns.RIVET, Guns.FANG, Guns.TRIDENT]
const DECIDE := 14
var zone := Zone.new()
var alive := 0
var _route := 0
var _start := 0
var _landings: Array[int] = []
var _first: Array[int] = []
var _eliminations: Array[int] = []
var _holds := PackedVector3Array()
var _cover := PackedVector3Array()
var _last_close := false
var _last_emergency := false

func _shuffle(entries: Array) -> void:
	for i in range(entries.size() - 1, 0, -1):
		var other: int = room._rng.randi_range(0, i)
		var prev = entries[i]
		entries[i] = entries[other]
		entries[other] = prev

func begin() -> void:
	custom_clock = true
	custom_score = true
	own_departures = true
	room.ground.enabled = true
	_route = room._rng.randi_range(0, Zone.ROUTES.size() - 1)
	_start = room.tick
	alive = room.rules.size
	status = {"out": 0, "points": {}}
	_landings.assign(range(Zone.LANDINGS.size()))
	_shuffle(_landings)
	var guns := SUPPLIES.duplicate()
	_shuffle(guns)
	for i in Zone.LANDINGS.size():
		var pair: Array = Zone.LANDINGS[_landings[i]]
		_first.append(_place(guns[i], pair[1]))
		if i < alive:
			# Live players rank above all casualties, even with no kills.
			status.points[i] = alive
	_next(0)

func spawn(f) -> bool:
	f.team = -1
	f.body.world_mask(Layout.mask(Layout.FULL))
	var index: int = _landings[f.slot]
	var pair: Array = Zone.LANDINGS[index]
	var diff: Vector3 = pair[1] - pair[0]
	room._start_life(f, index, pair[0], atan2(diff.z, diff.x))
	if not f.bot:
		# Leave the horizon visible while framing the weapon at our feet.
		f.body.pitch = -.24
		f.body.update_camera()
	return true

func kit(f) -> bool:
	f.body.equip_fixed(Guns.PISTOL)
	f.body.equip_slots()
	return true

func _place(weapon: int, feet: Vector3) -> int:
	return room.ground.place(weapon, Guns.capacity(weapon), feet + Vector3.UP * .13, room.tick)

func _next(index: int) -> void:
	status.merge(Zone.plan(_route, index, _start), true)
	zone.sample(status, room.tick)
	_holds.clear()
	# Flanks are selected from tested standing spots inside the next
	# circle. An order never includes a hidden opponent's position.
	var safe: float = Zone.RADIUS[index + 1] - 3.0
	for pair: Array in Zone.LANDINGS:
		if Zone.flat(pair[0]).distance_to(Zone.flat(zone.target)) < safe:
			_holds.append(pair[0])
	_holds.append(zone.target)
	_spread(safe)
	_last_close = false
	_last_emergency = false
	_report()

func _spread(safe: float) -> void:
	# Find a nearby reachable spot for each slot. Keep neighbouring
	# routes distinct so the whole lobby doesn't charge the same doorway.
	# This also avoids giving a bot information about anyone else's loot.
	var options := _holds.duplicate()
	for i in room.Spawns.POINTS.size():
		var at: Vector3 = room.Spawns.feet(i)
		if Zone.flat(at).distance_to(Zone.flat(zone.target)) < safe:
			options.append(at)
	var previous := _cover
	_cover = PackedVector3Array()
	for slot in room.rules.size:
		var origin: Vector3 = previous[slot] if previous.size() else Zone.LANDINGS[_landings[slot]][0]
		var best := INF
		var destination := zone.target
		for at in options:
			var cost := origin.distance_to(at)
			if cost < 5.0 and options.size() > 1:
				continue
			for other in _cover:
				cost += maxf(0.0, 12.0 - other.distance_to(at)) * 2.5
			if cost < best:
				best = cost
				destination = at
		_cover.append(destination)

func _restock() -> void:
	# A fresh weapon at the rally point and up to two on the flanks.
	# The same twenty-second item lifetime and sixteen-item cap apply.
	var count := mini(3, _holds.size())
	for i in count:
		var pos := _holds[_holds.size() - 1 - i]
		_place(LATE[room._rng.randi_range(0, LATE.size() - 1)], pos)

func _report() -> void:
	room.scores[0] = alive
	status.title = "Зона %d/3" % zone.stage
	if zone.finished:
		status.detail = "Укрытий не осталось"
	elif zone.closing:
		status.detail = "Граница движется"
	elif zone.stage == 1:
		status.detail = "Подберите оружие перед собой"
	else:
		status.detail = "Идите к следующему кругу"

func _plan_bot(f) -> void:
	var body = f.body
	var initial: int = _first[f.slot]
	if not body.in_slot(Guns.Slot.PRIMARY):
		if room.ground.items.has(initial):
			if not room.ground.take_bot(f, initial, room.tick, room._space):
				room.bot_order(f.slot, Zone.LANDINGS[f.last_spawn][1], 60, 2.0, &"carry")
				return
		else:
			# Never route a bot to an unseen gun dropped elsewhere.
			for item: Dictionary in room.ground.items.values():
				if Guns.slot(item.weapon) == Guns.Slot.PRIMARY and room.ground.take_bot(f, item.id, room.tick, room._space):
					break
	var target := _cover[f.slot]
	var urgent := zone.outside(body.position) or zone.finished
	var from_edge := zone.radius - Zone.flat(body.position).distance_to(Zone.flat(zone.center))
	var role := &"move" if urgent or from_edge < 6.0 or zone.closing else &"hold"
	room.bot_order(f.slot, target, 60, 2.0, role, zone.target if target != zone.target else zone.center)

func before() -> void:
	var changed := false
	while room.tick >= status.until and status.stage < Zone.ROUNDS:
		_next(status.stage)
		changed = true
	zone.sample(status, room.tick)
	if _last_close != zone.closing or _last_emergency != zone.finished:
		_last_close = zone.closing
		_last_emergency = zone.finished
		if not zone.finished:
			_restock()
		_report()
		changed = true
	room._seconds = maxi(0, ceili(float(_start + Zone.DURATION - room.tick) / HZ))
	if changed:
		publish()
	for f in room.fighters.values():
		if f.bot and not f.eliminated and (room.tick - _start + f.slot) % DECIDE == 0:
			_plan_bot(f)

func death(victim, _attacker) -> void:
	if status.out & (1 << victim.slot):
		return
	victim.eliminated = true
	victim.respawn = 0.0
	status.out |= 1 << victim.slot
	_eliminations.append(victim.slot)
	alive -= 1

func leave(f, _member: Dictionary) -> void:
	if not f.eliminated:
		room._die(f, null)
	_settle()

func _settle() -> void:
	if _eliminations.is_empty():
		return
	for slot in _eliminations:
		status.points[slot] = room.rules.size - alive
	_eliminations.clear()
	_report()
	if alive > 1:
		publish()
		return
	var last := -1
	for f in room.fighters.values():
		if not f.eliminated:
			last = f.slot
			break
	status.detail = ""
	status.marks = []
	status.until = 0
	finish(last, "Остался один боец" if last >= 0 else "Последние бойцы выбыли вместе")

func after() -> void:
	var elapsed: int = room.tick - _start
	if elapsed > 0 and elapsed % HZ == 0:
		for f in room.fighters.values():
			if f.eliminated or not zone.outside(f.body.position):
				continue
			f.body.take_hit(zone.damage())
			if not f.body.hp or elapsed >= Zone.DURATION:
				room._die(f, null)
	_settle()
