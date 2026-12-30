extends "res://logic/party_match.gd"
## ENet-facing room adapter. Only connected members have a heartbeat.
## One reliable roster per change (or per game second) serves every phone.
const Packet = preload("res://logic/party_wire.gd")
var _channel: ENetMultiplayerPeer
var _last_seen: Dictionary[int, int] = {}
var _dirty := false
var _random := Crypto.new()

func bind_transport(peer: ENetMultiplayerPeer) -> void:
	_channel = peer
	changed.connect(_mark_dirty)

func _mark_dirty() -> void:
	_dirty = true

func connect_member(id: int, data: PackedByteArray) -> bool:
	var nick := Packet.nickname(data)
	var reason := 0
	if nick.is_empty():
		reason = Packet.ErrorCode.VERSION if data.size() < 7 or data[5] != Wire.REVISION \
				or data[6] != Packet.VERSION else Packet.ErrorCode.BAD_NAME
	elif phase != Rules.LOBBY:
		reason = Packet.ErrorCode.BUSY
	elif admit(id, nick) == 0:
		reason = Packet.ErrorCode.FULL
	if reason:
		Wire.send(_channel, id, Wire.packet(reason, 1))
		return false
	_admitted(id)
	return true

func _admitted(id: int) -> void:
	_last_seen[id] = Time.get_ticks_msec()
	print("FRIENDS JOIN member=", members[id].id, " humans=", members.size())
	Wire.tune(_channel.get_peer(id))
	var reply := Wire.packet(Packet.Kind.ADMIT, 2)
	reply[1] = members[id].id
	# Private per-connection confirmation. Never include it in the roster.
	var proof := _random.generate_random_bytes(Packet.PROOF_BYTES)
	members[id].proof = proof
	reply.append_array(proof)
	Wire.send(_channel, id, reply)
	_dirty = true

func resume_member(id: int, data: PackedByteArray) -> int:
	# Return the previous key to the transport so an old connection cannot
	# control the restored body if the mobile network changed before timeout.
	if data.size() != 7 + Packet.PROOF_BYTES or data[0] != Packet.Kind.RESUME or data[1] != Packet.VERSION \
			or data.decode_u32(3) != round_id or members.has(id) or id <= 0:
		return 0
	var now := Time.get_ticks_msec()
	var old := 0
	for key in members:
		var member := members[key]
		if member.id == data[2] and member.get("proof", PackedByteArray()) == data.slice(7):
			old = key
			break
	if old < 0:
		if not reclaim(old, id, now):
			return 0
	elif old > 0:
		_last_seen.erase(old)
		_move_connection(old, id)
		members[id].ready = members[id].id == host
		disconnected_member.emit("rejoin")
		changed.emit()
	else:
		return 0
	_admitted(id)
	return old

func disconnect_member(id: int, deliberate := true) -> void:
	_last_seen.erase(id)
	if not members.has(id):
		return
	if deliberate:
		depart(id)
		disconnected_member.emit("leave")
	else:
		suspend(id, Time.get_ticks_msec())

func receive(id: int, data: PackedByteArray) -> void:
	# Player identity is the ENet sender, never a field from a phone.
	match data[0]:
		Packet.Kind.PING:
			if data.size() == 1:
				_last_seen[id] = Time.get_ticks_msec()
				Wire.send(_channel, id, data)
		Packet.Kind.ACTION:
			var command := Packet.request(data, round_id, phase)
			if not command.is_empty():
				var message := act(id, command.what, command.args)
				if not message.is_empty():
					Wire.send(_channel, id, Packet.notice(message))
		Wire.Kind.BATCH:
			if phase == Rules.LIVE and fighters.has(id):
				_inputs(fighters[id], data)
				_last_seen[id] = Time.get_ticks_msec()
		Wire.Kind.BUY:
			if phase == Rules.LIVE and fighters.has(id) and data.size() == 6 and Ballistics.valid_item(data[5]):
				Wire.send(_channel, id, Wire.receipt(data, buy(fighters[id], data)))

func check_timeouts(cutoff: int, expired: Array[int]) -> void:
	expire_reservations(Time.get_ticks_msec())
	for id in _last_seen:
		if _last_seen[id] < cutoff:
			expired.append(id)

func publish() -> void:
	if not _dirty:
		return
	_dirty = false
	if members.is_empty():
		return
	for data in Packet.packets(state()):
		for id: int in members:
			if id > 0:
				Wire.send(_channel, id, data)
