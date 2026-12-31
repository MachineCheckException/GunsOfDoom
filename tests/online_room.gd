extends "res://tests/party_client.gd"
## With a temporary room directory and real, separate Godot game workers.
const Directory = preload("res://logic/room_directory.gd")
# Only this test script directs the production form to the local game workers.
class LocalDirectory extends Directory:
	func open(endpoint: String, code: String) -> void:
		if endpoint != "https://dusk.game.techtiraz.com":
			refused.emit("unavailable")
			return
		super.open("http://127.0.0.1:" + OS.get_environment("DUSK_TEST_HTTP_PORT"), code)

func _until(done: Callable, label: String) -> void:
	var deadline := Time.get_ticks_msec() + 9800
	while not done.call() and Time.get_ticks_msec() < deadline and not failed:
		await physics_frame
	_check(done.call(), label)

func _form(client: Run, name: String) -> void:
	_tap(client, client.front.button("play"))
	_tap(client, client.front.button("friends"))
	var gate := client.party.gate
	_check(gate._remote and not gate.button("server").has_area(), "fixed room directory")
	gate.input.text = name

func _request(client: Run, code: String) -> void:
	var gate := client.party.gate
	gate.code_input.text = code
	_tap(client, gate.button("create" if code.is_empty() else "join"))
	_check(client.connecting and gate._waiting and not client._lobby.is_processing(), "HTTP not LAN")

func _run() -> void:
	var spare := _space()
	spare.add_child(server)
	spare.add_child(finder)
	var port := OS.get_environment("DUSK_TEST_HTTP_PORT").to_int()
	if not port:
		printerr("FAIL use python3 server/rooms/test_broker.py --game")
		quit(1)
		return
	ProjectSettings.set_setting("dusk/rooms/endpoint", "https://obsolete.example.org")
	a = _client(true, LocalDirectory.new())
	b = _client(false, LocalDirectory.new())
	c = _client(false, LocalDirectory.new())
	await _wait(5)
	_form(a, "Омега")
	_request(a, "")
	await _until(func(): return a.party.lobby.is_visible_in_tree(), "create")
	if failed:
		return
	var code := a.invite
	_check(code.length() == 6 and a.party.lobby.button("copy").has_area() and a.arena._member == 1, "code and owner")
	_form(b, "Бета")
	var wrong := "AAAAAA" if code != "AAAAAA" else "BBBBBB"
	_request(b, wrong)
	await _until(func(): return not b.connecting, "closed room")
	var gate := b.party.gate
	_check(gate._remote and gate.input.text == "Бета" and gate.code_input.text == wrong and not gate._message.is_empty(), "edit failed code")
	await _lobby(a, "requests")
	await _lobby(a, "approval")
	await _until(func(): return a.arena.room_state.approval, "approval enabled")
	_request(b, code)
	await _until(func(): return b.arena.review_pending and a.party.lobby._requests.size() == 1, "awaiting host")
	_check(a.arena.room_state.players.size() == 1 and not b.arena._member, "waiting guest has no seat")
	await _lobby(a, "deny0")
	await _until(func(): return not b.connecting, "refusal")
	_check(gate._remote and gate.input.text == "Бета" and gate.code_input.text == code and "отклонил" in gate._message, "denied guest can edit")
	_request(b, code)
	await _until(func(): return b.arena.review_pending and a.party.lobby._requests.size() == 1, "fresh invitation")
	await _lobby(a, "allow0")
	await _lobby(a, "back")
	await _until(func(): return b.party.lobby.is_visible_in_tree() and a.arena.room_state.players.size() == 2, "join")
	_check(b.invite == code and b.arena._member != a.arena._member and b.party.lobby._requests.is_empty(), "same room")
	b.arena.room_action("approval", {"enabled": false})
	await _wait(8)
	_check(a.arena.room_state.approval, "guest cannot disable review")
	_form(c, "Гамма")
	_request(c, "")
	await _until(func(): return c.party.lobby.is_visible_in_tree(), "separate room")
	_check(c.invite != code and c.arena.room_state.players.size() == 1 and c._room_port != a._room_port, "isolated processes")
	await _lobby(a, "presets")
	await _lobby(a, "choice1")
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _until(func(): return a.online and b.online, "play")
	_check(a.peers.size() == 2 and a.layout.arena == Run.Layout.LONG, "Long through directory")
	var old := b.arena._peer.get_unique_id()
	var port_before := b._room_port
	var life_before := b.life
	b.arena._fail("SERVER TIMED OUT")
	await _until(func(): return b.online and b.arena._peer.get_unique_id() != old, "resume on allocated port")
	_check(b.life == life_before and b._room_port == port_before and b.invite == code, "recovery retained endpoint")
	a.leave_match()
	await _until(func(): return b.party.board.visible, "result after host departure")
	await _board(b, "lobby")
	_check(b.party.lobby.visible and b.party.lobby.button("copy").has_area(), "code survives host transfer")
	b.leave_match()
	c.leave_match()
	await _wait()
	_check(a.invite.is_empty() and not b._remote_room and b.server_port == PORT, "LAN defaults preserved")
	_tap(a, a.front.button("friends"))
	a.party.gate.input.text = "Отмена"
	_request(a, code)
	a.navigate_back()
	await _wait(25)
	_check(not a.friends and not a.directory.request and not a.arena._peer, "cancel ignores late reply")
	if not failed:
		print("PASS: game UI and live directory, room isolation, private ENet match, resume, host transfer and cancellation")
	quit(int(failed))
