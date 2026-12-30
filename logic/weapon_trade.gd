extends RefCounted
## Server-owned, short-lived proposal. No weapon leaves a hand until both
## inventories match the terms the two players actually saw.
const Wire = preload("res://logic/net_wire.gd")
const Guns = Wire.Ballistics
const Rules = preload("res://logic/party_rules.gd")
const Bases = preload("res://logic/team_spawns.gd")
const Layout = preload("res://logic/arena_layout.gd")
const TTL := 6 * int(Wire.HZ)
const REACH := 3.25
enum Op { OFFER, ACCEPT, TERMS, CLOSE }
var pending := {}
var _serial := 0

static func enabled(rules: Dictionary) -> bool:
	return rules.get("mode") == Rules.TEAMS and not Rules.co_op(rules) and Rules.single_primary(rules) and Rules.shop_enabled(rules)

static func in_base(layout: Layout, team: int, point: Vector3) -> bool:
	if team not in [0, 1]:
		return false
	var full := layout.arena == Layout.FULL
	var n: int = Bases.POINTS[team].size() if full else layout.team_spawn_count() / 2
	for i in n:
		var at := Bases.feet(team, i) if full else layout.feet(team * n + i)
		if absf(at.y - point.y) < 1.4 and at.distance_squared_to(point) <= 16.0:
			return true
	return false

static func visible(space: PhysicsDirectSpaceState3D, layout: Layout, a: Vector3, b: Vector3) -> bool:
	if a.distance_squared_to(b) > REACH * REACH:
		return false
	var eye := Vector3.UP * 0.88
	var ray := PhysicsRayQueryParameters3D.create(a + eye, b + eye, Layout.mask(layout.arena))
	return space.intersect_ray(ray).is_empty()

static func offer(life: int, slot: int, gun: int, other_life: int, expected: int) -> PackedByteArray:
	var data := Wire.packet(Wire.Kind.TRADE, 13)
	data[1] = Op.OFFER
	data.encode_u32(2, life)
	data[6] = slot
	data[7] = gun
	data.encode_u32(8, other_life)
	data[12] = expected
	return data

static func answer(life: int, id: int) -> PackedByteArray:
	var data := Wire.packet(Wire.Kind.TRADE, 10)
	data[1] = Op.ACCEPT
	data.encode_u32(2, life)
	data.encode_u32(6, id)
	return data

static func terms(p: Dictionary, target: bool) -> PackedByteArray:
	var data := Wire.packet(Wire.Kind.TRADE, 19)
	data[1] = Op.TERMS
	data.encode_u32(2, p.life_b if target else p.life_a)
	data.encode_u32(6, p.id)
	data.encode_u32(10, p.until)
	data[14] = p.slot_a if target else p.slot_b
	data[15] = p.give
	data[16] = p.take
	data[17] = p.rounds
	data[18] = int(target)
	return data

static func read(data: PackedByteArray, life: int) -> Dictionary:
	if data.size() < 6 or data[0] != Wire.Kind.TRADE:
		return {}
	if data[1] == Op.CLOSE and data.size() == 6:
		return {"close": data.decode_u32(2)}
	if data[1] != Op.TERMS or data.size() != 19 or not life or data.decode_u32(2) != life:
		return {}
	if not data.decode_u32(6) or data[14] >= Wire.TEAM_SLOTS or data[18] > 1 or not Guns.valid_weapon(data[15]) \
			or (data[16] and (not Guns.valid_weapon(data[16]) or Guns.slot(data[15]) != Guns.slot(data[16]))) \
			or data[17] > Guns.capacity(data[15]):
		return {}
	return {"id": data.decode_u32(6), "until": data.decode_u32(10), "other": data[14],
			"give": data[15], "take": data[16], "rounds": data[17], "target": bool(data[18])}

static func _possible(room, a, b) -> bool:
	if not a or not b or a == b or a.bot or b.bot or a.id <= 0 or b.id <= 0 \
			or a.team < 0 or a.team != b.team or a.body.hp <= 0 or b.body.hp <= 0:
		return false
	if room.variant and (not room.variant.shop(a) or not room.variant.shop(b)):
		return false
	var base: int = room.variant.base_team(a) if room.variant else a.team
	return in_base(room.layout, base, a.body.position) and in_base(room.layout, base, b.body.position) \
			and visible(room._space, room.layout, a.body.position, b.body.position)

static func _valid(room, p: Dictionary) -> bool:
	if room.tick >= p.until or room.phase != Rules.LIVE:
		return false
	var a = room.fighters.get(p.a)
	var b = room.fighters.get(p.b)
	if not _possible(room, a, b) or a.life != p.life_a or b.life != p.life_b:
		return false
	if a.body.weapon != p.give or a.body.ammo() != p.rounds or b.body.in_slot(Guns.slot(p.give)) != p.take:
		return false
	return not p.take or b.body.magazines[p.take - 1] == p.returned

func _close(p: Dictionary, out: Callable) -> void:
	pending.erase(p.a)
	pending.erase(p.b)
	var data := Wire.packet(Wire.Kind.TRADE, 6)
	data[1] = Op.CLOSE
	data.encode_u32(2, p.id)
	out.call(p.a, data)
	out.call(p.b, data)

func expire(room, out: Callable) -> void:
	for p: Dictionary in pending.values():
		if pending.has(p.a) and not _valid(room, p):
			_close(p, out)

func request(room, peer: int, data: PackedByteArray, out: Callable) -> bool:
	if room.phase != Rules.LIVE or not enabled(room.rules) or data.size() < 6 or data[0] != Wire.Kind.TRADE:
		return false
	var sender = room.fighters.get(peer)
	if not sender or data.decode_u32(2) != sender.life:
		return false
	if data[1] == Op.OFFER and data.size() == 13 and not pending.has(peer):
		for b in room.fighters.values():
			if b.slot != data[6] or b.life != data.decode_u32(8) or pending.has(b.id) or not _possible(room, sender, b):
				continue
			var gun: int = sender.body.weapon
			var other: int = b.body.in_slot(Guns.slot(gun))
			if gun != data[7] or gun in [Guns.PISTOL, Guns.BLADE] or other == gun or other != data[12]:
				return false
			_serial = _serial % 0xffffffff + 1
			var p := {"id": _serial, "until": room.tick + TTL, "a": peer, "b": b.id,
					"life_a": sender.life, "life_b": b.life, "slot_a": sender.slot, "slot_b": b.slot,
					"give": gun, "take": other, "rounds": sender.body.ammo(),
					"returned": b.body.magazines[other - 1] if other else 0}
			pending[peer] = p
			pending[b.id] = p
			out.call(peer, terms(p, false))
			out.call(b.id, terms(p, true))
			return true
	if data[1] == Op.ACCEPT and data.size() == 10 and pending.has(peer):
		var p: Dictionary = pending[peer]
		if p.b != peer or data.decode_u32(6) != p.id:
			return false
		_close(p, out)
		if not _valid(room, p):
			return false
		var giver = room.fighters[p.a]
		if p.take:
			giver.body.take_weapon(p.take, p.returned)
		else:
			giver.body.select(giver.body.in_slot(Guns.Slot.SIDEARM) if giver.body.in_slot(Guns.Slot.SIDEARM) else Guns.BLADE, null)
			giver.body.owned_mask &= ~(1 << (p.give - 1))
			giver.body.magazines[p.give - 1] = Guns.capacity(p.give)
		sender.body.take_weapon(p.give, p.rounds)
		sender.body.select(p.give, null)
		for f in [sender, giver]:
			out.call(f.id, Wire.equipped(f.life, f.body.weapon))
		return true
	return false
