extends RefCounted
## Owned by a single authoritative match. Each command refers to an exact
## life and slot revision. Projectiles survive respawn but never a change
## of player identity. A returning connection receives a full field snapshot.
const Catalog = preload("res://logic/device_catalog.gd")
const Gear = Catalog.Gear
const Packet = preload("res://logic/device_wire.gd")
const Net = Packet.Net
const Rules = Catalog.Rules
const Runner = Net.Runner
const Medkit = preload("res://logic/medkit.gd")
var _healing := {}
var room
var flight := Gear.new()
const Field = preload("res://logic/room_field.gd")
var field: Field
var previous_smoke := Callable()
var choices: Array[int] = []
var slots := {}
var _known := {}
var _next := {}
var _keep := false
var boxes := {}
var teams := {}
var actors := {}

var party := true

func _init(host, in_party := true) -> void:
	room = host
	party = in_party
	flight.friendly_fire = room.friendly_fire
	flight.event.connect(_event)
	flight.damage.connect(_impact)
	if not party:
		return
	choices = Catalog.available(room.rules)
	if Gear.BARRIER in choices:
		field = Field.new()
		field.host(room,self)
	flight.recover_knives = true
	flight.cover.connect(hit)
	flight.blinded.connect(_flash)
	flight.flash_view = _flash_view
	previous_smoke = room.pings.smoke
	room.set_smoke_test(obscured)

func obscured(a: Vector3, b: Vector3) -> bool:
	return flight.obscured(a, b) or (previous_smoke.is_valid() and previous_smoke.call(a, b))

func hit(contact: Dictionary, power: int) -> bool:
	return field != null and field.hit(contact,power)

func clear() -> void:
	if field:
		field.stop()
		field = null
	if party and room.pings.smoke == obscured:
		room.set_smoke_test(previous_smoke)
	reset_round()

func reset_round() -> void:
	for slot: int in _healing.keys():
		_forget_medkit(slot)
	flight.reset()
	flight.friendly_fire = room.friendly_fire
	if field:
		field.reset()
	_next.clear()

func _event(record: Dictionary) -> void:
	var packet := Packet.event(record)
	if not party:
		room._broadcast(packet)
		return
	for peer: int in room.members:
		if peer > 0:
			room.device_packet.emit(peer, packet)
	if record.op == Gear.BOUNCE and record.kind == Gear.FRAG and record.vel.is_zero_approx():
		room.bot_avoid(-1, record.pos, Gear.FRAG_RADIUS, float(record.ticks) / Gear.HZ)
	if record.op == Gear.FIELD and record.kind == Gear.FIRE:
		room.bot_avoid(-1, record.pos, Gear.FIRE_RADIUS, float(record.ticks) / Gear.HZ)
	elif record.op == Gear.CLEAR and record.kind == Gear.FIRE:
		# A smoke can free this lane early. Preserve unrelated movement
		# orders and another active hazard at the same position.
		for row: Dictionary in flight.snapshot():
			if row.kind == Gear.FIRE and row.op == Gear.FIELD and row.pos.is_equal_approx(record.pos):
				return
		for brain in room._brains:
			var task = brain.task
			if task.remaining > 0 and task.reach == Gear.FIRE_RADIUS and task.alert.is_equal_approx(record.pos):
				task.stop_avoidance()

func _flash_view(slot: int) -> Transform3D:
	var body: Runner = actors[slot].body
	body.update_camera()
	return Transform3D(body.camera.global_basis,body.eye())

func _flash(slot: int, ticks: int) -> void:
	var f = actors.get(slot)
	if f and f.id > 0:
		room.device_packet.emit(f.id, Packet.flash(ticks))

func _impact(owner: int, slot: int, amount: int, zone: int, at: Vector3, kind: int, _id: int) -> void:
	var attacker = actors.get(owner)
	var target = actors.get(slot)
	if not attacker or not target or target.body.hp <= 0 or amount <= 0 or (party and room.variant and not room.variant.vulnerable(target)):
		return
	var self_hit := slot == owner
	var ally: bool = attacker.team >= 0 and attacker.team == target.team
	if ally and not self_hit and not flight.friendly_fire:
		return
	if Gear.Rules.in_flight(kind) and not self_hit:
		amount = room._direct_damage(attacker, target, zone, amount)
		if amount <= 0:
			return
	var previous: int = target.body.armor
	var hit: int = target.body.take_hit(amount)
	var shield := 0 if previous == 0 else (Net.SHIELD_HIT if target.body.armor else Net.SHIELD_BROKEN)
	if not self_hit and not ally:
		room._record_damage(attacker, target, hit)
	var lethal: bool = not target.body.hp
	room._broadcast(Net.hurt(slot, owner, hit, at, zone, lethal, shield, ally and not self_hit))
	if lethal:
		if self_hit or ally:
			if self_hit and Net.own_blast(kind):
				target.cause_weapon = kind
				target.cause_zone = 0
			room._die(target, null)
			# Cooperative rules can convert a lethal hit into a down.
			# A later death must not inherit this blast.
			if not target.respawn and not target.eliminated:
				target.cause_weapon = 0
		else:
			target.cause_weapon = kind
			target.cause_zone = zone
			room._die(target, attacker)

func gather() -> void:
	flight.shifts.clear()
	boxes.clear()
	actors.clear()
	teams.clear()
	for f in room.fighters.values():
		actors[f.slot] = f
		if f.eliminated or f.body.hp <= 0:
			continue
		var point: Vector3 = f.body.position
		boxes[f.slot] = Vector4(point.x, point.y, point.z, Runner.CROUCHED if f.body.crouched else Runner.STANDING)
		if f.body.peek.level:
			flight.shifts[f.slot] = f.body.peek_shift()
		teams[f.slot] = f.team

func step() -> void:
	var deployed := field != null and field.active()
	if flight.needs_targets() or (deployed and field.needs_targets()):
		gather()
	if deployed:
		field.step(boxes,teams)
	if flight.active():
		flight.step(room._space, room._shot_ray.collision_mask, boxes, teams)
	if not _healing.is_empty():
		_advance_medkits()

func _forget_medkit(slot: int) -> void:
	if not _healing.has(slot):
		return
	var body = _healing[slot].body
	if is_instance_valid(body):
		body.medkit_until = 0
	_healing.erase(slot)

func _advance_medkits() -> void:
	# Resolve direct hits, flames, mines and explosions before granting HP
	# on the final tick. Iterate only the players currently treating a wound.
	for slot: int in _healing.keys():
		var f = _healing[slot]
		if f.eliminated or (room.variant and room.variant.frozen(f)):
			f.body.medkit_until = 0
		var result := Medkit.advance(f.body, room.tick)
		if result != Packet.HEALING:
			_healing.erase(slot)
			_report(f, result)

func start(f) -> void:
	_forget_medkit(f.slot)
	flight.clear_flash(f.slot)
	if field:
		f.body.world_mask(room._shot_ray.collision_mask)
	var item: int = slots.get(f.slot, {}).get("kind", 0) if _keep else 0
	slots[f.slot] = {"kind": item, "serial": 1}
	_known.erase(f.slot)
	_next.erase(f.slot)

func forget(f) -> void:
	_forget_medkit(f.slot)
	flight.forget(f.slot)
	if field:
		field.forget(f.slot)
	slots.erase(f.slot)
	_known.erase(f.slot)
	_next.erase(f.slot)

func sync() -> void:
	for peer: int in room.members:
		if peer <= 0:
			continue
		var f = room.fighters.get(peer)
		if not f or _known.get(f.slot, -1) == peer or not slots.has(f.slot):
			continue
		_known[f.slot] = peer
		_report(f, Packet.CURRENT)
		var records := flight.snapshot()
		if field:
			records.append_array(field.snapshot(f.team))
		for packet in Packet.sync_packets(records, room.tick):
			room.device_packet.emit(peer, packet)
		var ticks := flight.flash_left(f.slot)
		if ticks > 0:
			room.device_packet.emit(peer, Packet.flash(ticks))

func _report(f, reason: int, duration := 0) -> void:
	if f.id > 0:
		if f.body.medkit_until and reason in [Packet.CURRENT, Packet.HEALING]:
			reason = Packet.HEALING
			duration = clampi(f.body.medkit_until - room.tick, 1, Medkit.TICKS)
		var s: Dictionary = slots[f.slot]
		room.device_packet.emit(f.id, Packet.inventory(f.life, s.serial, s.kind, reason, duration))

func _set_slot(f, kind: int, reason: int) -> void:
	var s: Dictionary = slots[f.slot]
	s.kind = kind
	s.serial = s.serial % 65535 + 1
	_report(f, reason)

func _buy(f, kind: int) -> bool:
	if not Rules.shop_enabled(room.rules) or (room.variant and not room.variant.shop(f)) or slots[f.slot].kind == kind:
		return false
	if kind == Gear.KNIFE and flight.outstanding_knife(f.slot):
		return false
	if kind == Gear.MINE and (not field or not field.can_deploy(kind, f.slot)):
		return false
	var cost := 0 if Rules.training(room.rules) else Catalog.price(kind)
	if f.body.credits < cost:
		return false
	f.body.credits -= cost
	_set_slot(f, kind, Packet.PURCHASED)
	return true

func _use(f, kind: int) -> bool:
	var body: Runner = f.body
	if slots[f.slot].kind != kind or room.tick < _next.get(f.slot, 0) or body.mantle.remaining \
			or body.reload_ticks or body.salvo or body.swap > 0 or body.cooldown > 0:
		return false
	if kind == Gear.MEDKIT:
		if not Medkit.begin(body, room.tick):
			return false
		_healing[f.slot] = f
		_set_slot(f, 0, Packet.HEALING)
		return true
	body.update_camera()
	var dir: Vector3 = -body.camera.global_basis.z
	if kind in [Gear.BARRIER, Gear.MINE]:
		gather()
		if not field or not field.place(f,dir,kind,boxes):
			return false
	elif not flight.launch(kind, f.slot, body.eye(), dir, f.team):
		return false
	_next[f.slot] = room.tick + 28
	body.cooldown = 15
	_set_slot(f, kind if kind != Gear.KNIFE and Rules.training(room.rules) else 0, Packet.CONSUMED)
	return true

func _collect_knife(f, id: int) -> bool:
	var body: Runner = f.body
	if slots[f.slot].kind or body.mantle.remaining or (room.variant and room.variant.frozen(f)):
		return false
	if not flight.take_knife(id, f.slot, body.position, body.eye(), room._space, body.collision_mask):
		return false
	_set_slot(f, Gear.KNIFE, Packet.RECOVERED)
	return true

func accept(f, data: PackedByteArray) -> bool:
	if f.bot or f.id <= 0 or not slots.has(f.slot) or f.body.hp <= 0 or f.eliminated:
		return false
	var req := Packet.action(data, f.life)
	if req.is_empty():
		return false
	if not _healing.has(f.slot) and req.kind in choices and slots[f.slot].serial == req.serial:
		if req.op == Packet.RECLAIM and req.kind == Gear.KNIFE and _collect_knife(f, req.id):
			return true
		if req.op == Packet.BUY and _buy(f, req.kind):
			return true
		if req.op == Packet.USE and not (room.variant and room.variant.frozen(f)) and _use(f, req.kind):
			return true
	_report(f, Packet.DECLINED)
	return false
