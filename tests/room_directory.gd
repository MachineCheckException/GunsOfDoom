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
	if not failed:
		print("PASS: ", checks, " private endpoint, ticket, identity, port and reply checks")
	quit(int(failed))
