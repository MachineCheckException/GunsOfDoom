extends SceneTree
## Exercises the actual HTTP and ENet boundaries. Launched by test_broker.py.
const Packet = preload("res://logic/party_wire.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")

class Phone:
	var peer := ENetMultiplayerPeer.new()
	var member := 0
	var denied := false
	var quick := false
	var room := {}
	var ping := 0

	func connected() -> bool:
		return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

	func poll() -> void:
		if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			return
		peer.poll()
		while connected() and peer.get_available_packet_count() > 0:
			var data := peer.get_packet()
			match data[0]:
				Packet.Kind.ADMIT:
					member = data[1]
				Packet.Kind.ROOM:
					room = Packet.state(data, member)
				Wire.Kind.WELCOME:
					quick = true
				65:
					denied = true
		if connected() and member and Time.get_ticks_msec() >= ping:
			Wire.send(peer, 1, Wire.packet(Packet.Kind.PING, 1))
			ping = Time.get_ticks_msec() + 500

	func command(action: String, args := {}) -> void:
		Wire.send(peer, 1, Packet.action(action, args, room))

	func leave() -> void:
		Wire.send(peer, 1, Wire.packet(Wire.Kind.LEAVE, 1))
		peer.host.flush()

var _phones: Array[Phone] = []
var _api: String
var _failed := false

func _initialize() -> void:
	_api = "http://127.0.0.1:" + OS.get_environment("DUSK_TEST_HTTP_PORT")
	_run.call_deferred()

func _process(_delta: float) -> bool:
	for phone in _phones:
		phone.poll()
	return false

func _check(success: bool, label: String) -> void:
	if not success:
		printerr("ROOMS FAIL ", label)
		_failed = true
		quit(1)

func _until(done: Callable, label: String) -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			_check(false, label)
			return
		await process_frame

func _http(path: String, body: Dictionary, expected: int, reason := "") -> Dictionary:
	var request := HTTPRequest.new()
	root.add_child(request)
	request.timeout = 12.0
	var method := HTTPClient.METHOD_GET if path == "/healthz" else HTTPClient.METHOD_POST
	var payload := "" if method == HTTPClient.METHOD_GET else JSON.stringify(body)
	_check(request.request(_api + path, ["Content-Type: application/json"], method, payload) == OK, "HTTP")
	var reply: Array = await request.request_completed
	request.queue_free()
	_check(reply[0] == HTTPRequest.RESULT_SUCCESS and reply[1] == expected, "%s expected %d got %d" % [path, expected, reply[1]])
	var data: Dictionary = JSON.parse_string(reply[3].get_string_from_utf8())
	_check(data.get("error", "") == reason, "%s %s" % [path, reason])
	return data

func _dial(endpoint: Dictionary, payload: PackedByteArray) -> Phone:
	var phone := Phone.new()
	_phones.append(phone)
	_check(endpoint.host == "127.0.0.1", "loopback only")
	_check(phone.peer.create_client("127.0.0.1", int(endpoint.port)) == OK, "ENet")
	await _until(phone.connected, "connect")
	Wire.send(phone.peer, 1, payload)
	return phone

func _join(ticket: String, nick: String) -> PackedByteArray:
	var data := Packet.join(nick)
	return data.slice(0, 1) + ticket.hex_decode() + data.slice(1)

func _accept(endpoint: Dictionary, nick: String) -> Phone:
	var phone := await _dial(endpoint, _join(endpoint.ticket, nick))
	await _until(func(): return not phone.room.is_empty(), "roster " + nick)
	return phone

func _deny(endpoint: Dictionary, ticket: String) -> void:
	var phone := await _dial(endpoint, _join(ticket, "Visitor"))
	await _until(func(): return phone.denied, "ticket rejection")
	_check(phone.member == 0 and not phone.quick, "unauthorized admission")
	phone.peer.close()

func _run() -> void:
	var a := await _http("/v1/rooms", {}, 201)
	var b := await _http("/v1/rooms", {}, 201)
	_check(a.code != b.code and a.port != b.port, "isolation")
	await _http("/v1/rooms", {}, 429, "limit")
	await _http("/v1/join", {"code": a.code}, 409, "starting")
	await _deny(b, a.ticket)
	await _deny(a, "")
	var first := await _accept(a, "Alpha")
	await _deny(a, a.ticket)
	var second := await _accept(b, "Bravo")
	var stale := await _http("/v1/join", {"code": b.code}, 200)
	var expires := Time.get_ticks_msec() + int(stale.ttl) * 1000 + 100
	for mode in [-1, 0]:
		var quick := await _dial(b, Wire.hello(mode))
		await create_timer(0.25).timeout
		_check(not quick.quick and not quick.member, "quick match disabled")
		quick.peer.close()
	first.command("config", Rules.preset(Rules.LONG_DUEL))
	second.command("config", Rules.preset(Rules.LONG_DUEL))
	await _until(func(): return first.room.rules.size == 1 and second.room.rules.size == 1, "duel rules")
	var code: String = a.code.to_lower()
	var invite := await _http("/v1/join", {"code": code.left(3) + "- " + code.right(3)}, 200)
	var guest := await _accept(invite, "Charlie")
	await _until(func(): return first.room.players.size() == 2, "pair")
	_check(second.room.players.size() == 1 and second.room.players[0].name == "Bravo", "other roster")
	_check(first.room.host == first.member and guest.room.host == first.member, "owner")
	await _http("/v1/join", {"code": a.code}, 409, "full")
	var other := await _accept(await _http("/v1/join", {"code": b.code}, 200), "Echo")
	guest.command("ready", {"ready": true})
	other.command("ready", {"ready": true})
	await _until(func(): return first.room.can_start and second.room.can_start, "guests ready")
	first.command("start")
	second.command("start")
	await _until(func(): return guest.room.phase == Rules.LIVE and other.room.phase == Rules.LIVE, "parallel matches")
	await _http("/v1/join", {"code": a.code}, 409, "busy")
	var health := await _http("/healthz", {}, 200)
	_check(health.rooms == 2 and health.players == 4 and health.matches == 2, "aggregate health")
	var public := JSON.stringify(health)
	for secret in [a.code, b.code, invite.ticket, "Alpha", "Bravo", "Charlie", "Echo"]:
		_check(not public.contains(secret), "privacy")
	first.leave()
	await _until(func(): return guest.room.host == guest.member and guest.room.phase == Rules.RESULTS, "host succession")
	guest.command("lobby")
	await _until(func(): return guest.room.phase == Rules.LOBBY, "back to lobby")
	var old := await _http("/v1/join", {"code": a.code}, 200)
	guest.leave()
	await create_timer(1.3).timeout
	await _http("/v1/join", {"code": a.code}, 404, "closed")
	var next := await _http("/v1/rooms", {}, 201)
	_check(next.port == old.port, "recycled UDP port")
	await _deny(next, old.ticket)
	var third := await _accept(next, "Delta")
	_check(second.connected() and second.room.players.size() == 2 and second.room.phase == Rules.LIVE, "parallel match survives")
	other.leave()
	await _until(func(): return second.room.phase == Rules.RESULTS, "second score")
	second.command("lobby")
	await _until(func(): return second.room.phase == Rules.LOBBY, "second lobby")
	if Time.get_ticks_msec() < expires:
		await create_timer((expires - Time.get_ticks_msec()) * 0.001).timeout
	await _deny(b, stale.ticket)
	third.leave()
	second.leave()
	await create_timer(1.3).timeout
	health = await _http("/healthz", {}, 200)
	_check(health.rooms == 0 and health.players == 0 and health.empty >= 3, "cleanup")
	for phone in _phones:
		phone.peer.close()
	if not _failed:
		print("ROOMS PASS HTTP + ENet + isolation + lifecycle")
		quit()
