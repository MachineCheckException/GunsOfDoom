extends SceneTree
## The very first GROUND packet must follow LIVE on the same reliable
## channel. Exercise even and odd starts with a real local ENet socket.
const Server = preload("res://logic/arena_server.gd")
const Client = preload("res://logic/arena_link.gd")
const Rules = Client.Rules
const HOST := "127.0.0.1"
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL FLOOR ORDER ", why)

func _wait(predicate: Callable, label: String) -> void:
	for i in 210:
		await physics_frame
		if predicate.call():
			return
	_check(false, label)

func _open(server: Server) -> int:
	for i in 8:
		var slot := PacketPeerUDP.new()
		if slot.bind(0, HOST) != OK:
			continue
		var port := slot.get_local_port()
		slot.close()
		if port > 1024 and port not in [31819, 31820, 31821] and server.listen(HOST, port) == OK:
			return port
	return 0

func _case(parity: int) -> void:
	var server := Server.new()
	var room := server.party
	var client := Client.new()
	var sent := []
	var received := []
	# Before the normal transport callback, place one item. There will be no
	# subsequent pickup or drop to disguise a lost first inventory.
	room.snapshot_ready.connect(func(tick: int, players: Array, _scores):
		if sent.is_empty():
			var pos: Vector3 = players[0].body.position
			sent.append(room.ground.place(1, 17, pos + Vector3.UP * .13, tick)))
	client.ground_list.connect(func(items: Dictionary):
		_check(client._slot >= 0 and client.room_state.get("phase") == Rules.LIVE, "missing slot")
		received.append(items))
	client.lost.connect(func(problem): _check(false, problem))
	root.add_child(server)
	root.add_child(client)
	var port := _open(server)
	_check(port > 0 and client.join_friends(HOST, port, "Тестер") == OK, "join")
	await _wait(func(): return client._member and client.room_state.get("phase") == Rules.LOBBY, "lobby")
	var rules := Rules.defaults()
	rules.size = 1
	rules.single_primary = true
	_check(client.room_action("config", rules), "config")
	await _wait(func(): return client.room_state.get("rules") == rules, "rules")
	_check(client.room_action("start"), "start")
	await _wait(func(): return room.phase == Rules.COUNTDOWN, "countdown")
	# Keep a fixed test window, choosing only the parity of the real launch.
	room.start_tick = room.tick + 8 + ((parity - room.tick) & 1)
	for i in 26:
		await physics_frame
	_check(room.start_tick % 2 == parity and room.phase == Rules.LIVE, "launch parity")
	_check(sent.size() == 1 and sent[0] > 0 and received.size() == 1, "initial inventory parity %d" % parity)
	if not received.is_empty():
		_check(received[0].get(sent[0], {}).get("rounds") == 17, "wrong supply")
	var identity := client.return_packet()
	client.leave(false)
	await _wait(func(): return not room.reservations.is_empty(), "reservation")
	received.clear()
	_check(client.resume_friends(HOST, port, "Тестер", identity) == OK, "resume")
	await _wait(func(): return client._slot >= 0, "restored")
	for i in 15:
		await physics_frame
	_check(received.size() == 1 and received[0].has(sent[0]), "on return")
	room.ground.items.clear()
	room.ground.revision += 1
	for i in 15:
		await physics_frame
	_check(received.size() == 2 and received[1].is_empty(), "empty inventory")
	client.leave()
	await _wait(func(): return room.members.is_empty(), "cleanup")
	client.queue_free()
	server.queue_free()
	await process_frame

func _run() -> void:
	for i in 2:
		await _case(i)
	if not failures:
		print("PASS FLOOR ORDER checks=",checks," starts=2 returns=2")
	quit(1 if failures else 0)
