extends "res://logic/match_variant.gd"
## Server-authoritative co-op. Only human defenders are room members. Wave
## actors enter and leave through the normal fighter and contact lifecycle.
const Lab = preload("res://logic/arena_lab.gd")
const WAVES := 5
const BUY := 15 * HZ
const BLEED := 12 * HZ
const HELP := 5 * HZ / 2
const REACH := 1.85
const BONUS := 150
const EAST := 2
const GATE_WIDTH := 3
const MAIN_COUNT := 4 * GATE_WIDTH
# West, north, east, south. The final group arrives opposite the gunner.
const ENTRIES := [[0], [0, 1], [1, 3], [1, 3], [EAST, 0]]
const WATCH := [Vector3.RIGHT, Vector3.BACK, Vector3.LEFT, Vector3.FORWARD]
const PLACES := ["Запад", "Север", "Восток", "Юг"]

var wave := 1
var buying := true
var quota := 0
var sent := 0
var defeated := 0
var _members := 0
var _until := 0
var _dispatch := 0
var _group := 0
var _blocked := 0
var _entry := 0
var _alternate := Vector3.INF
var _squad := 0
var _ready_at: Dictionary[int, int] = {}
var _retired: Array = []
var _solo := false
var _spent := 0
var _wounds: Dictionary[int, Dictionary] = {}
var _aid: Dictionary[int, Dictionary] = {}
var _ray := PhysicsRayQueryParameters3D.new()
var _dirty := true

func begin() -> void:
	custom_clock = true
	custom_score = true
	own_departures = true
	_solo = room.members.size() == 1
	_ray.collision_mask = room._shot_ray.collision_mask
	# No loot farming from an unlimited supply of enemy kits.
	room.ground.enabled = false
	status = {"stage": wave, "out": 0, "wounded": 0, "frozen": 0, "revives": {}}

func joined() -> void:
	_prepare()
	_report(false)

func _prepare() -> void:
	buying = true
	_until = room.tick + BUY
	room._seconds = BUY / HZ
	_spent = 0
	status.wounded = 0
	status.frozen = 0
	status.out = 0
	_wounds.clear()
	_aid.clear()
	_ready_at.clear()
	_squad = 0
	_alternate = Vector3.INF
	for f in room.fighters.values():
		if f.bot:
			continue
		if f.eliminated or f.body.hp <= 0:
			f.respawn_bonus = false
			room._spawn(f)
		f.body.hp = 100
		f.contributors = 0
		if wave > 1:
			f.body.credits = mini(Guns.MAX_CREDITS, f.body.credits + BONUS)
		release(f)
	room._invalidate_contacts()
	_dirty = true

func _start_wave() -> void:
	buying = false
	_members = room.members.size()
	quota = 4 + 2 * _members + wave
	defeated = 0
	sent = 0
	_group = 0
	_blocked = 0
	_dispatch = room.tick
	room._seconds = 0
	room.scores[1] = quota
	_dirty = true

func _occupied(at: Vector3, radius: float, hidden := false) -> bool:
	for f in room.fighters.values():
		if f.eliminated or f.body.hp <= 0 or f.life == 0:
			continue
		var distance := 1.1 if f.bot else radius
		if f.body.position.distance_squared_to(at) < distance * distance:
			return true
		if hidden and not f.bot and room.layout.exposed(room._space, f.body.eye(), at):
			return true
	return false

func _point(id: int) -> Vector3:
	if id >= MAIN_COUNT:
		return room.layout.feet(id - MAIN_COUNT)
	return Lab.WAVES[id / GATE_WIDTH][id % GATE_WIDTH]

func _yaw(id: int) -> float:
	if id >= MAIN_COUNT:
		return room.layout.yaw(id - MAIN_COUNT)
	var facing: Vector3 = WATCH[id / GATE_WIDTH]
	return atan2(facing.z, facing.x)

func spawn(f) -> bool:
	f.body.world_mask(Layout.mask(Layout.LAB))
	if not f.bot:
		for i in Lab.DEFENDERS.size():
			var index: int = (f.slot + i) % Lab.DEFENDERS.size()
			var at: Vector3 = Lab.DEFENDERS[index]
			if not _occupied(at, 1.0):
				room._start_life(f, index, at, PI)
				return true
		return false
	room._start_life(f, _entry % MAIN_COUNT, _point(_entry), _yaw(_entry))
	return true

func kit(f) -> bool:
	if not f.bot:
		# Normal single-primary shopping, starting sidearm and knife.
		return false
	var index: int = f.slot - Wire.TEAM_SIZE
	var weapon := Guns.PISTOL
	match wave:
		2: weapon = 3 if index % 3 == 2 else Guns.PISTOL
		3: weapon = 2 if index == 0 else (1 if index % 3 == 2 else Guns.PISTOL)
		4: weapon = 3 if index % 2 else 1
		5: weapon = Guns.RIVET if index == 0 else (1 if index % 2 else 3)
	f.body.equip_fixed(weapon, true)
	if index == 0 and wave in [3, 5]:
		f.body.armor = Guns.MAX_SHIELD
	if wave == 1:
		f.body.movement_scale = 0.72
	return true

func shop(f) -> bool:
	return buying and not done and not f.bot and not f.eliminated and f.body.hp > 0

func vulnerable(f) -> bool:
	return not buying and not done and not frozen(f)

func _dispatch_group() -> void:
	var capacity := mini(9, _members + 2) - (sent - defeated)
	if capacity <= 0 or sent >= quota:
		return
	var gates: Array = ENTRIES[wave - 1]
	var gate: int = gates[_group % gates.size()]
	# If players camp all three marks, try a different open gate instead
	# of spawning inside a defender or leaving a wave permanently pending.
	if _blocked > 0:
		gate = (gate + _blocked) % Lab.WAVES.size()
	var size := mini(mini(capacity, quota - sent), mini(3, _members + int(wave >= 3)))
	var count := 0
	# Four defenders can block the four inner entrances simultaneously.
	# The outer airlocks are also surveyed, walkable and spaced apart.
	var backup := _blocked >= Lab.WAVES.size()
	var start := MAIN_COUNT if backup else gate * GATE_WIDTH
	for i in (Lab.SPAWNS.size() if backup else GATE_WIDTH):
		var at := _point(start + i)
		if _occupied(at, 5.0):
			continue
		var slot: int = Wire.TEAM_SIZE + sent
		_entry = start + i
		if not count:
			_alternate = at if backup or gate not in gates else Vector3.INF
		room._create_fighter(-1 - slot, slot)
		_ready_at[slot] = room.tick
		if _group % 2:
			_squad |= 1 << slot
		sent += 1
		count += 1
		if count >= size:
			break
	if not count:
		_blocked = (_blocked + 1) % (Lab.WAVES.size() + 1)
		_dispatch = room.tick + HZ / 2
		return
	_blocked = 0
	_group += 1
	_dispatch = room.tick + (5 if wave == 4 or (wave == 5 and _group == 1) else 3) * HZ
	_dirty = true

func _unstick(slot: int) -> void:
	var f = room._active_bot(slot)
	if not f:
		return
	for id in MAIN_COUNT + Lab.SPAWNS.size():
		var at := _point(id)
		if f.body.position.distance_squared_to(at) < 36.0 or _occupied(at, 9.0, true):
			continue
		# Preserve life, equipment, health, cooldowns and all scores.
		room._drop_contacts(f.body)
		f.body.position = at
		f.body.yaw = _yaw(id)
		f.body.velocity = Vector3.ZERO
		f.body.mantle.cancel()
		f.history.clear()
		f.life_start = room.tick
		f.last_spawn = id % MAIN_COUNT
		room._setup_brain(f, true)
		_ready_at[slot] = room.tick
		return

func _direct() -> void:
	# Two simultaneous objectives in wave four. Once an approach has
	# been checked, sweep the other public landmarks for hidden defenders.
	var goals := [Lab.SITES.C, Lab.SITES.A, Lab.SITES.B, Lab.SUPPLIES[0], Lab.SUPPLIES[1]]
	var teams: Array[int] = [0, 0, 0, 0, 0]
	for slot in _ready_at:
		var age: int = room.tick - _ready_at[slot]
		var side := int(bool(_squad & (1 << slot)))
		var index := 1 + side if wave == 4 else 0
		if age >= 10 * HZ:
			index = (index + 1 + (age - 10 * HZ) / (9 * HZ) + side) % goals.size()
		teams[index] |= 1 << slot
	for i in teams.size():
		if teams[i]:
			tactics.wave(1, goals[i], teams[i])
	for slot in tactics.stranded(1):
		_unstick(slot)

func before() -> void:
	if buying:
		room._seconds = maxi(0, ceili(float(_until - room.tick) / HZ))
		if room.tick < _until:
			return
		_start_wave()
	var previous := sent
	if room.tick >= _dispatch and sent < quota:
		_dispatch_group()
	if previous != sent or room.tick % (HZ / 2) == 0:
		_direct()

func _sync_frozen() -> void:
	status.frozen = status.wounded | status.out
	_dirty = true

func down(victim, _attacker) -> bool:
	if victim.bot or buying or done or not room.layout.contains(victim.body.position):
		return false
	var bit: int = 1 << victim.slot
	if _spent & bit or victim.body.position.y < -2.0:
		return false
	_spent |= bit
	status.wounded |= bit
	_sync_frozen()
	# Keep the existing life, magazine and wallet. PartyMatch excludes
	# frozen slots from input and targeting and acknowledges stale commands.
	victim.body.hp = 1
	victim.body._set_low(true)
	victim.body.velocity = Vector3.ZERO
	victim.body.salvo = 0
	victim.body.reload_ticks = 0
	victim.body.mantle.cancel()
	victim.body.clear_aim()
	victim.contributors = 0
	victim.held_aim = false
	_wounds[victim.slot] = {"until": room.tick + BLEED, "start": room.tick}
	_aid.erase(victim.slot)
	return true

func struck(_attacker, victim, amount: int) -> void:
	if amount > 0 and not victim.bot and interacting(victim):
		release(victim)
		_aid.erase(victim.slot)
		_dirty = true

func _clear_wound(slot: int) -> void:
	_wounds.erase(slot)
	status.wounded &= ~(1 << slot)
	for helper in _aid.keys():
		if helper == slot or _aid[helper].target == slot:
			var member = by_slot(helper)
			if member:
				release(member)
			_aid.erase(helper)
	_sync_frozen()

func death(victim, _attacker) -> void:
	victim.respawn = 0.0
	victim.respawn_bonus = false
	victim.eliminated = true
	if victim.bot:
		_ready_at.erase(victim.slot)
		_retired.append(victim)
		defeated += 1
		room.scores[1] = maxi(0, quota - defeated)
	else:
		status.out |= 1 << victim.slot
		_clear_wound(victim.slot)
	_dirty = true

func leave(f, _member: Dictionary) -> void:
	status.out &= ~(1 << f.slot)
	_clear_wound(f.slot)
	release(f)
	_report(false)

func _nearest(helper) -> int:
	if _wounds.has(helper.slot):
		return helper.slot if _solo else -1
	var closest := REACH * REACH
	var chosen := -1
	var previous: int = _aid.get(helper.slot, {}).get("target", -1)
	for slot in _wounds:
		var patient = by_slot(slot)
		if not patient or _wounds[slot].start == room.tick:
			continue
		var distance: float = helper.body.position.distance_squared_to(patient.body.position)
		if distance > REACH * REACH or (slot != previous and distance >= closest):
			continue
		_ray.from = helper.body.eye()
		_ray.to = patient.body.position + Vector3.UP * 0.72
		if not room._space.intersect_ray(_ray).is_empty():
			continue
		if slot == previous:
			return slot
		closest = distance
		chosen = slot
	return chosen

func _rescue() -> void:
	for helper in room.fighters.values():
		if helper.bot or helper.eliminated:
			continue
		var slot: int = helper.slot
		var target := _nearest(helper) if interacting(helper) else -1
		if target < 0:
			if _aid.erase(slot):
				_dirty = true
			continue
		if not _aid.has(slot) or _aid[slot].target != target:
			_aid[slot] = {"target": target, "held": 0}
			_dirty = true
		_aid[slot].held += 1
		if _aid[slot].held < HELP:
			continue
		var patient = by_slot(target)
		patient.body.hp = 40
		if patient.body._can_stand():
			patient.body._set_low(false)
		if target == slot:
			_solo = false
		status.revives[slot] = status.revives.get(slot, 0) + 1
		_clear_wound(target)
		room._invalidate_contacts()
	# A rescue completing on the final allowed tick wins the race against
	# bleed-out. The next lethal hit in this wave is an ordinary death.
	for slot in _wounds.keys():
		if room.tick >= _wounds[slot].until:
			var patient = by_slot(slot)
			_clear_wound(slot)
			if patient:
				patient.body.hp = 0
				room._die(patient, null)

func _standing() -> int:
	var count := 0
	for f in room.fighters.values():
		if not f.bot and f.body.hp > 0 and not f.eliminated and not _wounds.has(f.slot):
			count += 1
	return count

func _complete(success: bool) -> void:
	room._seconds = 0
	finish(0 if success else 1, "Отряд выдержал пять волн" if success else "Отряд погиб на волне %d" % wave)
	_report(false)

func after() -> void:
	if buying:
		return
	# Retire wave members only after the current shot list has been consumed.
	for f in _retired:
		room._detach_fighter(f)
		f.body.queue_free()
	_retired.clear()
	if not _wounds.is_empty():
		_rescue()
	var standing := _standing()
	if not standing and (not _solo or _wounds.is_empty()):
		# A wipe converts the last wounds to ordinary deaths once. Never
		# leave a results screen with revivable actors or an active timer.
		for slot in _wounds.keys():
			var patient = by_slot(slot)
			if patient:
				room._die(patient, null)
		_complete(false)
		return
	if standing and defeated >= quota:
		room.scores[0] = wave
		if wave == WAVES:
			_complete(true)
			return
		wave += 1
		_prepare()
	if _dirty or (not _aid.is_empty() and room.tick % 14 == 0):
		_report(true)

func _report(notify: bool) -> void:
	_dirty = false
	status.stage = wave
	status.title = "Закупка" if buying else "Волна %d/5" % wave
	status.progress = 0 if buying else defeated
	status.total = 0 if buying else quota
	status.until = _until if buying else 0
	var marks: Array[Vector3] = []
	for slot in _wounds:
		var patient = by_slot(slot)
		if patient:
			marks.append(patient.body.position)
			var until: int = _wounds[slot].until
			if status.until == 0 or until < status.until:
				status.until = until
	var gates: Array = ENTRIES[wave - 1]
	var labels := PackedStringArray()
	if _alternate.is_finite():
		labels.append("Резервный вход")
		marks.append(_alternate)
	else:
		for gate in gates:
			labels.append(PLACES[gate])
			if marks.size() < 6:
				marks.append(Lab.WAVES[gate][0])
	status.marks = marks
	if done:
		status.title = "Победа" if winner == 0 else "Поражение"
		status.detail = status.reason
		status.until = 0
	elif buying:
		status.detail = "Волна %d/5 · %s" % [wave, " и ".join(labels)]
	elif not _wounds.is_empty():
		status.detail = "Можно подняться" if _solo else "Ранен союзник"
		status.progress = 0
		status.total = HELP
		for action in _aid.values():
			status.progress = maxi(status.progress, action.held)
	else:
		status.detail = "Осталось %d · %s" % [quota - defeated, " и ".join(labels)]
	if notify:
		publish()
