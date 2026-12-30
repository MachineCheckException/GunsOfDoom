extends RefCounted
## Requests carry only a life number and the button. Never accept a position,
## target id or recipient list from the machine that sends the ping.
const Wire = preload("res://logic/net_wire.gd")
const Layout = preload("res://logic/arena_layout.gd")
const Zones = preload("res://logic/hit_zones.gd")
const Runner = preload("res://logic/runner.gd")
const Mark = preload("res://logic/signal_marks.gd")
const DELAY := 24
const SIZE := 20
var smoke := Callable()
var _next := {}

static func request(life: int, kind: int) -> PackedByteArray:
	if life <= 0 or kind < 0 or kind > Mark.Kind.HELP:
		return PackedByteArray()
	var data := Wire.packet(Wire.Kind.MARK, 6)
	data.encode_u32(1, life)
	data[5] = kind
	return data

static func unpack(data: PackedByteArray, tick: int) -> Dictionary:
	if data.size() != SIZE or data[0] != Wire.Kind.MARK or data[1] >= Wire.TEAM_SLOTS or data[2] > 1 or data[3] > Mark.Kind.ENEMY:
		return {}
	var at := Vector3(data.decode_float(8), data.decode_float(12), data.decode_float(16))
	if not at.is_finite() or at.length_squared() > 62500.0 or absi(tick - data.decode_u32(4)) > Mark.TICKS:
		return {}
	return {"slot": data[1], "team": data[2], "kind": data[3], "at": at}

func resolve(room, sender: int, data: PackedByteArray) -> PackedByteArray:
	if data.size() != 6 or data[0] != Wire.Kind.MARK or data[5] > Mark.Kind.HELP or sender <= 0:
		return PackedByteArray()
	var f = room.fighters.get(sender)
	if not f or f.bot or not room._is_contact(f) or f.life != data.decode_u32(1) or f.eliminated:
		return PackedByteArray()
	var stamp: Vector2i = _next.get(f.slot, Vector2i.ZERO)
	if stamp.x == f.life and stamp.y > room.tick:
		return PackedByteArray()
	_next[f.slot] = Vector2i(f.life, room.tick + DELAY)
	var kind := int(data[5])
	var origin: Vector3 = f.body.eye()
	var point: Vector3 = f.body.position
	if kind == Mark.Kind.HERE:
		f.body.update_camera()
		var dir: Vector3 = -f.body.camera.global_basis.z
		var ray := PhysicsRayQueryParameters3D.create(origin, origin + dir * 90.0, room._shot_ray.collision_mask)
		var nearest := origin.distance_to(room._space.intersect_ray(ray).get("position", ray.to))
		for target in room.fighters.values():
			if target == f or not room._is_contact(target):
				continue
			var pos: Vector3 = target.body.position
			var shape := Vector4(pos.x, pos.y, pos.z, Runner.CROUCHED if target.body.crouched else Runner.STANDING)
			var probe := Zones.intersect(origin, dir, shape, target.body.peek_shift())
			if probe.x < 0.0 or probe.x >= nearest:
				continue
			nearest = probe.x
			kind = Mark.Kind.HERE if target.team == f.team else Mark.Kind.ENEMY
		point = origin + dir * nearest
		if smoke.is_valid() and smoke.call(origin, point):
			return PackedByteArray()
	elif kind in [Mark.Kind.A, Mark.Kind.B]:
		var sites := Layout.objectives(room._bot_arena)
		point = sites.a if kind == Mark.Kind.A else sites.b
	var result := Wire.packet(Wire.Kind.MARK, SIZE)
	result[1] = f.slot
	result[2] = f.team
	result[3] = kind
	result.encode_u32(4, room.tick)
	for i in 3:
		result.encode_float(8 + i * 4, point[i])
	if kind in [Mark.Kind.HELP, Mark.Kind.COVER, Mark.Kind.ENEMY]:
		room.bot_mark(f.team, point)
	return result

func deliver(room, peer: ENetMultiplayerPeer, id: int, data: PackedByteArray) -> void:
	var response := resolve(room, id, data)
	if response.is_empty():
		return
	for member in room.fighters.values():
		if member.id > 0 and not member.bot and member.team == response[2]:
			Wire.send(peer, member.id, response)
