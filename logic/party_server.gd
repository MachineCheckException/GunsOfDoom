extends "res://logic/party_match.gd"
## ENet-facing room adapter. Only connected members have a heartbeat.
## One reliable roster per change (or per game second) serves every phone.
const Packet = preload("res://logic/party_wire.gd")
var _channel: ENetMultiplayerPeer
var _last_seen: Dictionary[int, int] = {}
var _dirty := false
signal rejected(peer: int)
const REVIEW_MS := 30000
var allow_review := false
var approval := false
var waiting: Dictionary[int, Dictionary] = {}
var _request_id := 0
var _random := Crypto.new()

func bind_transport(peer: ENetMultiplayerPeer) -> void:
	_channel = peer
	changed.connect(_mark_dirty)
	device_packet.connect(_private_packet)
	private_hint.connect(func(id: int, text: String): _private_packet(id, Packet.notice(text)))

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
	elif members.size() >= Rules.capacity(rules) or waiting.size() >= Packet.MAX_REQUESTS:
		reason = Packet.ErrorCode.FULL
	elif allow_review and approval and not members.is_empty():
		_request_id = _request_id % 65535 + 1
		waiting[id] = {"id": _request_id, "name": nick, "deadline": Time.get_ticks_msec() + REVIEW_MS}
		Wire.send(_channel, id, Wire.packet(Packet.Kind.WAIT, 1))
		_dirty = true
		return true
	elif admit(id, nick) == 0:
		reason = Packet.ErrorCode.FULL
	if reason:
		Wire.send(_channel, id, Wire.packet(reason, 1))
		return false
	_admitted(id)
	return true

func cancel_review(id: int) -> void:
	if waiting.erase(id):
		_dirty = true

func _resolve(id: int, allow: bool, error := Packet.ErrorCode.DENIED) -> void:
	var application := waiting[id]
	cancel_review(id)
	if allow and phase == Rules.LOBBY and not members.is_empty():
		if admit(id, application.name):
			_admitted(id)
			return
		error = Packet.ErrorCode.FULL
	Wire.send(_channel, id, Wire.packet(error, 1))
	rejected.emit(id)

func _review(id: int, command: Dictionary) -> String:
	if not allow_review or phase != Rules.LOBBY or not members.has(id) or members[id].id != host:
		return "Только ведущий в лобби"
	if command.what == "approval":
		approval = command.args.enabled
		if not approval:
			for peer: int in waiting.keys():
				_resolve(peer, true)
		changed.emit()
		return ""
	for peer in waiting:
		if waiting[peer].id == command.args.id:
			_resolve(peer, command.args.allow)
			return ""
	return "Заявка уже закрыта"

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
		Wire.Kind.DEVICE:
			if phase == Rules.LIVE and devices and fighters.has(id):
				devices.accept(fighters[id], data)
		Packet.Kind.HOLD:
			var f: Fighter = fighters.get(id)
			if phase == Rules.LIVE and variant and f and data.size() == 6 and f.life == data.decode_u32(1) \
					and data[5] < 2 and f.body.hp > 0 and not f.eliminated:
				variant.remote_press(f, bool(data[5]))
		Packet.Kind.ACTION:
			var command := Packet.request(data, round_id, phase)
			if not command.is_empty():
				var message := _review(id, command) if command.what in ["approval", "answer"] else act(id, command.what, command.args)
				if not message.is_empty():
					Wire.send(_channel, id, Packet.notice(message))
		Wire.Kind.BATCH:
			if phase == Rules.LIVE and fighters.has(id):
				_inputs(fighters[id], data)
				_last_seen[id] = Time.get_ticks_msec()
		Wire.Kind.TRADE:
			if not trade.request(self, id, data, _private_packet) and data.size() in [10, 13]:
				Wire.send(_channel, id, Packet.notice("Условия обмена изменились"))
		Wire.Kind.BUY:
			if phase == Rules.LIVE and fighters.has(id) and data.size() in [6, 7] and Ballistics.valid_item(data[5]):
				Wire.send(_channel, id, Wire.receipt(data, buy(fighters[id], data)))

func check_timeouts(cutoff: int, expired: Array[int]) -> void:
	var now := Time.get_ticks_msec()
	expire_reservations(now)
	if not waiting.is_empty():
		for peer: int in waiting.keys():
			if now >= waiting[peer].deadline or members.is_empty() or phase != Rules.LOBBY:
				_resolve(peer, false, Packet.ErrorCode.BUSY if phase != Rules.LOBBY else Packet.ErrorCode.DENIED)
	for id in _last_seen:
		if _last_seen[id] < cutoff:
			expired.append(id)

func _private_packet(peer: int, data: PackedByteArray) -> void:
	if peer > 0 and members.has(peer):
		Wire.send(_channel, peer, data)

func publish() -> void:
	if not trade.pending.is_empty() and tick % 7 == 0:
		trade.expire(self, _private_packet)
	if not _dirty:
		if devices:
			devices.sync()
		return
	_dirty = false
	if members.is_empty():
		return
	var current := state()
	current.approval = approval
	var distinct: bool = variant and variant.separate_views and phase == Rules.LIVE
	var packets := {}
	for id: int in members:
		if id <= 0:
			continue
		var team: int = fighters[id].team if distinct and fighters.has(id) else -1
		if not packets.has(team):
			if team >= 0:
				current.objective = variant.for_side(team)
			elif distinct:
				current.objective = variant.summary()
			packets[team] = Packet.packets(current)
		for data: PackedByteArray in packets[team]:
			Wire.send(_channel, id, data)
	if devices:
		devices.sync()
	if allow_review and phase == Rules.LOBBY:
		for id in members:
			if id > 0 and members[id].id == host:
				Wire.send(_channel, id, Packet.request_list(waiting))
				break
