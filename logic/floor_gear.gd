extends RefCounted
## Transient inventory for one simulation. The server swaps ownership and
## consumes an item id atomically, before publishing a new ground list.
const Wire = preload("res://logic/net_wire.gd")
const Guns = Wire.Ballistics
const Runner = Wire.Runner
const LIMIT := 16
const LIFETIME := 20 * 70
const REACH := 1.5
const RECORD := 16
var enabled := false
var revision := 1
var items: Dictionary[int, Dictionary] = {}
var _serial := 0

func clear() -> void:
	items.clear()
	enabled = false
	revision += 1

func expire(tick: int) -> void:
	while not items.is_empty():
		var id: int = items.keys()[0]
		if items[id].expires > tick:
			return
		items.erase(id)
		revision += 1

# Authored supply points may offer a pair of pistols. Death still drops
# only the primary. A replaced paid pistol stays on the ground, DART does not.
static func can_place(id: int) -> bool:
	return Guns.valid_weapon(id) and (Guns.slot(id) == Guns.Slot.PRIMARY or id in [Guns.JUDGE, Guns.TWIN])

func place(id: int, rounds: int, point: Vector3, tick: int) -> int:
	if not enabled or not can_place(id) \
			or rounds < 0 or rounds > Guns.capacity(id) or not point.is_finite() or point.length() > 250.0:
		return 0
	_serial = 1 if _serial >= 0xffffffff else _serial + 1
	if items.size() >= LIMIT:
		items.erase(items.keys()[0])
	items[_serial] = {"id": _serial, "weapon": id, "rounds": rounds, "at": point, "expires": tick + LIFETIME}
	revision += 1
	return _serial

func drop(body: Runner, tick: int, space: PhysicsDirectSpaceState3D) -> void:
	if not enabled or body.position.y < -8.0:
		return
	var gun := body.in_slot(Guns.Slot.PRIMARY)
	if not gun:
		return
	var pos := body.position
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.45,
			pos + Vector3.DOWN * 8.0, body.collision_mask))
	if not hit.is_empty():
		place(gun, body.magazines[gun - 1], hit.position + Vector3.UP * 0.13, tick)

static func can_reach(body: Runner, item: Dictionary, space: PhysicsDirectSpaceState3D) -> bool:
	if body.hp <= 0 or body.position.distance_squared_to(item.at) > REACH * REACH:
		return false
	if body.has_weapon(item.weapon) and body.magazines[item.weapon - 1] >= item.rounds:
		return false
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(body.eye(), item.at, body.collision_mask)).is_empty()

func take(f, data: PackedByteArray, tick: int, space: PhysicsDirectSpaceState3D) -> bool:
	if not enabled or not f or f.bot or f.id <= 0 or data.size() != 10 or data[0] != Wire.Kind.TAKE \
			or data.decode_u32(1) != f.life:
		return false
	return _pickup(f.body, data.decode_u32(5), data[9], tick, space)

# Bots don't own a network peer. They must pass the same reach, sight,
# expiry, inventory and ownership checks as a player. Never accept a TAKE
# packet for a bot, even if the caller knows its slot and life.
func take_bot(f, id: int, tick: int, space: PhysicsDirectSpaceState3D) -> bool:
	if not enabled or not f or not f.bot or f.eliminated or f.id >= 0 or not items.has(id):
		return false
	return _pickup(f.body, id, f.body.replacement(items[id].weapon), tick, space)

func _pickup(body: Runner, id: int, expected: int, tick: int, space: PhysicsDirectSpaceState3D) -> bool:
	var item: Dictionary = items.get(id, {})
	if item.is_empty() or tick >= item.expires:
		return false
	var old := body.replacement(item.weapon)
	if expected != old or not can_reach(body, item, space):
		return false
	var count := body.magazines[old - 1] if old else 0
	items.erase(item.id)
	revision += 1
	if old and can_place(old):
		place(old, count, item.at, tick)
	body.take_weapon(item.weapon, item.rounds)
	if item.weapon != body.weapon:
		body.select(item.weapon, null)
	body.ballistics.profile = body.weapon
	return true

static func request(life: int, serial: int, expected: int) -> PackedByteArray:
	var data := Wire.packet(Wire.Kind.TAKE, 10)
	data.encode_u32(1, life)
	data.encode_u32(5, serial)
	data[9] = expected
	return data

func packet(tick: int) -> PackedByteArray:
	var data := Wire.packet(Wire.Kind.GROUND, 5 + items.size() * RECORD)
	data.encode_u32(1, tick)
	var i := 5
	for item: Dictionary in items.values():
		var p: Vector3 = item.at
		data.encode_u32(i, item.id)
		data[i + 4] = item.weapon
		data[i + 5] = item.rounds
		data.encode_u32(i + 6, item.expires)
		for j in 3:
			data.encode_s16(i + 10 + j * 2, roundi(p[j] * 100.0))
		i += RECORD
	return data

static func unpack(data: PackedByteArray) -> Dictionary:
	if data.size() < 5 or data[0] != Wire.Kind.GROUND or (data.size() - 5) % RECORD or data.size() > 5 + LIMIT * RECORD:
		return {}
	var tick := data.decode_u32(1)
	var rows: Dictionary[int, Dictionary] = {}
	for i in range(5, data.size(), RECORD):
		var id := data.decode_u32(i)
		var gun := data[i + 4]
		var rounds := data[i + 5]
		var expires := data.decode_u32(i + 6)
		var point := Vector3(data.decode_s16(i + 10), data.decode_s16(i + 12), data.decode_s16(i + 14)) / 100.0
		if not id or rows.has(id) or not can_place(gun) \
				or rounds > Guns.capacity(gun) or expires <= tick or expires > tick + LIFETIME or point.length() > 250.0:
			return {}
		rows[id] = {"id": id, "weapon": gun, "rounds": rounds, "at": point, "expires": expires}
	return {"tick": tick, "items": rows}
