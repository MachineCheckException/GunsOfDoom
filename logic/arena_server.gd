extends "res://logic/arena_match.gd"
## One ENet endpoint serves two independent rooms. Both use the same static map.
## Actors have no mutual physics collision. Hit volumes stay inside their room.
const Teams = preload("res://logic/team_match.gd")
const Frame = preload("res://logic/net_frame.gd")
const CONNECT_TIMEOUT := 4000
const IDLE_TIMEOUT := 8000
var teams := Teams.new()
var _peer: ENetMultiplayerPeer
var _pending: Dictionary[int, int] = {}
var _packed: Dictionary[int, bool] = {}
var _expired: Array[int] = []
var _team_events := PackedByteArray()

func _ready() -> void:
	super._ready()
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = MAP_SHAPE
	map.add_child(hull)
	add_child(map)
	teams.name = "Teams"
	add_child(teams)
	outgoing.connect(_broadcast_to.bind(fighters))
	teams.outgoing.connect(_team_event)
	snapshot_ready.connect(_send_snapshot)
	teams.snapshot_ready.connect(_send_snapshot)

func listen(address: String, port: int) -> Error:
	if not address.is_valid_ip_address() or port < 1 or port > 65535:
		return ERR_INVALID_PARAMETER
	_peer = ENetMultiplayerPeer.new()
	_peer.set_bind_ip(address)
	# Two extra pending handshakes allow an explicit ROOM FULL response.
	var error := _peer.create_server(port, 2 + Wire.TEAM_SLOTS + 2)
	if error != OK:
		_peer = null
		return error
	_peer.peer_connected.connect(_on_connected)
	_peer.peer_disconnected.connect(_remove)
	print("DUST SERVER READY ", address, ":", port, " UDP 1v1 + TEAMS ", Wire.TEAM_SIZE, "v", Wire.TEAM_SIZE)
	return OK

func _exit_tree() -> void:
	if _peer:
		_peer.close()

func _on_connected(id: int) -> void:
	_pending[id] = Time.get_ticks_msec() + CONNECT_TIMEOUT

func _remove(id: int) -> void:
	_pending.erase(id)
	_packed.erase(id)
	if teams.fighters.has(id):
		teams.release(id)
	elif fighters.has(id):
		var f := fighters[id]
		print("LEAVE slot=", f.slot, " score=", f.kills, "/", f.deaths)
		f.body.queue_free()
		fighters.erase(id)

func _drop(id: int) -> void:
	_remove(id)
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
		match data[0]:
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
	_poll()
	_advance(delta)
	teams._advance(delta)
	_flush_team_events()
	# Coalesce this tick's events and snapshots, then send them together.
	if not fighters.is_empty() or not teams.fighters.is_empty():
		_peer.host.flush()

func _broadcast_to(data: PackedByteArray, reliable: bool, room: Dictionary) -> void:
	for id: int in room:
		if id > 0:
			Wire.send(_peer, id, data, reliable)

func _team_event(data: PackedByteArray, reliable: bool) -> void:
	# A simultaneous volley from 60 players should not require 3,600
	# individual ENet sends. Flush on the same tick, in simulation order.
	if not reliable or data[0] not in [Wire.Kind.SHOT, Wire.Kind.HURT]:
		_flush_team_events()
		_broadcast_to(data, reliable, teams.fighters)
		return
	if _team_events.size() + data.size() + 1 > Wire.PACKET_LIMIT:
		_flush_team_events()
	if _team_events.is_empty():
		_team_events.append(Wire.Kind.EVENTS)
	_team_events.append(data.size())
	_team_events.append_array(data)

func _flush_team_events() -> void:
	if not _team_events.is_empty():
		_broadcast_to(_team_events, true, teams.fighters)
		_team_events = PackedByteArray()

func _send_snapshot(at: int, members: Array, points: Array[int]) -> void:
	# Encode once per format in this room, never once per player.
	if not points.is_empty():
		_flush_team_events()
	var modern: Array[PackedByteArray] = []
	var classic: Array[PackedByteArray] = []
	for f: Fighter in members:
		if f.bot:
			continue
		if _packed.has(f.id):
			if modern.is_empty():
				modern = Frame.packets(Frame.encode(at, members, points))
			for data in modern:
				Wire.send(_peer, f.id, data, false)
		else:
			if classic.is_empty():
				classic = Frame.packets(Wire.state(at, members, points))
			for data in classic:
				Wire.send(_peer, f.id, data, false)
