extends "res://logic/arena_match.gd"
## Duel, quick teams and friends share one static map and one endpoint.
## Actors have no mutual physics collision. Hit volumes stay inside their room.
const Teams = preload("res://logic/team_match.gd")
const Friends = preload("res://logic/party_server.gd")
const Packet = preload("res://logic/party_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const Combat = preload("res://logic/net_combat.gd")
var _sequence := 0
const CONNECT_TIMEOUT := 4000
const IDLE_TIMEOUT := 8000
var teams := Teams.new()
var party := Friends.new()
var _peer: ENetMultiplayerPeer
var _pending: Dictionary[int, int] = {}
var _packed: Dictionary[int, bool] = {}
var _expired: Array[int] = []
# Negative = one pending request. Positive = tick of the last repair.
var _repairs: Dictionary[int, int] = {}
var _team_events := PackedByteArray()
var _party_events := PackedByteArray()

func _ready() -> void:
	super._ready()
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = MAP_SHAPE
	map.add_child(hull)
	add_child(map)
	teams.name = "Teams"
	add_child(teams)
	party.name = "Friends"
	add_child(party)
	income.connect(_send_income.bind(self))
	teams.income.connect(_send_income.bind(teams))
	party.income.connect(_send_income.bind(party))
	outgoing.connect(_duel_event)
	teams.outgoing.connect(_bundle.bind(_team_events, teams.fighters, teams))
	party.outgoing.connect(_bundle.bind(_party_events, party.members, party))
	snapshot_ready.connect(_send_snapshot)
	teams.ground.enabled = true
	teams.snapshot_ready.connect(_send_snapshot.bind(_team_events, teams.fighters))
	party.snapshot_ready.connect(_send_snapshot.bind(_party_events, party.members))

func _stamp(data: PackedByteArray) -> void:
	_sequence = (_sequence % 0xffffffff) + 1
	data.encode_u32(1, _sequence)

func _send_income(id: int, reason: int, amount: int, source) -> void:
	if _peer and source.fighters.has(id):
		var batch := PackedByteArray()
		Combat.append(batch, Wire.income(reason, amount), tick, party.round_id if source == party else 0,
				source.slot_lives, source.fighters[id].slot)
		_stamp(batch)
		Wire.send(_peer, id, batch)

func _duel_event(data: PackedByteArray, reliable: bool) -> void:
	if data[0] in Combat.EVENTS:
		var batch := PackedByteArray()
		Combat.append(batch, data, tick, 0, slot_lives)
		_flush(batch, fighters)
	else:
		_broadcast_to(data, reliable, fighters)

func listen(address: String, port: int) -> Error:
	if not address.is_valid_ip_address() or port < 1 or port > 65535:
		return ERR_INVALID_PARAMETER
	_peer = ENetMultiplayerPeer.new()
	_peer.set_bind_ip(address)
	# Two extra pending handshakes allow an explicit ROOM FULL response.
	var error := _peer.create_server(port, 2 + 2 * Wire.TEAM_SLOTS + 2)
	if error != OK:
		_peer = null
		return error
	party.bind_transport(_peer)
	party.rejected.connect(_retire)
	_peer.peer_connected.connect(_on_connected)
	_peer.peer_disconnected.connect(_remove)
	print("DUST SERVER READY ", address, ":", port, " UDP 1v1 + TEAMS ", Wire.TEAM_SIZE, "v", Wire.TEAM_SIZE, " + FRIENDS")
	return OK

func _exit_tree() -> void:
	if _peer:
		_peer.close()

func _on_connected(id: int) -> void:
	_pending[id] = Time.get_ticks_msec() + CONNECT_TIMEOUT

func _retire(id: int) -> void:
	_repairs.erase(id)
	_packed.erase(id)
	_pending[id] = Time.get_ticks_msec() + 500

func _remove(id: int, deliberate := false) -> void:
	_repairs.erase(id)
	party.cancel_review(id)
	_pending.erase(id)
	_packed.erase(id)
	if party.members.has(id):
		party.disconnect_member(id, deliberate)
	elif teams.fighters.has(id):
		teams.release(id)
		if teams.fighters.is_empty():
			teams.ground.clear()
			teams.ground.enabled = true
	elif fighters.has(id):
		var f := fighters[id]
		print("LEAVE slot=", f.slot, " score=", f.kills, "/", f.deaths)
		f.body.queue_free()
		_detach_fighter(f)

func _drop(id: int, deliberate := false) -> void:
	_remove(id, deliberate)
	_peer.disconnect_peer(id, true)

func _join(id: int, data: PackedByteArray) -> void:
	if not _pending.has(id) or data.size() not in [6, 7] or data.decode_u32(1) != Wire.MAGIC:
		return
	var f: Fighter
	var error := Wire.Kind.FULL
	if data.size() == 6 and data[5] == Wire.REVISION:
		if fighters.size() < 2:
			f = _create_fighter(id)
	elif data.size() == 7 and data[5] == Wire.TEAM_REVISION and data[6] < 2:
		f = teams.claim(id, data[6])
	else:
		error = Wire.Kind.VERSION
	if not f:
		Wire.send(_peer, id, Wire.packet(error, 1))
		_pending[id] = Time.get_ticks_msec() + 500
		return
	_pending.erase(id)
	# Keep ENet throttling responsive during bursts of reliable shot events.
	Wire.tune(_peer.get_peer(id))
	Wire.send(_peer, id, Wire.welcome(f.slot))

func _poll() -> void:
	_peer.poll()
	while _peer.get_available_packet_count() > 0:
		var id := _peer.get_packet_peer()
		var data := _peer.get_packet()
		if data.is_empty():
			continue
		if data[0] == Wire.Kind.MARK:
			if party.members.has(id):
				if party.phase == party.Rules.LIVE:
					party.pings.deliver(party, _peer, id, data)
			elif teams.fighters.has(id):
				teams.pings.deliver(teams, _peer, id, data)
			continue
		if data[0] == Wire.Kind.TAKE:
			var match_room: Node = party if party.members.has(id) else teams
			var player: Fighter = match_room.fighters.get(id)
			if player and match_room.ground.take(player, data, tick, _space):
				Wire.send(_peer, id, Wire.equipped(player.life, player.body.weapon))
			continue
		if data[0] == Wire.Kind.REFRESH:
			if data.size() == 5 and _packed.has(id) and data.decode_u32(1) + Wire.GAP_TICKS <= tick \
					and (fighters.has(id) or teams.fighters.has(id) or party.fighters.has(id)):
				var last: int = _repairs.get(id, 0)
				if last >= 0 and (last == 0 or tick - last >= Wire.REPAIR_COOLDOWN):
					_repairs[id] = -1
			continue
		if party.waiting.has(id):
			if data[0] == Wire.Kind.LEAVE:
				_drop(id, true)
			continue
		if party.members.has(id):
			if data[0] == Wire.Kind.LEAVE and data.size() == 1:
				_drop(id, true)
			else:
				party.receive(id, data)
			continue
		match data[0]:
			Packet.Kind.RESUME:
				if _pending.has(id):
					var old := party.resume_member(id, data)
					if old:
						_pending.erase(id)
						_packed[id] = true
						if old > 0:
							_drop(old)
					else:
						Wire.send(_peer, id, Wire.packet(Packet.ErrorCode.EXPIRED, 1))
						_pending[id] = Time.get_ticks_msec() + 500
			Packet.Kind.JOIN:
				if _pending.has(id):
					if party.connect_member(id, data):
						_pending.erase(id)
						_packed[id] = true
					else:
						_pending[id] = Time.get_ticks_msec() + 500
			Wire.Kind.HELLO:
				_join(id, data)
			Wire.Kind.OPTIONS:
				if not _packed.has(id) and (fighters.has(id) or teams.fighters.has(id)) and Wire.supports_packed(data):
					_packed[id] = true
					Wire.send(_peer, id, Wire.options())
			Wire.Kind.AIM:
				var f: Fighter = fighters.get(id) if fighters.has(id) else teams.fighters.get(id)
				if f and not f.aim_enabled and Wire.supports_aim(data):
					f.aim_enabled = true
					Wire.send(_peer, id, Wire.aim_option())
			Wire.Kind.INPUT, Wire.Kind.BATCH:
				if data[0] == Wire.Kind.BATCH and not _packed.has(id):
					continue
				if fighters.has(id):
					_inputs(fighters[id], data)
				elif teams.fighters.has(id):
					teams._inputs(teams.fighters[id], data)
			Wire.Kind.BUY:
				if data.size() != 6 or not Wire.Ballistics.valid_item(data[5]):
					continue
				var room: Node = teams if teams.fighters.has(id) else self
				if room.fighters.has(id):
					var granted: bool = room.buy(room.fighters[id], data)
					Wire.send(_peer, id, Wire.receipt(data, granted))
			Wire.Kind.LEAVE:
				if fighters.has(id) or teams.fighters.has(id) or _pending.has(id):
					_drop(id)
	var now := Time.get_ticks_msec()
	for id in _pending:
		if now > _pending[id]:
			_expired.append(id)
	_check_idle(fighters, now)
	_check_idle(teams.fighters, now)
	party.check_timeouts(now - IDLE_TIMEOUT, _expired)
	# Removing a peer can replace a team member or empty a room.
	for id in _expired:
		_drop(id)
	_expired.clear()

func _check_idle(room: Dictionary[int, Fighter], now: int) -> void:
	for id in room:
		if id > 0 and now - room[id].last_packet > IDLE_TIMEOUT:
			_expired.append(id)

func _physics_process(delta: float) -> void:
	if not _peer:
		return
	tick += 1
	teams.tick = tick
	party.tick = tick
	_poll()
	_advance(delta)
	teams._advance(delta)
	_flush(_team_events, teams.fighters)
	if not party.members.is_empty():
		party.step(delta)
		_flush(_party_events, party.members)
		party.publish()
	# Admission and LIVE assign the client slot. A reliable GROUND sent
	# before them is discarded on an even-tick start or a resumed socket.
	if tick % Wire.STATE_TICKS == 0:
		_send_ground(teams)
		_send_ground(party)
	# Coalesce this tick's events and snapshots, then send them together.
	if not fighters.is_empty() or not teams.fighters.is_empty() or not party.members.is_empty():
		_peer.host.flush()

func _broadcast_to(data: PackedByteArray, reliable: bool, room: Dictionary) -> void:
	for id: int in room:
		if id > 0:
			Wire.send(_peer, id, data, reliable)

func _bundle(data: PackedByteArray, reliable: bool, batch: PackedByteArray, room: Dictionary, source) -> void:
	# Flush each room independently so a volley never crosses matches.
	if not reliable or data[0] not in [Wire.Kind.SHOT, Wire.Kind.HURT, Wire.Kind.FRAG]:
		_flush(batch, room)
		_broadcast_to(data, reliable, room)
		return
	var round_id := party.round_id if source == party else 0
	if not Combat.append(batch, data, tick, round_id, source.slot_lives):
		_flush(batch, room)
		Combat.append(batch, data, tick, round_id, source.slot_lives)

func _flush(batch: PackedByteArray, room: Dictionary) -> void:
	if not batch.is_empty():
		_stamp(batch)
		_broadcast_to(batch, true, room)
		batch.clear()

func _send_ground(match_room) -> void:
	var floor_gear: FloorGear = match_room.ground
	if not floor_gear.enabled:
		return
	var floor_packet := PackedByteArray()
	for id: int in match_room.fighters:
		if id <= 0:
			continue
		var f: Fighter = match_room.fighters[id]
		if f.bot or (f.sent_items == floor_gear.revision and f.sent_to == id):
			continue
		if f.sent_items or not floor_gear.items.is_empty():
			if floor_packet.is_empty():
				floor_packet = floor_gear.packet(tick)
			Wire.send(_peer, id, floor_packet)
		f.sent_items = floor_gear.revision
		f.sent_to = id

func _send_snapshot(at: int, members: Array, points: Array[int], batch := PackedByteArray(), room := {}) -> void:
	# Encode once per format in this room, never once per player.
	_flush(batch, room)
	var modern: Array[PackedByteArray] = []
	var classic: Array[PackedByteArray] = []
	var repaired: Array[PackedByteArray] = []
	for f: Fighter in members:
		if f.bot or f.id <= 0:
			continue
		if _packed.has(f.id):
			if modern.is_empty():
				modern = Frame.packets(Frame.encode(at, members, points))
			if _repairs.get(f.id, 0) == -1:
				if repaired.is_empty():
					for part in modern:
						var copy := part.duplicate()
						if copy[0] == Wire.Kind.PART:
							copy[0] = Wire.Kind.REPAIR
						repaired.append(copy)
				for data in repaired:
					Wire.send(_peer, f.id, data)
				_repairs[f.id] = at
			else:
				for data in modern:
					Wire.send(_peer, f.id, data, false)
		else:
			if classic.is_empty():
				classic = Frame.packets(Wire.state(at, members, points))
			for data in classic:
				Wire.send(_peer, f.id, data, false)
