extends RefCounted
## Fixed-rate authoritative flight. A client submits an intention only. The
## caller provides validated launches, alive hit boxes and the world's mask.
const Zones = preload("res://logic/hit_zones.gd")
const Rules = preload("res://logic/ballistics.gd")
const Items = Rules.Items
const BOLT := Rules.BOLT
const HAMMER := Rules.HAMMER
# These indices live in the equipment channel, separate from the shop.
const FRAG := Items.FRAG.id - Items.DEVICE_BASE
const SMOKE := Items.SMOKE.id - Items.DEVICE_BASE
const FLASH := Items.FLASH.id - Items.DEVICE_BASE
const MEDKIT := Items.MEDKIT.id - Items.DEVICE_BASE
const FIRE := Items.FIRE.id - Items.DEVICE_BASE
const KNIFE := Items.KNIFE.id - Items.DEVICE_BASE
const MINE := Items.MINE.id - Items.DEVICE_BASE
const BARRIER := Items.BARRIER.id - Items.DEVICE_BASE
enum { SPAWN = 1, BOUNCE, END, FIELD, CLEAR }
const HZ := 70
const DT := 1.0 / HZ
const CAP := 64
const PER_OWNER := 4
const BOLT_SPEED := 45.0
const HAMMER_SPEED := 24.0
const HAMMER_RADIUS := 3.0
const HAMMER_DAMAGE := Items.HAMMER.damage[0]
const KNIFE_SPEED := 25.0
const KNIFE_WINDOW := HZ * 30
const KNIFE_REACH := 1.5
const THROW_SPEED := 16.0
const FRAG_FUSE := 175
const FRAG_RADIUS := 4.0
const FRAG_DAMAGE := 90
const MINE_DAMAGE := 75
const MINE_RADIUS := 3.2
const MINE_TRIGGER := 1.35
const SMOKE_FUSE := 112
const SMOKE_RADIUS := 3.5
const SMOKE_TICKS := HZ * 10
const CASE_RADIUS := .055
const FLASH_FUSE := 98
const FLASH_RADIUS := 13.0
const FLASH_TICKS := 147
const FLASH_LIMIT := 182
const FLASH_GRACE := 70
const Surface = preload("res://logic/fire_surface.gd")
const FIRE_FUSE := 175
const FIRE_RADIUS := 2.7
const FIRE_TICKS := HZ * 5
const FIRE_STEP := 35
const FIRE_DAMAGE := 10
const NUDGE := .018

signal damage(owner: int, victim: int, amount: int, zone: int, at: Vector3, kind: int, id: int)
signal cover(contact: Dictionary, power: int)
signal blinded(victim: int, ticks: int)
signal event(record: Dictionary)

class Round:
	var id := 0
	var kind := 0
	var owner := -1
	var team := -1
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var ticks := 0
	var travelled := 0.0
	var field := false
	var resting := false

	func record(op: int) -> Dictionary:
		return {"op": op, "id": id, "kind": kind, "owner": owner,
				"pos": pos, "vel": vel, "ticks": ticks}

# Simulations without inventory can still consume the terminal END.
# In a room and at the range retain the exact id for a single collection.
var recover_knives := false
var friendly_fire := false
var _live: Dictionary[int, Round] = {}
var _smoke: Dictionary[int, Vector3] = {}
var _flashes: Dictionary[int, Vector2i] = {}
var _burned: Dictionary[int, int] = {}
var _pending_burn: Array[Round] = []
var shifts := {}
# A headless server does not redraw cameras on every movement packet.
# Sample the current eye and aim only when a flash actually detonates.
var flash_view := Callable()
var _clock := 0
var _next := 0
var _ray := PhysicsRayQueryParameters3D.new()

static func speed(kind: int) -> float:
	match kind:
		BOLT: return BOLT_SPEED
		HAMMER: return HAMMER_SPEED
		KNIFE: return KNIFE_SPEED
		FRAG, SMOKE, FLASH, FIRE: return THROW_SPEED
	return 0.0

static func gravity(kind: int) -> float:
	match kind:
		HAMMER: return 13.5
		KNIFE: return 9.8
		FRAG, SMOKE, FLASH, FIRE: return 17.0
	return 0.0

static func lifetime(kind: int) -> int:
	match kind:
		BOLT: return ceili(bolt_reach() * HZ / BOLT_SPEED)
		HAMMER, KNIFE: return HZ * 4
		FRAG: return FRAG_FUSE
		SMOKE: return SMOKE_FUSE
		FLASH: return FLASH_FUSE
		FIRE: return FIRE_FUSE
	return 0

static func bolt_reach() -> float:
	return Rules.shot_range(BOLT) if Rules.valid_weapon(BOLT) else 135.0

static func direct_damage(kind: int, metres: float, zone: int) -> int:
	if kind == BOLT:
		if Rules.valid_weapon(BOLT):
			return Rules.damage(BOLT, metres, zone)
		return [80, 120, 55][zone] if metres < bolt_reach() else 0
	if kind == KNIFE:
		return [75, 120, 45][zone]
	return 0

static func launch_velocity(kind: int, dir: Vector3) -> Vector3:
	var velocity := dir.normalized() * speed(kind)
	if kind in [FRAG, SMOKE, FLASH, FIRE]:
		velocity.y += 1.6
	return velocity

static func displacement(kind: int, velocity: Vector3, dt: float) -> Vector3:
	return velocity * dt + Vector3.DOWN * (.5 * gravity(kind) * dt * dt)

func active() -> bool:
	return not _live.is_empty() or not _flashes.is_empty() or not _burned.is_empty()

func count() -> int:
	return _live.size()

func needs_targets() -> bool:
	for id: int in _live:
		var r := _live[id]
		if not r.field or r.kind == FIRE:
			return true
	return false

func outstanding_knife(owner: int) -> int:
	for id: int in _live:
		var r := _live[id]
		if r.kind == KNIFE and r.owner == owner:
			return id
	return 0

static func knife_reachable(point: Vector3, feet: Vector3, eye: Vector3,
		space: PhysicsDirectSpaceState3D, mask: int) -> bool:
	if feet.distance_squared_to(point) > KNIFE_REACH * KNIFE_REACH or absf(feet.y - point.y) > .75:
		return false
	var ray := PhysicsRayQueryParameters3D.create(eye, point + Vector3.UP * .12, mask)
	return space.intersect_ray(ray).is_empty()

func take_knife(id: int, claimant: int, feet: Vector3, eye: Vector3,
		space: PhysicsDirectSpaceState3D, mask: int) -> bool:
	var r: Round = _live.get(id)
	if not r or not r.field or r.kind != KNIFE or claimant < 0:
		return false
	if claimant != r.owner and outstanding_knife(claimant):
		return false
	if not knife_reachable(r.pos, feet, eye, space, mask):
		return false
	# Remove the item before emitting CLEAR. Even synchronous listeners
	# cannot claim it twice, and no request selects a substitute id.
	_clear(r)
	return true

func can_launch(kind: int, owner: int) -> bool:
	if owner < 0 or speed(kind) <= 0 or _live.size() >= CAP:
		return false
	var have := 0
	for id: int in _live:
		var r := _live[id]
		if r.owner == owner:
			have += 1
			if have >= PER_OWNER or (kind == KNIFE and r.kind == KNIFE):
				return false
	return true

func launch(kind: int, owner: int, start: Vector3, dir: Vector3, team := -1) -> int:
	if not start.is_finite() or not dir.is_finite() or dir.length_squared() < .000001 or not can_launch(kind, owner):
		return 0
	var velocity := launch_velocity(kind, dir)
	if not velocity.is_finite() or velocity.is_zero_approx():
		return 0
	var r := Round.new()
	_next = _next % 65535 + 1
	while _live.has(_next):
		_next = _next % 65535 + 1
	r.id = _next
	r.kind = kind
	r.owner = owner
	r.team = team
	r.pos = start
	r.vel = velocity
	r.ticks = lifetime(kind)
	_live[r.id] = r
	event.emit(r.record(SPAWN))
	return r.id

func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: int in _live:
		var r := _live[id]
		out.append(r.record(FIELD if r.field else SPAWN))
	return out

func reset() -> void:
	shifts.clear()
	_live.clear()
	_smoke.clear()
	_flashes.clear()
	_burned.clear()
	_pending_burn.clear()
	_clock = 0
	friendly_fire = false

func _clear(r: Round) -> void:
	if _live.erase(r.id):
		_smoke.erase(r.id)
		r.ticks = 0
		event.emit(r.record(CLEAR))

func forget(owner: int) -> void:
	_flashes.erase(owner)
	_burned.erase(owner)
	for r: Round in _live.values():
		if r.owner == owner:
			_clear(r)

func _ally(r: Round, slot: int, teams: Dictionary) -> bool:
	return not friendly_fire and r.team >= 0 and slot != r.owner and teams.get(slot, -1) == r.team

func _wall(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> Dictionary:
	_ray.from = a
	_ray.to = b
	return space.intersect_ray(_ray)

func _clear_line(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	return a.distance_squared_to(b) < .000001 or _wall(space, a, b).is_empty()

func _exposure(space: PhysicsDirectSpaceState3D, at: Vector3, feet: Vector3, height: float) -> int:
	# A railing can protect the legs without completely shielding a head.
	# Count clear samples rather than leaking full damage through a narrow gap.
	var exposed := 0
	for fraction: float in [.19, .54, .88]:
		if _clear_line(space, at, feet + Vector3.UP * (height * fraction)):
			exposed += 1
	return exposed

func _blast(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary, teams: Dictionary,
		radius: float, power: int, direct: int) -> void:
	for slot: int in boxes:
		if _ally(r, slot, teams):
			continue
		var b: Vector4 = boxes[slot]
		var feet := Vector3(b.x, b.y, b.z)
		var dy := r.pos.y - clampf(r.pos.y, b.y, b.y + b.w)
		var dist2 := Vector2(r.pos.x - b.x, r.pos.z - b.z).length_squared() + dy * dy
		if dist2 >= radius * radius:
			continue
		var amount := power
		if slot != direct:
			var exposure := _exposure(space, r.pos, feet, b.w)
			amount = roundi(power * (1.0 - sqrt(dist2) / radius) * (exposure / 3.0))
		if amount > 0:
			damage.emit(r.owner, slot, amount, Zones.BODY, r.pos, r.kind, r.id)

func trip_mine(space: PhysicsDirectSpaceState3D, mask: int, owner: int, team: int, id: int,
		at: Vector3, boxes: Dictionary, teams: Dictionary) -> bool:
	# A cooperative mine cannot trip on a teammate, its owner or an actor
	# whose team is unknown. Nearby feet need a clear path to the sensor.
	if team < 0 or owner < 0:
		return false
	_ray.collision_mask = mask
	var armed := false
	for slot: int in boxes:
		var side: int = teams.get(slot, -1)
		if side < 0 or side == team or slot == owner:
			continue
		var b: Vector4 = boxes[slot]
		var ankle := Vector3(b.x, b.y + .16, b.z)
		if absf(ankle.y - at.y) > .45 or at.distance_squared_to(ankle) > MINE_TRIGGER * MINE_TRIGGER:
			continue
		if _clear_line(space, at, ankle):
			armed = true
			break
	if not armed:
		return false
	# Simultaneously expose every enemy, even when the owner could hurt
	# allies with other weapons. Keep the same three cover samples as FRAG.
	var targets := {}
	for slot: int in boxes:
		var side: int = teams.get(slot, -1)
		if slot != owner and side >= 0 and side != team:
			targets[slot] = boxes[slot]
	var r := Round.new()
	r.kind = MINE
	r.id = id
	r.owner = owner
	r.team = team
	r.pos = at
	_blast(space, r, targets, teams, MINE_RADIUS, MINE_DAMAGE, -1)
	return true

func _end(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary, teams: Dictionary,
		slot: int, zone: int) -> void:
	var keep := r.kind == KNIFE and recover_knives
	if not _live.has(r.id):
		return
	if not keep:
		_live.erase(r.id)
	r.ticks = 0
	if r.kind == HAMMER:
		_blast(space, r, boxes, teams, HAMMER_RADIUS, HAMMER_DAMAGE, slot)
	else:
		if slot >= 0:
			var power := direct_damage(r.kind, r.travelled, zone)
			if power > 0:
				damage.emit(r.owner, slot, power, zone, r.pos, r.kind, r.id)
		if r.kind == KNIFE:
			# A damage callback can close the round or remove a player.
			if keep and not _live.has(r.id):
				return
			var floor_hit := _wall(space, r.pos, r.pos + Vector3.DOWN * 32)
			if floor_hit.is_empty() or floor_hit.normal.y < .5:
				if keep:
					_clear(r)
				else:
					event.emit(r.record(CLEAR))
				return
			r.pos = floor_hit.position
			if keep:
				r.field = true
				r.vel = Vector3.ZERO
				r.ticks = KNIFE_WINDOW
				event.emit(r.record(FIELD))
				return
	event.emit(r.record(END))

func _flight(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary, teams: Dictionary) -> void:
	var motion := displacement(r.kind, r.vel, DT)
	r.vel.y -= gravity(r.kind) * DT
	if r.kind == BOLT:
		motion = motion.limit_length(maxf(0, bolt_reach() - r.travelled))
	var length := motion.length()
	var direction := motion.normalized()
	var wall := _wall(space, r.pos, r.pos + motion)
	var nearest := length if wall.is_empty() else r.pos.distance_to(wall.position)
	var victim := -1
	var zone := Zones.BODY
	for slot: int in boxes:
		if slot == r.owner or _ally(r, slot, teams):
			continue
		var hit := Zones.intersect(r.pos, direction, boxes[slot], shifts.get(slot, Vector3.ZERO))
		if hit.x >= 0 and hit.x < nearest:
			nearest = hit.x
			zone = int(hit.y)
			victim = slot
	r.travelled += nearest
	r.ticks -= 1
	if victim >= 0:
		r.pos += direction * nearest
		_end(space, r, boxes, teams, victim, zone)
	elif not wall.is_empty():
		# Offset to the incoming side. Starting the explosion exactly on a
		# two-sided triangle can otherwise open a line through the wall.
		var normal: Vector3 = wall.normal
		if normal.dot(motion) > 0:
			normal = -normal
		r.pos = wall.position + normal * NUDGE
		# The shot ends on the near side even if it destroys the cover.
		# Resolve splash occlusion before removing a broken panel.
		_end(space, r, boxes, teams, -1, zone)
		if r.kind in [BOLT, HAMMER]:
			cover.emit(wall, HAMMER_DAMAGE if r.kind == HAMMER else direct_damage(BOLT, r.travelled, Zones.BODY))
	else:
		r.pos += motion
		if r.pos.y < -32:
			_clear(r)
		elif r.ticks <= 0:
			_end(space, r, boxes, teams, -1, zone)

static func crosses_smoke(a: Vector3, b: Vector3, center: Vector3) -> bool:
	var ray := b - a
	var fraction := clampf((center - a).dot(ray) / maxf(.000001, ray.length_squared()), 0.0, 1.0)
	return center.distance_squared_to(a + ray * fraction) <= SMOKE_RADIUS * SMOKE_RADIUS

func obscured(a: Vector3, b: Vector3) -> bool:
	# Smoke affects visibility, never the swept segment used for a shot.
	for id: int in _smoke:
		if crosses_smoke(a, b, _smoke[id]):
			return true
	return false

func clear_flash(slot: int) -> void:
	_flashes.erase(slot)

func flash_left(slot: int) -> int:
	if not _flashes.has(slot):
		return 0
	return maxi(0, _flashes[slot].y - _clock)

func _flash(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary,
		teams: Dictionary, looks: Dictionary) -> void:
	for slot: int in boxes:
		if _ally(r, slot, teams):
			continue
		var b: Vector4 = boxes[slot]
		var eye := Vector3(b.x, b.y + b.w * .89, b.z)
		var looking: Vector3 = looks.get(slot, eye.direction_to(r.pos))
		if flash_view.is_valid():
			var view: Transform3D = flash_view.call(slot)
			eye = view.origin
			looking = -view.basis.z
		var d := r.pos.distance_to(eye)
		if d >= FLASH_RADIUS or obscured(eye, r.pos) or not _clear_line(space, eye, r.pos):
			continue
		var to_flash := eye.direction_to(r.pos)
		var facing := looking.normalized().dot(to_flash)
		var angle := .12 + .88 * smoothstep(-.36, .86, facing)
		var strength := angle * (1.0 - smoothstep(2.0, FLASH_RADIUS, d))
		var window: Vector2i = _flashes.get(slot, Vector2i(_clock, _clock))
		var until := mini(window.x + FLASH_LIMIT, _clock + roundi(FLASH_TICKS * strength))
		# A second hit extends an existing veil at most to the original
		# deadline. A short recovery then prevents indefinite chain flashes.
		if until > maxi(window.y, _clock):
			_flashes[slot] = Vector2i(window.x, until)
			blinded.emit(slot, until - _clock)

func _smothered(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	var point := at + Vector3.UP * .25
	for id: int in _smoke:
		var cloud := _smoke[id]
		if cloud.distance_squared_to(point) <= SMOKE_RADIUS * SMOKE_RADIUS and _clear_line(space, cloud, point):
			return true
	return false

func _burn(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary, teams: Dictionary) -> void:
	for slot: int in boxes:
		if _burned.has(slot) or _ally(r, slot, teams):
			continue
		var b: Vector4 = boxes[slot]
		var feet := Vector3(b.x, b.y, b.z)
		if not Surface.contains(space,_ray,r.pos,feet,FIRE_RADIUS):
			continue
		# Overlapping pools do not multiply damage per tick.
		_burned[slot] = _clock + FIRE_STEP
		damage.emit(r.owner, slot, FIRE_DAMAGE, Zones.BODY, r.pos, r.kind, r.id)

func _ignite(space: PhysicsDirectSpaceState3D, r: Round) -> void:
	var floor_hit := _wall(space, r.pos, r.pos + Vector3.DOWN * 1.8)
	if floor_hit.is_empty() or floor_hit.normal.y < .56:
		_clear(r)
		return
	r.pos = floor_hit.position + Vector3.UP * NUDGE
	if _smothered(space, r.pos):
		_clear(r)
		return
	r.field = true
	r.ticks = FIRE_TICKS
	r.vel = Vector3.ZERO
	event.emit(r.record(FIELD))
	if _live.has(r.id):
		_pending_burn.append(r)

func _detonate(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary,
		teams: Dictionary, looks: Dictionary) -> void:
	if r.kind == SMOKE:
		r.field = true
		r.ticks = SMOKE_TICKS
		r.vel = Vector3.ZERO
		# Lift floor releases to cover a standing operator. Leave an air
		# release at its actual height, e.g. on a high lob over a parcel.
		if r.resting:
			var ceiling := _wall(space,r.pos,r.pos+Vector3.UP)
			if ceiling.is_empty():
				r.pos += Vector3.UP
			else:
				r.pos.y = maxf(r.pos.y,ceiling.position.y - NUDGE)
		_smoke[r.id] = r.pos
		event.emit(r.record(FIELD))
		for other: Round in _live.values():
			if other.kind == FIRE and other.field and _smothered(space, other.pos):
				_clear(other)
	elif r.kind == FIRE:
		_ignite(space, r)
	elif _live.erase(r.id):
		if r.kind == FLASH:
			_flash(space, r, boxes, teams, looks)
		else:
			_blast(space, r, boxes, teams, FRAG_RADIUS, FRAG_DAMAGE, -1)
		event.emit(r.record(END))

func _thrown(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary,
		teams: Dictionary, looks: Dictionary) -> void:
	r.ticks -= 1
	if not r.resting:
		var motion := displacement(r.kind, r.vel, DT)
		var hit := _wall(space, r.pos, r.pos + motion)
		r.vel.y -= gravity(r.kind) * DT
		if hit.is_empty():
			r.pos += motion
			if r.pos.y < -32:
				_clear(r)
				return
		else:
			var n: Vector3 = hit.normal
			if n.dot(motion) > 0:
				n = -n
			r.pos = hit.position + n * CASE_RADIUS
			if r.kind == FIRE and n.y > .56:
				_ignite(space, r)
				return
			var normal := n * r.vel.dot(n)
			r.vel = (r.vel - normal) * .68 - normal * .42
			if n.y > .56 and r.vel.length_squared() < 1.96:
				r.resting = true
				r.vel = Vector3.ZERO
			if r.ticks > 0:
				event.emit(r.record(BOUNCE))
	if r.ticks <= 0:
		_detonate(space, r, boxes, teams, looks)

func step(space: PhysicsDirectSpaceState3D, mask: int, boxes: Dictionary,
		teams: Dictionary = {}, looks: Dictionary = {}) -> void:
	_clock += 1
	if not _flashes.is_empty():
		for slot: int in _flashes.keys():
			if _clock >= _flashes[slot].x + FLASH_LIMIT + FLASH_GRACE:
				_flashes.erase(slot)
	if not _burned.is_empty():
		for slot: int in _burned.keys():
			if _clock >= _burned[slot]:
				_burned.erase(slot)
	if _live.is_empty():
		return
	_ray.collision_mask = mask
	# A kill may remove a participant inside a callback. New launches wait
	# until the next tick and forgotten rounds cannot deal a second hit.
	for r: Round in _live.values():
		if not _live.has(r.id):
			continue
		if r.field:
			r.ticks -= 1
			if r.ticks <= 0:
				_clear(r)
			elif r.kind == FIRE and r.ticks % FIRE_STEP == 0:
				_pending_burn.append(r)
		elif r.kind in [FRAG, SMOKE, FLASH, FIRE]:
			_thrown(space, r, boxes, teams, looks)
		else:
			_flight(space, r, boxes, teams)
	# A smoke can land on exactly the same tick as a burn. Resolve it
	# before damage regardless of which grenade was launched first.
	for r: Round in _pending_burn:
		if _live.get(r.id) == r:
			_burn(space, r, boxes, teams)
	_pending_burn.clear()
