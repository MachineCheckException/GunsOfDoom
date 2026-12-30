extends RefCounted
## Fixed-rate authoritative flight. A client submits an intention only. The
## caller provides validated launches, alive hit boxes and the world's mask.
const Zones = preload("res://logic/hit_zones.gd")
const Rules = preload("res://logic/ballistics.gd")
const BOLT := Rules.BOLT
const HAMMER := Rules.HAMMER
# These indices live in the equipment channel, separate from the shop.
const FRAG := 16
const SMOKE := 17
const FLASH := 18
const MEDKIT := 19
const FIRE := 20
const KNIFE := 21
const MINE := 22
const BARRIER := 23
enum { SPAWN = 1, BOUNCE, END, FIELD, CLEAR }
const HZ := 70
const DT := 1.0 / HZ
const CAP := 64
const PER_OWNER := 4
const BOLT_SPEED := 45.0
const HAMMER_SPEED := 24.0
const HAMMER_RADIUS := 3.0
const HAMMER_DAMAGE := 80
const KNIFE_SPEED := 25.0
const THROW_SPEED := 16.0
const FRAG_FUSE := 175
const FRAG_RADIUS := 4.0
const FRAG_DAMAGE := 90
const SMOKE_FUSE := 112
const SMOKE_RADIUS := 3.5
const SMOKE_TICKS := HZ * 10
const CASE_RADIUS := .055
const NUDGE := .018

signal damage(owner: int, victim: int, amount: int, zone: int, at: Vector3, kind: int, id: int)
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

var friendly_fire := false
var _live: Dictionary[int, Round] = {}
var _smoke: Dictionary[int, Vector3] = {}
var _next := 0
var _ray := PhysicsRayQueryParameters3D.new()

static func speed(kind: int) -> float:
	match kind:
		BOLT: return BOLT_SPEED
		HAMMER: return HAMMER_SPEED
		KNIFE: return KNIFE_SPEED
		FRAG, SMOKE: return THROW_SPEED
	return 0.0

static func gravity(kind: int) -> float:
	match kind:
		HAMMER: return 13.5
		KNIFE: return 9.8
		FRAG, SMOKE: return 17.0
	return 0.0

static func lifetime(kind: int) -> int:
	match kind:
		BOLT: return ceili(bolt_reach() * HZ / BOLT_SPEED)
		HAMMER, KNIFE: return HZ * 4
		FRAG: return FRAG_FUSE
		SMOKE: return SMOKE_FUSE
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
	if kind in [FRAG, SMOKE]:
		velocity.y += 1.6
	return velocity

static func displacement(kind: int, velocity: Vector3, dt: float) -> Vector3:
	return velocity * dt + Vector3.DOWN * (.5 * gravity(kind) * dt * dt)

func active() -> bool:
	return not _live.is_empty()

func count() -> int:
	return _live.size()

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
	_live.clear()
	_smoke.clear()
	friendly_fire = false

func _clear(r: Round) -> void:
	if _live.erase(r.id):
		_smoke.erase(r.id)
		r.ticks = 0
		event.emit(r.record(CLEAR))

func forget(owner: int) -> void:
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

func _end(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary, teams: Dictionary,
		slot: int, zone: int) -> void:
	if not _live.erase(r.id):
		return
	r.ticks = 0
	if r.kind == HAMMER:
		_blast(space, r, boxes, teams, HAMMER_RADIUS, HAMMER_DAMAGE, slot)
	else:
		if slot >= 0:
			var power := direct_damage(r.kind, r.travelled, zone)
			if power > 0:
				damage.emit(r.owner, slot, power, zone, r.pos, r.kind, r.id)
		if r.kind == KNIFE:
			# One END owns the pickup, even when the knife hit a player. A
			# logout, out-of-bounds flight or missing floor produces CLEAR.
			var floor_hit := _wall(space, r.pos, r.pos + Vector3.DOWN * 32)
			if floor_hit.is_empty() or floor_hit.normal.y < .5:
				event.emit(r.record(CLEAR))
				return
			r.pos = floor_hit.position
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
		var hit := Zones.intersect(r.pos, direction, boxes[slot])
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
		_end(space, r, boxes, teams, -1, zone)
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

func _detonate(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary, teams: Dictionary) -> void:
	if r.kind == SMOKE:
		r.field = true
		r.ticks = SMOKE_TICKS
		r.vel = Vector3.ZERO
		# Lift floor releases to cover a standing operator. Leave an air
		# release at its actual height, e.g. on a high lob over a parcel.
		if r.resting:
			r.pos += Vector3.UP
		_smoke[r.id] = r.pos
		event.emit(r.record(FIELD))
	elif _live.erase(r.id):
		_blast(space, r, boxes, teams, FRAG_RADIUS, FRAG_DAMAGE, -1)
		event.emit(r.record(END))

func _thrown(space: PhysicsDirectSpaceState3D, r: Round, boxes: Dictionary, teams: Dictionary) -> void:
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
			var normal := n * r.vel.dot(n)
			r.vel = (r.vel - normal) * .68 - normal * .42
			if n.y > .56 and r.vel.length_squared() < 1.96:
				r.resting = true
				r.vel = Vector3.ZERO
			if r.ticks > 0:
				event.emit(r.record(BOUNCE))
	if r.ticks <= 0:
		_detonate(space, r, boxes, teams)

func step(space: PhysicsDirectSpaceState3D, mask: int, boxes: Dictionary,
		teams: Dictionary = {}, _looks: Dictionary = {}) -> void:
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
		elif r.kind in [FRAG, SMOKE]:
			_thrown(space, r, boxes, teams)
		else:
			_flight(space, r, boxes, teams)
