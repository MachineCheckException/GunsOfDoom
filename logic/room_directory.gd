extends Node
## A short HTTP exchange selects one ENet endpoint. Never forward a room
## code, nickname or seat confirmation to a different URL after a redirect.
const Access = preload("res://logic/room_access.gd")
const ENDPOINT := "https://dusk.game.techtiraz.com"
signal allocated(code: String, host: String, port: int, ticket: PackedByteArray)
signal refused(reason: String)
var request: HTTPRequest
var _wanted := ""

func cancel() -> void:
	if request:
		request.cancel_request()
		request.queue_free()
		request = null
	_wanted = ""

func open(endpoint: String, code: String) -> void:
	cancel()
	var base := Access.endpoint(endpoint)
	if base.is_empty():
		refused.emit("unavailable")
		return
	_wanted = Access.code(code)
	if not code.is_empty() and _wanted.is_empty():
		refused.emit("invalid_code")
		return
	request = HTTPRequest.new()
	request.timeout = 12.0
	request.max_redirects = 0
	request.body_size_limit = 2048
	add_child(request)
	request.request_completed.connect(_complete.bind(request), CONNECT_ONE_SHOT)
	var url := base + ("/v1/rooms" if code.is_empty() else "/v1/join")
	var body := "{}" if code.is_empty() else JSON.stringify({"code": _wanted})
	var err := request.request(url, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, body)
	if err != OK:
		cancel()
		refused.emit("unavailable")

static func parse(status: int, payload: PackedByteArray, wanted: String) -> Dictionary:
	var json := JSON.new()
	if payload.is_empty() or payload.size() > 2048 or json.parse(payload.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	if status != (201 if wanted.is_empty() else 200):
		var error = data.get("error")
		if error is String and Access.ERRORS.has(error):
			return {"error": error}
		return {}
	for field in ["code", "host", "ticket"]:
		if not data.get(field) is String:
			return {}
	if Access.code(data.code) != data.code or data.code.is_empty() or (not wanted.is_empty() and data.code != wanted):
		return {}
	if not data.host.is_valid_ip_address() or ":" in data.host or data.host == "0.0.0.0":
		return {}
	for field in ["port", "ttl"]:
		if typeof(data.get(field)) not in [TYPE_FLOAT, TYPE_INT] or data[field] < 1 or data[field] > 65535 or data[field] != floorf(data[field]):
			return {}
	if data.port < 1024 or int(data.port) in [31820, 31821] or data.ticket.length() != 32:
		return {}
	for character in data.ticket:
		if character not in "0123456789abcdef":
			return {}
	return {"code": data.code, "host": data.host, "port": int(data.port), "ticket": data.ticket.hex_decode()}

func _complete(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray, source: HTTPRequest) -> void:
	if source != request:
		return
	var parsed := parse(status, body, _wanted) if result == HTTPRequest.RESULT_SUCCESS else {}
	request.queue_free()
	request = null
	_wanted = ""
	if not parsed.has("ticket"):
		refused.emit(parsed.get("error", "unavailable"))
		return
	allocated.emit(parsed.code, parsed.host, parsed.port, parsed.ticket)
