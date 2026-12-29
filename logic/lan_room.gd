extends Node
## A short Dusk Relay LAN handshake, only while joining a match. Phones
## send the broadcast and receive a unicast answer, so Android needn't
## listen for multicast in the background. Gameplay stays on its ENet port.
signal found(host: String, port: int)
const Wire = preload("res://logic/net_wire.gd")
const PORT := 31821
const BROADCAST := "255.255.255.255"
const REQUEST := 1
const RESPONSE := 2
const SIZE := 12
const WAIT := 0.68
const RETRY := 0.22
var _udp: PacketPeerUDP
var _room_port := 0
var _nonce := 0
var _remaining := 0.0
var _next := 0.0
var _fallback := ""
var _fallback_port := 0
var destination := BROADCAST
var destination_port := PORT

func _ready() -> void:
	set_process(_udp != null)

func _exit_tree() -> void:
	stop()

func stop() -> void:
	set_process(false)
	if _udp:
		_udp.close()
		_udp = null
	_room_port = 0

func advertise(port: int, address: String, discovery_port := PORT) -> Error:
	stop()
	_udp = PacketPeerUDP.new()
	# Limited broadcasts have a broadcast destination. Restrict a test
	# or loopback-only server to loopback even when a LAN is connected.
	var bind_to := address if address.begins_with("127.") else "0.0.0.0"
	var error := _udp.bind(discovery_port, bind_to)
	if error != OK:
		stop()
		return error
	_room_port = port
	_next = 0.0
	set_process(true)
	return OK

func locate(host: String, port: int) -> void:
	stop()
	_fallback = host
	_fallback_port = port
	_nonce = randi()
	_remaining = WAIT
	_next = 0.0
	_udp = PacketPeerUDP.new()
	if _udp.bind(0, "0.0.0.0") != OK:
		_finish(host, port)
		return
	_udp.set_broadcast_enabled(true)
	set_process(true)

func _finish(host: String, port: int) -> void:
	stop()
	found.emit(host, port)

func _packet(kind: int, nonce: int) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(SIZE)
	data.encode_u32(0, Wire.MAGIC)
	data[4] = Wire.REVISION
	data[5] = kind
	data.encode_u32(6, nonce)
	data.encode_u16(10, _room_port)
	return data

func _process(delta: float) -> void:
	if not _udp:
		return
	_next -= delta
	if _room_port:
		if _next > 0.0:
			return
		_next = 0.075
	elif _next <= 0.0:
		_next = RETRY
		if _udp.set_dest_address(destination, destination_port) != OK or _udp.put_packet(_packet(REQUEST, _nonce)) != OK:
			_finish(_fallback, _fallback_port)
			return
	for i in mini(_udp.get_available_packet_count(), 16):
		var data := _udp.get_packet()
		if data.size() != SIZE or data.decode_u32(0) != Wire.MAGIC or data[4] != Wire.REVISION:
			continue
		var sender := _udp.get_packet_ip()
		var source_port := _udp.get_packet_port()
		var nonce := data.decode_u32(6)
		var game_port := data.decode_u16(10)
		if _room_port:
			if data[5] == REQUEST and game_port == 0 and _udp.set_dest_address(sender, source_port) == OK:
				_udp.put_packet(_packet(RESPONSE, nonce))
		elif data[5] == RESPONSE and source_port == destination_port and nonce == _nonce and game_port > 0:
			_finish(sender, game_port)
			return
	if not _room_port:
		_remaining -= delta
		if _remaining <= 0.0:
			_finish(_fallback, _fallback_port)
