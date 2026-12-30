extends SceneTree
## Optional series records and their three bounded command forms.
const Codec = preload("res://logic/series_wire.gd")
const Message = preload("res://logic/party_wire.gd")
const Rules = preload("res://logic/party_rules.gd")
var checks := 0
var failures := 0

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL series wire: ", why)

func _roundtrip(state: Dictionary) -> PackedByteArray:
	var data := Codec.pack(state)
	_check(not data.is_empty() and Codec.unpack(data) == state, "round trip")
	for i in data.size():
		_check(Codec.unpack(data.slice(0, i)).is_empty(), "truncated extension")
	var longer := data.duplicate()
	longer.append(0)
	_check(Codec.unpack(longer).is_empty(), "trailing byte")
	return data

func _reject(data: PackedByteArray, at: int, value: int) -> void:
	var bad := data.duplicate()
	bad[at] = value
	_check(Codec.unpack(bad).is_empty(), "accepted invalid byte %d=%d" % [at, value])

func _packets() -> void:
	_check(Codec.pack({}).is_empty() and Codec.unpack(PackedByteArray()).is_empty(), "empty extension")
	var score := {"played": 5, "red": 2, "yellow": 1, "changed": false, "finished": false, "wins": {1: 0, 60: 3}}
	var ballot := {"seconds": 15, "arenas": [0, 1, 2], "votes": [0, 1, 1], "ballots": {1: 1, 60: 2}}
	var data := _roundtrip({"series": score})
	_reject(data, 0, 0)
	_reject(data, 0, 0x11)
	_reject(data, 0, 13)
	_reject(data, 1, 0)
	_reject(data, 5, 0x40)
	_reject(data, 6, 61)
	_reject(data, 7, 0)
	_reject(data, 8, 193)
	score.changed = true
	_roundtrip({"series": score})
	score.changed = false
	score.finished = true
	_roundtrip({"series": score})
	data = _roundtrip({"poll": ballot})
	for pair: Array in [[0, 6], [1, 0], [1, 16], [2, 255], [3, 0], [5, 61], [6, 193], [7, 1]]:
		_reject(data, pair[0], pair[1])
	for value: Variant in [0, 16, -5, false, 1.5, "10"]:
		var bad := ballot.duplicate()
		bad.seconds = value
		_check(Codec.pack({"poll": bad}).is_empty(), "invalid remaining time")
	for row: Dictionary in [{"wins": {1: 4}}, {"wins": {-1: 1}}, {"wins": {"1": 1}}, {"changed": 0},
			{"red": 4}, {"played": -1}, {"played": 1}, {"wins": {7: true}}]:
		var broken := score.duplicate()
		broken.merge(row, true)
		_check(Codec.pack({"series": broken}).is_empty(), "invalid score")
	for row: Dictionary in [{"arenas": [1, 1, 1]}, {"arenas": [0, 1, 240]}, {"votes": [0, 2, 0]},
			{"ballots": {1: 4}}, {"ballots": {61: 1}}, {"ballots": {"1": 2}}]:
		var broken := ballot.duplicate()
		broken.merge(row, true)
		_check(Codec.pack({"poll": broken}).is_empty(), "invalid ballot")
	ballot.votes = [20, 20, 20]
	for i in range(60, 0, -1):
		score.wins[i] = i % 4
		ballot.ballots[i] = i % 3
	data = _roundtrip({"series": score, "poll": ballot})
	_check(data.size() == Codec.MAX_BYTES, "extension budget")
	_check(Codec.pack(Codec.unpack(data)) == data, "stable order")

func _commands() -> void:
	var state := {"round_id": 29, "phase": Rules.RESULTS}
	for order: Dictionary in [{"what": "poll", "args": {}}, {"what": "vote", "args": {"arena": 1}},
			{"what": "series", "args": {"keep": true}}, {"what": "series", "args": {"keep": false}}]:
		var data := Message.action(order.what, order.args, state)
		_check(Message.request(data, 29, Rules.RESULTS) == order, "action round trip")
		_check(Message.request(data, 28, Rules.RESULTS).is_empty(), "previous round")
		_check(Message.request(data, 29, Rules.LOBBY).is_empty(), "previous phase")
		for i in data.size():
			_check(Message.request(data.slice(0, i), 29, Rules.RESULTS).is_empty(), "short command")
		var bad := data.duplicate()
		bad.append(0)
		_check(Message.request(bad, 29, Rules.RESULTS).is_empty(), "long command")
		if order.what != "poll":
			data[7] = 255
			_check(Message.request(data, 29, Rules.RESULTS).is_empty(), "bad command value")
	for item: Array in [["vote", {"arena": false}], ["vote", {"arena": -1}], ["vote", {"arena": 256}],
			["poll", {"who": 1}], ["series", {"keep": 1}], ["series", {"keep": true, "who": 1}]]:
		_check(Message.action(item[0], item[1], state).is_empty(), "invalid action")

func _initialize() -> void:
	_packets()
	_commands()
	if not failures:
		print("PASS ", checks, " series extension and command checks, max bytes ", Codec.MAX_BYTES)
	quit(int(failures > 0))
