extends SceneTree
## Private ENet endpoint. The normal server entry also starts LAN discovery
## and accepts quick matches, neither of which belong on an allocated port.

class InvitedParty extends "res://logic/party_server.gd":
	const TICKET_BYTES := 16
	const BAD_TICKET := 65
	var directory: String
	var closed := false

	func connect_member(id: int, data: PackedByteArray) -> bool:
		if closed or data.size() < 8 + TICKET_BYTES or data.size() > 7 + Packet.MAX_NICK_BYTES + TICKET_BYTES \
				or not _consume(data.slice(1, 1 + TICKET_BYTES).hex_encode()):
			Wire.send(_channel, id, Wire.packet(BAD_TICKET, 1))
			return false
		var join := data.slice(TICKET_BYTES)
		join[0] = Packet.Kind.JOIN
		return super.connect_member(id, join)

	func _consume(ticket: String) -> bool:
		# Only the broker can create these files. Each match has its own directory.
		var path := directory.path_join(ticket)
		var file := FileAccess.open(path, FileAccess.READ)
		if not file:
			return false
		var deadline := file.get_as_text().to_int()
		file.close()
		return DirAccess.remove_absolute(path) == OK and Time.get_unix_time_from_system() * 1000 < deadline

class PrivateServer extends "res://logic/arena_server.gd":
	func _join(id: int, _data: PackedByteArray) -> void:
		_drop(id)

var _party: InvitedParty
var _leased := false
var _last_report := ""
var _heartbeat := 0

func _initialize() -> void:
	_start.call_deferred()

func _start() -> void:
	var directory := OS.get_environment("DUSK_ROOM_DIR")
	var address := OS.get_environment("DUSK_ROOM_BIND")
	var port := OS.get_environment("DUSK_ROOM_PORT").to_int()
	if not directory.is_absolute_path() or not FileAccess.file_exists(directory.path_join("lease")) \
			or not address.is_valid_ip_address() or port < 1024 or port > 65535 or port in [31820, 31821]:
		quit(2)
		return
	var stage := Node3D.new()
	stage.name = "DustRun"
	root.add_child(stage)
	_party = InvitedParty.new()
	_party.directory = directory
	_party.allow_review = true
	var arena := PrivateServer.new()
	arena.party.free()
	arena.party = _party
	arena.name = "Arena"
	stage.add_child(arena)
	if arena.listen(address, port) != OK:
		quit(1)
		return
	_party.changed.connect(_report)
	if _party.has_signal("disconnected_member"):
		_party.connect("disconnected_member", _record)
	_report()

func _record(reason: String) -> void:
	if reason in ["leave", "timeout", "lost", "rejoin"]:
		print("EVENT ", reason)

func _report() -> void:
	var count := _party.members.size()
	if count > 0:
		_leased = true
	elif _leased:
		# An unused invitation must never become the host of the next party.
		_party.closed = true
	var status := "ROOM %d %d %d" % [count, _party.Rules.capacity(_party.rules), _party.phase]
	if status != _last_report:
		print(status)
		_last_report = status

func _process(_delta: float) -> bool:
	if _party and Time.get_ticks_msec() >= _heartbeat:
		_heartbeat = Time.get_ticks_msec() + 1000
		# Also exit after an ungraceful broker shutdown.
		var modified := FileAccess.get_modified_time(_party.directory.path_join("lease"))
		if Time.get_unix_time_from_system() - modified > 10:
			return true
		print("PULSE")
	return false
