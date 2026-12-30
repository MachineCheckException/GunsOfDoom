extends Node
## A client uses its own ENet peer. No global scene replication and no server
## control over the camera, local widget tree, or files.
const Command = preload("res://logic/controls.gd")
const Runner = preload("res://logic/runner.gd")
const Wire = preload("res://logic/net_wire.gd")
const Meter = preload("res://logic/net_meter.gd")
const Frame = preload("res://logic/net_frame.gd")
const FloorGear = preload("res://logic/floor_gear.gd")
const InputWindow = preload("res://logic/net_input.gd")
const RoomWire = preload("res://logic/party_wire.gd")
const DeviceWire = preload("res://logic/device_wire.gd")
const Combat = preload("res://logic/net_combat.gd")
const Rules = preload("res://logic/party_rules.gd")
const JOIN_TIMEOUT := 4000
const IDLE_TIMEOUT := 6000
const PREDICTIONS := 160

const Ping = preload("res://logic/team_ping.gd")
signal device_received(data: Dictionary)
signal mark_received(slot: int, team: int, kind: int, at: Vector3)
signal room_updated(state: Dictionary)
signal room_notice(message: String)
signal awaiting_host
signal applications(requests: Array)
var review_pending := false
signal joined(slot: int)
signal lost(reason: String)
signal snapshot(players: Array)
signal shot(slot: int, origin: Vector3, end: Vector3, weapon: int)
signal volley(slot: int, origin: Vector3, ends: PackedVector3Array, weapon: int, parity: int)
signal receipt(item: int, granted: bool)
signal income(reason: int, amount: int)
signal hurt(victim: int, attacker: int, amount: int, source: Vector3)
signal trade_received(terms: Dictionary)
signal equipped(weapon: int)
signal ground_list(items: Dictionary)
signal elimination(tick: int, victim: int, attacker: int, weapon: int, zone: int)
signal impact(victim: int, attacker: int, amount: int, source: Vector3, zone: int, lethal: bool, shield: int, ally: int)

var _peer: ENetMultiplayerPeer
var _meter := Meter.new()
var _slot := -1
var _team := -1
var team_scores: Array[int] = [0, 0]
var room_state := {}
var _nickname := ""
var _proof := PackedByteArray()
var _returning := PackedByteArray()
var _ticket := PackedByteArray()
var interrupted := PackedByteArray()
var _member := 0
var _room_assembly := Frame.Assembly.new()
var _device_inbox := DeviceWire.new()
var _combat := Combat.new()
var _next_ping := 0
var _sent_hello := false
var _packed := false
var aim_enabled := false
var _window := InputWindow.new()
var _assembly := Frame.Assembly.new()
var _last_receive := 0
var _server_tick := 0
var _repair := Frame.Assembly.new()
var _quiet_ticks := 0
var _ask_after := 0
var _life := 0
var _holding := false
var _hold_tick := 0
var _seq := 0
var _ack := 0
var _frames: Array[PackedByteArray] = []
var _predicted := PackedVector3Array()
var release_required := false
var _trigger_down := false
var _gun_commands := PackedInt32Array()
var _prediction_start := 1

func _ready() -> void:
	process_physics_priority = -20

func net_stats() -> Dictionary:
	var rtt := 0.0
	if _peer and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		var server := _peer.get_peer(1)
		if server:
			rtt = server.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)
	return _meter.read(rtt)

func join_server(host: String, port: int = 31820, team := -1) -> Error:
	leave()
	host = host.strip_edges()
	if not host.is_valid_ip_address() or port < 1 or port > 65535 or team not in [-1, 0, 1]:
		return ERR_INVALID_PARAMETER
	_peer = ENetMultiplayerPeer.new()
	var result := _peer.create_client(host, port)
	if result != OK:
		_peer = null
		return result
	_team = team
	_last_receive = Time.get_ticks_msec()
	return OK

func join_friends(host: String, port: int, nick: String, ticket := PackedByteArray()) -> Error:
	if not ticket.is_empty() and ticket.size() != 16:
		return ERR_INVALID_PARAMETER
	var clean := Rules.clean(nick)
	if clean.is_empty():
		return ERR_INVALID_PARAMETER
	var result := join_server(host, port)
	if result == OK:
		_nickname = clean
		_ticket = ticket
	return result

func return_packet() -> PackedByteArray:
	if not _member or room_state.is_empty():
		return PackedByteArray()
	return RoomWire.resume(_member, room_state.round_id, _proof)

func resume_friends(host: String, port: int, nick: String, packet: PackedByteArray) -> Error:
	if packet.size() != 7 + RoomWire.PROOF_BYTES or packet[0] != RoomWire.Kind.RESUME:
		return ERR_INVALID_PARAMETER
	var err := join_friends(host, port, nick)
	if err == OK:
		_returning = packet
	return err

func room_action(what: String, args: Dictionary = {}) -> bool:
	if not _peer or _member == 0 or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var packet := RoomWire.action(what, args, room_state)
	if packet.is_empty():
		return false
	Wire.send(_peer, 1, packet)
	_meter.outgoing += packet.size()
	_peer.host.flush()
	return true

func _exit_tree() -> void:
	leave()

func leave(deliberate := true) -> void:
	interrupted = PackedByteArray()
	if _peer:
		var old := _peer
		_peer = null
		if deliberate and old.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			Wire.send(old, 1, Wire.packet(Wire.Kind.LEAVE, 1))
			old.host.flush()
		if deliberate and _member and is_inside_tree() and old.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			# Keep ENet alive for the reliable LEAVE. Closing it in the same
			# poll can make a deliberate exit look like a network outage.
			_finish_leave(old)
		else:
			old.close()
	_nickname = ""
	review_pending = false
	_proof = PackedByteArray()
	_ticket = PackedByteArray()
	_returning = PackedByteArray()
	_member = 0
	_next_ping = 0
	room_state = {}
	_room_assembly = Frame.Assembly.new()
	_device_inbox = DeviceWire.new()
	_combat = Combat.new()
	_slot = -1
	_meter = Meter.new()
	_team = -1
	team_scores.fill(0)
	_sent_hello = false
	_packed = false
	aim_enabled = false
	_server_tick = 0
	_reset_repairs()
	_assembly = Frame.Assembly.new()
	_new_life(0)

func _finish_leave(old: ENetMultiplayerPeer) -> void:
	var deadline := Time.get_ticks_msec() + 500
	for i in 42:
		await get_tree().physics_frame
		if not is_inside_tree() or Time.get_ticks_msec() >= deadline:
			break
		old.poll()
		if old.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			break
	old.close()

func _new_life(value: int) -> void:
	_life = value
	_holding = false
	_hold_tick = 0
	_trigger_down = false
	release_required = false
	_seq = 0
	_ack = 0
	_frames.clear()
	_window.clear()
	reset_prediction()

func reset_prediction() -> void:
	# Pre-reset packets and overwritten ring slots must never correct a warp.
	if _predicted.is_empty():
		_predicted.resize(PREDICTIONS)
		_gun_commands.resize(PREDICTIONS)
	_prediction_start = _seq + 1

func _fail(reason: String) -> void:
	var dropped := reason in ["SERVER DISCONNECTED", "SERVER TIMED OUT", "NO CONNECTION"]
	var confirmation := return_packet() if dropped else PackedByteArray()
	leave(not dropped)
	interrupted = confirmation
	lost.emit(reason)
	interrupted = PackedByteArray()

func _reset_repairs() -> void:
	_repair = Frame.Assembly.new()
	_quiet_ticks = 0
	_ask_after = 0

func _check_gap(link: ENetMultiplayerPeer, old_tick: int) -> void:
	if _slot < 0 or (not _packed and not _member):
		return
	_ask_after = maxi(0, _ask_after - 1)
	_quiet_ticks = _quiet_ticks + 1 if old_tick == _server_tick else 0
	if _quiet_ticks < Wire.GAP_TICKS or _ask_after:
		return
	# Recover a whole current state. Never retransmit a history of movement.
	var request := Wire.packet(Wire.Kind.REFRESH, 5)
	request.encode_u32(1, _server_tick)
	Wire.send(link, 1, request)
	_meter.outgoing += request.size()
	_ask_after = Wire.REPAIR_COOLDOWN

func _physics_process(_delta: float) -> void:
	var link := _peer
	if not link:
		return
	link.poll()
	if link.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_fail("SERVER DISCONNECTED" if _slot >= 0 or _member else "NO CONNECTION")
		return
	if not _sent_hello and link.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_sent_hello = true
		Wire.tune(link.get_peer(1))
		if not _returning.is_empty():
			Wire.send(link, 1, _returning)
			_returning = PackedByteArray()
		elif not _nickname.is_empty():
			Wire.send(link, 1, RoomWire.join(_nickname) if _ticket.is_empty() else RoomWire.invitation(_nickname, _ticket))
			_ticket = PackedByteArray()
		else:
			Wire.send(link, 1, Wire.hello(_team))
			Wire.send(link, 1, Wire.options())
			Wire.send(link, 1, Wire.aim_option())
	var old_tick := _server_tick
	while link == _peer and link.get_available_packet_count() > 0:
		var sender := link.get_packet_peer()
		var data := link.get_packet()
		if sender == 1 and not data.is_empty():
			_meter.incoming += data.size()
			# In-process practice still submits raw events synchronously.
			# Network peers must always attach their combat generation.
			if data[0] not in Combat.EVENTS and data[0] != Wire.Kind.EVENTS:
				_receive(data)
	var now := Time.get_ticks_msec()
	if link != _peer:
		return
	_check_gap(link, old_tick)
	var timeout := JOIN_TIMEOUT if _slot < 0 and not _member else IDLE_TIMEOUT
	if now - _last_receive > (32500 if review_pending else timeout):
		_fail("SERVER TIMED OUT")
	elif _member and now >= _next_ping:
		_next_ping = now + 1000
		Wire.send(link, 1, Wire.packet(RoomWire.Kind.PING, 1))

func _room_packet(data: PackedByteArray) -> void:
	match data[0]:
		RoomWire.ErrorCode.BUSY: _fail("MATCH IN PROGRESS")
		RoomWire.ErrorCode.FULL: _fail("LOBBY FULL")
		RoomWire.ErrorCode.VERSION: _fail("VERSION MISMATCH")
		RoomWire.ErrorCode.BAD_NAME: _fail("BAD NAME")
		RoomWire.ErrorCode.EXPIRED: _fail("RETURN EXPIRED")
		RoomWire.ErrorCode.TICKET: _fail("BAD TICKET")
		RoomWire.ErrorCode.DENIED: _fail("DENIED")
		RoomWire.Kind.WAIT:
			if not _member and data.size() == 1:
				_last_receive = Time.get_ticks_msec()
				review_pending = true
				awaiting_host.emit()
		RoomWire.Kind.REQUESTS:
			if _member and room_state.get("host") == _member and room_state.get("phase") == Rules.LOBBY:
				applications.emit(RoomWire.requests(data))
		RoomWire.Kind.ADMIT:
			if not _member and data.size() == 2 + RoomWire.PROOF_BYTES and data[1] > 0 and data[1] <= Wire.TEAM_SLOTS:
				_member = data[1]
				review_pending = false
				_proof = data.slice(2)
				_packed = true
				aim_enabled = true
				_last_receive = Time.get_ticks_msec()
		RoomWire.Kind.PING:
			if _member and data.size() == 1:
				_last_receive = Time.get_ticks_msec()
		RoomWire.Kind.NOTICE:
			if _member and data.size() > 1 and data.size() <= 1 + RoomWire.MAX_TEXT:
				room_notice.emit(data.slice(1).get_string_from_utf8())
		RoomWire.Kind.ROOM, RoomWire.Kind.PIECE:
			var last: int = room_state.get("tick", -1)
			if data[0] == RoomWire.Kind.PIECE:
				data = _room_assembly.accept(data, last, RoomWire.Kind.PIECE, RoomWire.Kind.ROOM)
			if not _member or data.size() < RoomWire.HEADER or data.decode_u32(1) <= last:
				return
			var state := RoomWire.state(data, _member)
			if state.is_empty():
				return
			var starting: bool = state.phase == Rules.LIVE and (room_state.get("phase") != Rules.LIVE \
					or state.round_id != room_state.get("round_id"))
			_last_receive = Time.get_ticks_msec()
			room_state = state
			if starting:
				_device_inbox = DeviceWire.new()
				_combat = Combat.new()
				_slot = Rules.player(state, _member).slot
				_team = -1 if state.rules.mode == Rules.FFA else Wire.side(_slot)
				_server_tick = maxi(0, state.start_tick - 1)
				_reset_repairs()
				_assembly = Frame.Assembly.new()
				_new_life(0)
				_meter = Meter.new()
				team_scores.fill(0)
			elif state.phase != Rules.LIVE:
				_slot = -1
				_team = -1
			if _slot >= 0 and state.get("objective", {}).get("sides", false):
				_team = int(bool(state.objective.yellow & (1 << _slot)))
			room_updated.emit(state)
			if starting and _slot >= 0:
				joined.emit(_slot)

func _receive(data: PackedByteArray) -> void:
	if data.is_empty():
		return
	if not _nickname.is_empty():
		if data[0] >= RoomWire.Kind.JOIN:
			_room_packet(data)
			return
		if _slot < 0 or data[0] not in [Wire.Kind.FRAME, Wire.Kind.STATE, Wire.Kind.PART, Wire.Kind.REPAIR, Wire.Kind.GROUND, Wire.Kind.EQUIPPED, Wire.Kind.TRADE, Wire.Kind.MARK, Wire.Kind.DEVICE, Wire.Kind.DEVICE_PART, Wire.Kind.SHOT,
				Wire.Kind.HURT, Wire.Kind.FRAG, Wire.Kind.EVENTS, Wire.Kind.RECEIPT, Wire.Kind.INCOME, Wire.Kind.COMBAT]:
			return
	if data[0] == Wire.Kind.COMBAT:
		_combat.receive(data, _slot, room_state.get("round_id", 0), room_state.get("start_tick", 0), _dispatch)
		return
	if data[0] in [Wire.Kind.DEVICE, Wire.Kind.DEVICE_PART]:
		if _slot >= 0:
			var device := _device_inbox.receive(data)
			if not device.is_empty():
				device_received.emit(device)
		return
	if data[0] == Wire.Kind.MARK:
		if _slot >= 0 and _team >= 0:
			var ping := Ping.unpack(data, _server_tick)
			if not ping.is_empty() and ping.team == _team:
				mark_received.emit(ping.slot, ping.team, ping.kind, ping.at)
		return
	if data[0] == Wire.Kind.GROUND:
		if _slot >= 0 and (_team >= 0 or _member):
			var floor_state := FloorGear.unpack(data)
			if not floor_state.is_empty() and floor_state.tick >= room_state.get("start_tick", 0):
				ground_list.emit(floor_state.items)
		return
	if data[0] == Wire.Kind.EVENTS:
		if _slot >= 0 and (_team >= 0 or _member):
			for event in Wire.events(data):
				_dispatch(event)
		return
	if data[0] == Wire.Kind.REPAIR:
		if _slot >= 0:
			var frame := _repair.accept(data, _server_tick, Wire.Kind.REPAIR)
			if not frame.is_empty():
				_dispatch(frame)
		return
	if data[0] == Wire.Kind.PART:
		if _slot >= 0 and (_team >= 0 or _member):
			var full := _assembly.accept(data, _server_tick)
			if not full.is_empty():
				_dispatch(full)
		return
	_dispatch(data)

func _dispatch(data: PackedByteArray) -> void:
	var limit := Wire.TEAM_SLOTS if _team >= 0 or _member else 2
	match data[0]:
		Wire.Kind.OPTIONS:
			if _slot >= 0 and Wire.supports_packed(data):
				_packed = true
				_frames.clear()
		Wire.Kind.AIM:
			if _slot >= 0 and Wire.supports_aim(data):
				aim_enabled = true
		Wire.Kind.WELCOME:
			if _slot < 0 and data.size() == 2 and data[1] < limit:
				if _team >= 0 and Wire.side(data[1]) != _team:
					_fail("WRONG TEAM")
					return
				_last_receive = Time.get_ticks_msec()
				_slot = data[1]
				joined.emit(_slot)
		Wire.Kind.FULL:
			_fail("TEAM FULL" if _team >= 0 else "ROOM FULL")
		Wire.Kind.VERSION:
			_fail("VERSION MISMATCH")
		Wire.Kind.STATE, Wire.Kind.FRAME:
			if _slot < 0 or data.size() < 5 or data.decode_u32(1) <= _server_tick:
				return
			var party := _member > 0
			var single := party and Rules.single_weapon(room_state.get("rules", {}))
			var group := Rules.group_mask(room_state.get("rules", {})) if party else 0
			if group and Rules.single_primary(room_state.rules):
				group |= Wire.Ballistics.BLADE_MASK
			var roster := Frame.players(data, party, single, group) if data[0] == Wire.Kind.FRAME else Wire.players(data, party, single, group)
			if party and room_state.get("objective", {}).get("sides", false):
				for remote: Dictionary in roster:
					remote.team = int(bool(room_state.objective.yellow & (1 << remote.slot)))
			elif party and _team < 0:
				# FFA uses the same slot width, with no allied side.
				for remote: Dictionary in roster:
					remote.team = -1
			for state: Dictionary in roster:
				if state.slot == _slot and state.team == _team and not state.bot:
					if _team >= 0:
						team_scores[0] = data.decode_u32(data.size() - 8)
						team_scores[1] = data.decode_u32(data.size() - 4)
					_last_receive = Time.get_ticks_msec()
					_server_tick = data.decode_u32(1)
					if _peer:
						_meter.snapshot(_server_tick, _last_receive)
					if state.life != _life:
						_new_life(state.life)
					snapshot.emit(roster)
					_combat.observe(roster, _slot, _dispatch)
					return
		Wire.Kind.SHOT:
			if _slot >= 0 and data.size() > 2 and data[1] < limit:
				var ends := Wire.endpoints(data)
				if not ends.is_empty():
					var start := Wire.vector(data, 3)
					shot.emit(data[1], start, ends[0], data[2])
					volley.emit(data[1], start, ends, data[2], Wire.shot_parity(data))
		Wire.Kind.INCOME:
			if _slot >= 0 and Wire.valid_income(data):
				income.emit(data[1], data[2])
		Wire.Kind.TRADE:
			if _member and _life:
				var terms := preload("res://logic/weapon_trade.gd").read(data, _life)
				if not terms.is_empty():
					trade_received.emit(terms)
		Wire.Kind.EQUIPPED:
			if _slot >= 0 and data.size() == 6 and data.decode_u32(1) == _life and Wire.Ballistics.valid_weapon(data[5]):
				equipped.emit(data[5])
		Wire.Kind.RECEIPT:
			if _slot >= 0 and data.size() == 7 and data.decode_u32(1) == _life \
					and Wire.Ballistics.valid_item(data[5]) and data[6] <= 1:
				receipt.emit(data[5], bool(data[6]))
		Wire.Kind.FRAG:
			if _slot >= 0 and Wire.valid_frag(data, limit) and data.decode_u32(1) >= room_state.get("start_tick", 0):
				elimination.emit(data.decode_u32(1), data[5], data[6] - 1, data[7], data[8])
		Wire.Kind.HURT:
			if _slot >= 0 and Wire.valid_hurt_packet(data, limit):
				var p := Wire.vector(data, 4)
				if p.is_finite() and p.length() < 250:
					var amount := Wire.hurt_amount(data)
					hurt.emit(data[1], data[2], amount, p)
					impact.emit(data[1], data[2], amount, p, data[16] & 3, bool(data[16] & 4),
							(data[16] >> 3) & 3, int(bool(data[16] & Wire.FRIENDLY_HIT)))

func hold(pressed: bool) -> void:
	if _holding == pressed and (not pressed or _server_tick < _hold_tick):
		return
	if send_room_packet(RoomWire.hold(_life, pressed)):
		_hold_tick = _server_tick + 14
		_holding = pressed

func mark(kind: int) -> void:
	if _team >= 0:
		send_match_packet(Ping.request(_life, kind))

func send_trade(data: PackedByteArray) -> bool:
	return send_room_packet(data)

func send_room_packet(data: PackedByteArray) -> bool:
	return _member > 0 and send_match_packet(data)

func send_match_packet(data: PackedByteArray) -> bool:
	if not _peer or _slot < 0 or not _life or data.is_empty() \
			or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	Wire.send(_peer, 1, data)
	_meter.outgoing += data.size()
	_peer.host.flush()
	return true

func take_from_ground(id: int, replacing: int) -> bool:
	if not _peer or _slot < 0 or not _life or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var request := FloorGear.request(_life, id, replacing)
	Wire.send(_peer, 1, request)
	_meter.outgoing += request.size()
	_peer.host.flush()
	return true

func buy_weapon(which: int, replacing := -1) -> bool:
	if not _peer or _slot < 0 or _life == 0 or not Wire.Ballistics.valid_item(which):
		return false
	if _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	var request := Wire.buy(_life, which, replacing)
	_meter.outgoing += request.size()
	Wire.send(_peer, 1, request)
	_peer.host.flush()
	return true

func submit(cmd: Command, body: Runner) -> void:
	if _slot < 0 or _life == 0 or not _peer:
		return
	if _packed and not _window.push(cmd, body, _server_tick, aim_enabled):
		return
	_seq += 1
	_predicted[_seq % PREDICTIONS] = body.position
	_trigger_down = cmd.shoot
	_gun_commands[_seq % PREDICTIONS] = body.weapon | (int(cmd.reload) << 4) | (int(cmd.shoot and not release_required) << 5)
	var packet: PackedByteArray
	if _packed:
		packet = _window.encode(_life, _seq, _ack)
	else:
		_frames.append(Wire.input_frame(cmd, body, _server_tick, aim_enabled))
		if _frames.size() > Wire.MAX_REDUNDANCY:
			_frames.pop_front()
		packet = Wire.inputs(_life, _seq, _frames)
	_meter.outgoing += packet.size()
	Wire.send(_peer, 1, packet, false)
	# Don't wait for the next physics poll to put this input on the wire.
	_peer.host.flush()

# Server ammo, unlocks and balance win. Reapply just the unacknowledged
# trigger/swap/reload commands so the counter does not jump back on Wi-Fi.
func reconcile_gear(body: Runner, state: Dictionary) -> void:
	if _slot < 0 or state.slot != _slot or state.life != _life:
		return
	var before := body.weapon
	body.restore_gear(state)
	if before != body.weapon and _member and state.hp > 0 and (Rules.race_step(room_state.get("rules", {})) \
			or Rules.scenario(room_state.get("rules", {})) == Rules.MIRROR):
		# Old snapshots and pending input belong to a different gun.
		release_required = _trigger_down
		reset_prediction()
		body.ballistics.reset()
	var ack: int = state.ack
	if state.hp > 0 and ack >= _prediction_start - 1 and _seq - ack < PREDICTIONS:
		for seq in range(ack + 1, _seq + 1):
			var cmd := _gun_commands[seq % PREDICTIONS]
			body.replay_equipment(cmd & 15, bool(cmd & 16), bool(cmd & 32))
	if before != body.weapon:
		body.ballistics.end_burst()
	body.ballistics.profile = body.weapon

func reconcile(body: Runner, state: Dictionary) -> void:
	if _slot < 0 or state.slot != _slot or state.life != _life or state.hp <= 0:
		return
	var ack: int = state.ack
	if ack <= _ack or ack > _seq or ack < _prediction_start or _seq - ack >= PREDICTIONS:
		return
	# Compare the same input tick on both machines. Comparing to today's camera
	# would rewind the local player by a round trip on every snapshot.
	var offset: Vector3 = state.position - _predicted[ack % PREDICTIONS]
	_ack = ack
	if offset.length_squared() < 0.0004:
		return
	if offset.length() >= 0.90:
		var old := body.position
		body.position = state.position
		body.velocity = state.velocity
		body.slide_ticks = 0
		body.mantle.cancel()
		offset = body.position - old
	else:
		offset *= 0.38
		body.position += offset
	# A correction also changes our outstanding predictions.
	_meter.correction(offset)
	for seq in range(ack + 1, _seq + 1):
		_predicted[seq % PREDICTIONS] += offset
