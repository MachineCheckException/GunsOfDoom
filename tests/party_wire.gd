extends SceneTree
## Friend invites, permissions and a worst-case 60-person roster. No sockets.
const Packet = preload("res://logic/party_wire.gd")
const Wire = preload("res://logic/net_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const Rules = preload("res://logic/party_rules.gd")
const Room = preload("res://logic/party_match.gd")
var failures := 0

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL room wire ", why)
		failures += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var rules := Rules.defaults()
	var room := Room.new()
	root.add_child(room)
	_check(Rules.valid(rules) and Rules.capacity(rules) == 6, "defaults")
	_check(Packet.nickname(Packet.join("  Дядя  Вася! ")) == "Дядя Вася", "Cyrillic and whitespace")
	_check(Rules.clean("Жёлтый#5\t__ 1234567890") == "Жёлтый5__ 12", "nick sanitizing")
	_check(Packet.nickname(Packet.join("   ")).is_empty(), "invalid name")
	var old := Packet.join("Guest")
	old[6] -= 1
	_check(Packet.nickname(old).is_empty(), "incompatible friends version")
	var st := {"round_id": 88, "phase": Rules.LOBBY}
	for id in Rules.presets():
		var setup := Rules.preset(id)
		var order := Packet.action("config", setup, st)
		_check(Packet.request(order, 88, Rules.LOBBY).get("args") == setup, "card order %d" % id)
		_check(room.admit(1, "Host") == 1, "admit for card")
		_check(room.act(1, "config", setup).is_empty(), "apply card")
		var state := Packet.packets(room.state())[0]
		_check(Packet.state(state, 1).get("rules") == setup, "card snapshot")
		state[34] = 255
		order[13] = 255
		_check(Packet.state(state, 1).is_empty() and Packet.request(order, 88, Rules.LOBBY).is_empty(), "unknown card")
		room.depart(1)
	for args in [{"what": "team", "args": {"team": 1}}, {"what": "ready", "args": {"ready": true}},
			{"what": "start", "args": {}}, {"what": "config", "args": rules}, {"what": "again", "args": {}},
			{"what": "lobby", "args": {}}]:
		var data := Packet.action(args.what, args.args, st)
		_check(Packet.request(data, st.round_id, st.phase) == args, "command " + args.what)
		for j in data.size():
			_check(Packet.request(data.slice(0, j), st.round_id, st.phase).is_empty(), "short command")
		_check(Packet.request(data, st.round_id + 1, st.phase).is_empty(), "stale command")
		_check(Packet.request(data, st.round_id, Rules.RESULTS).is_empty(), "wrong phase")
		data.append(0)
		_check(Packet.request(data, st.round_id, st.phase).is_empty(), "trailing command")
	rules.size = 30
	rules.minutes = 0
	rules.limit = 100
	room.tick = 123456
	_check(room.admit(1, "йцукенгшщзхъ") == 1, "leader")
	_check(room.act(1, "config", rules) == "", "wide configuration")
	for i in range(2, 61):
		_check(room.admit(i, "йцукенгшщзхъ") == i, "seat %d" % i)
	var model := room.state()
	model.players[59].damage = 501234
	model.players[59].assists = 55
	var parts := Packet.packets(model)
	_check(parts.size() > 1, "long roster split")
	var join := Frame.Assembly.new()
	var full := PackedByteArray()
	parts.reverse()
	for part in parts:
		_check(part.size() <= Wire.PACKET_LIMIT, "packet budget")
		_check(join.accept(part, 0).is_empty(), "roster isolated from motion")
		full = join.accept(part, 0, Packet.Kind.PIECE, Packet.Kind.ROOM)
		_check(join.accept(part, 0, Packet.Kind.PIECE, Packet.Kind.ROOM).is_empty(), "duplicate fragment")
	var s := Packet.state(full, 60)
	_check(s.get("rules") == rules and s.get("players", []).size() == 60 and s.get("tick") == room.tick, "reassembled")
	if not s.is_empty():
		_check(s.you == 60 and s.host == 1 and s.players[59].damage == 501234 and s.players[59].assists == 55, "results")
		_check(s.players[1].name != s.players[59].name and s.players[59].name.length() <= 12, "duplicate names")
	for i in full.size():
		_check(Packet.state(full.slice(0, i), 1).is_empty(), "truncated roster")
	if full.size() > 40:
		for field in [[13, 9], [14, 0], [25, 2], [26, 4], [27, 8], [28, 8], [29, 0], [30, 2], [31, 77],
				[32, 0], [33, 99], [34, 252], [35, 252], [36, 61]]:
			var broken := full.duplicate()
			broken[field[0]] = field[1]
			_check(Packet.state(broken, 2).is_empty(), "invalid field %d" % field[0])
		full.append(1)
		_check(Packet.state(full, 2).is_empty(), "trailing roster")
	if not failures:
		print("PASS: room rules, names, stale commands, 60 long names, ordered records and bounded fragments")
	quit(int(failures > 0))
