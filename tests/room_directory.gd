extends SceneTree
const Directory = preload("res://logic/room_directory.gd")
const Packet = preload("res://logic/party_wire.gd")
var checks := 0
var failed := false

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL directory ", why)

func _initialize() -> void:
	var model := {"code": "VAP234", "host": "127.0.0.1", "port": 32194, "ticket": "ad".repeat(16), "ttl": 30}
	var payload := JSON.stringify(model).to_utf8_buffer()
	var endpoint := Directory.parse(201, payload, "")
	check(endpoint.port == 32194 and endpoint.ticket.size() == 16, "create")
	check(Directory.parse(200, payload, model.code) == endpoint, "join")
	check(Directory.parse(200, payload, "VAP235").is_empty(), "another room")
	check(Directory.parse(302, payload, "").is_empty(), "redirect")
	for field in model:
		var edited := model.duplicate()
		edited.erase(field)
		check(Directory.parse(201, JSON.stringify(edited).to_utf8_buffer(), "").is_empty(), "missing " + field)
	for pair in [["port", 3], ["port", 31820], ["port", 31821], ["port", 64000.5], ["port", 65536], ["port", "31990"],
			["ttl", -3], ["host", "host"], ["host", "0.0.0.0"], ["code", "a00000"], ["code", false], ["ticket", "g".repeat(32)], ["ticket", "a".repeat(30)]]:
		var bad := model.duplicate()
		bad[pair[0]] = pair[1]
		check(Directory.parse(201, JSON.stringify(bad).to_utf8_buffer(), "").is_empty(), "reject " + str(pair[0]))
	check(Directory.parse(404, '{"error":"closed"}'.to_utf8_buffer(), "VAP234").get("error") == "closed", "known error")
	check(Directory.parse(503, '{"error":"unknown"}'.to_utf8_buffer(), "VAP234").is_empty(), "no reflected text")
	check(Packet.invitation("Кит", endpoint.ticket).slice(1, 17) == endpoint.ticket, "binary ticket")
	check(Packet.invitation("Кит", PackedByteArray()).is_empty(), "no empty ticket")
	var waiting := {}
	for i in Packet.MAX_REQUESTS:
		waiting[128 + i] = {"id": 1500 + i, "name": "Участник" + str(i), "deadline": 1234556677}
	var request_list := Packet.request_list(waiting)
	var public_rows := Packet.requests(request_list)
	check(public_rows.size() == Packet.MAX_REQUESTS and public_rows[0].size() == 2, "bounded private request list")
	check(request_list.size() <= Packet.Wire.PACKET_LIMIT, "single queue packet")
	check(Packet.requests(request_list.slice(0, -1)).is_empty(), "bad request size")
	var state := {"round_id": 25, "phase": Packet.Rules.LOBBY}
	for args in [{"id": 61111, "allow": true}, {"id": 42, "allow": false}]:
		var data := Packet.action("answer", args, state)
		check(Packet.request(data, 25, 0).args == args and Packet.request(data, 24, 0).is_empty(), "request response")
		data[9] = 2
		check(Packet.request(data, 25, 0).is_empty(), "boolean response")
	if not failed:
		print("PASS: ", checks, " private endpoint, ticket, identity, port and reply checks")
	quit(int(failed))
