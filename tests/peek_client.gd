extends "res://tests/party_client.gd"
## Mirror one controlled corner in three independent worlds. Send only
## regular client input, using the aim button and a short movement drag.
const START := Vector3(0, 60, 0)

func _solid(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.position = at
	wall.add_child(shape)
	parent.add_child(wall)

func _hold(held: bool) -> void:
	if a.mobile:
		if held:
			_tap(a, Rect2(a.touch.aim_button - Vector2.ONE, Vector2(2, 2)))
		var finger := InputEventScreenTouch.new()
		finger.index = 4
		finger.position = a.touch.stick_home + Vector2.RIGHT * 13
		finger.pressed = held
		a._input(finger)
		return
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mouse.pressed = held
	a._input(mouse)
	for code in [KEY_ALT, KEY_D]:
		var k := InputEventKey.new()
		k.physical_keycode = code
		k.keycode = code
		k.pressed = held
		Input.parse_input_event(k)
	Input.flush_buffered_events()

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "listen")
	a = _client(true)
	b = _client()
	await _wait(4)
	await _enter(a, "Окно")
	await _card(a, Rules.LONG_DUEL)
	await _enter(b, "Угол")
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(237)
	var room := server.party
	var f := room.fighters[a.arena._peer.get_unique_id()]
	var g := room.fighters[b.arena._peer.get_unique_id()]
	for parent: Node3D in [a, b, room]:
		_solid(parent, START + Vector3.DOWN * 0.5, Vector3(20, 1, 20))
		_solid(parent, START + Vector3(0.9, 1.05, -0.9), Vector3(.16, 2.1, 2))
	room._start_life(f, 0, START, 0)
	room._start_life(g, 1, START + Vector3(5, 0, 0.24), PI)
	await _wait(26)
	_check(f.body.position.distance_to(START) < 0.02 and a.runner.position.distance_to(START) < 0.02, "matched spawn")
	_check(a.options.values.peek == 0, "opt-in")
	a.options.change(a, "peek", 1)
	_hold(true)
	await _wait(31)
	var remote: Run.Operator = b.avatars[f.slot]
	print("Peeking ", f.body.peek.level, "/", a.runner.peek.level, "/", remote._remote.peek,
			" at ", f.body.position, " aim ", a.runner.aim_blend)
	_check(a.runner.peek.level == 3 and f.body.peek.level == 3, "authoritative and predicted lean")
	_check(a.runner.position.distance_to(START) < 0.015 and f.body.position.distance_to(START) < 0.015, "stationary")
	_check(a.runner.camera.global_position.distance_to(f.body.shot_origin()) < 0.008, "eyes agree")
	_check(remote.peek_shift().distance_to(f.body.peek_shift()) < 0.008, "observer agrees")
	_hold(false)
	await _wait(19)
	_check(not f.body.peek.level and not a.runner.peek.level and remote.peek_shift().is_zero_approx(), "release clears")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS side peek, two connected clients and host, touch=", a.mobile)
	quit(int(failed))
