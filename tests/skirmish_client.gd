extends "res://tests/party_client.gd"
## Use normal input packets, server collision and the actual public results
## page. Stage two positions and a one-kill lead, never the replay itself.
const Review = preload("res://logic/skirmish_view.gd")

func _stage(client: Run, z: float, yaw: float) -> Server.Fighter:
	client.set_physics_process(false)
	var fighter := server.party.fighters[client.arena._peer.get_unique_id()]
	fighter.body.reset(Vector3(36.5, 0.005, z))
	fighter.body.yaw = yaw
	fighter.body.pitch = -0.06
	return fighter

func _scrub(view: Review, ratio: float) -> void:
	var box := view.button("bar")
	var down: InputEvent = InputEventScreenTouch.new() if a.mobile else InputEventMouseButton.new()
	if not a.mobile:
		down.button_index = MOUSE_BUTTON_LEFT
	down.position = box.get_center()
	down.pressed = true
	a._input(down)
	var move: InputEvent = InputEventScreenDrag.new() if a.mobile else InputEventMouseMotion.new()
	move.position = box.get_center() + Vector2.RIGHT * (ratio - 0.5) * box.size.x
	a._input(move)
	down.position = move.position
	down.pressed = false
	a._input(down)

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a, "Пламя")
	await _enter(b, "Стриж")
	await _lobby(a, "mode")
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(227)
	var room := server.party
	_check(a.online and b.online and not a.team_mode and room.fighters.size() == 2, "live FFA")
	var killer := _stage(a, -25, -PI * 0.5)
	var victim := _stage(b, -35, PI * 0.5)
	killer.kills = room.rules.limit - 1
	var panel := a.party.board.moments
	var other := b.party.board.moments
	_check(panel.replay.available(a.arena.room_state).is_empty(), "no live review")
	# Let the last queued inputs drain before steering the runners directly.
	await _wait()
	killer.body.yaw = -PI * 0.5
	killer.body.pitch = -0.06
	victim.body.yaw = PI * 0.5
	victim.body.pitch = -0.06
	var walk := Run.Command.new()
	var stand := Run.Command.new()
	for i in 145:
		await physics_frame
		walk.move.x = 1 if i in range(40, 65) else 0
		a.arena.submit(walk, killer.body)
		b.arena.submit(stand, victim.body)
	var fire := Run.Command.new()
	fire.shoot = true
	for i in 220:
		await physics_frame
		if room.phase != Rules.LIVE:
			break
		a.arena.submit(fire, killer.body)
		b.arena.submit(stand, victim.body)
	await _wait(16)
	_check(a.arena.room_state.phase == Rules.RESULTS and room.phase == Rules.RESULTS, "server-confirmed lethal shot")
	if failed:
		return
	await _board(a, "moments")
	await _board(b, "moments")
	_check(panel.button("replay").has_area() and other.button("replay").has_area(), "both perspectives")
	if failed:
		return
	_check(panel._clip.local == 0 and other._clip.local == 1, "personal colors")
	_check(panel._clip.shots.size() >= 6 and panel._clip.shots[0].tick == panel._clip.end, "volleys and authoritative final tick")
	await _capture("summary")
	_tap(a, panel.button("replay"))
	var view := panel.viewer
	_check(view.visible and view.is_processing(), "automatic playback")
	await _wait(36)
	_tap(a, view.button("play"))
	var stopped := view._tick
	await _wait(8)
	_check(stopped > view._clip.start and view._tick == stopped and not view.is_processing(), "pause")
	_scrub(view, 0.63)
	var expected := lerpf(view._clip.start, view._clip.end, 0.63)
	_check(absf(view._tick - expected) < 0.1 and not view.is_processing(), "seek")
	await _capture("map")
	_key(a, KEY_LEFT)
	_check(view._tick < expected, "keyboard step")
	_tap(a, view.button("speed"))
	_check(view._speed == 0.5, "slow motion")
	_tap(a, view.button("restart"))
	_check(view.is_processing() and view._tick == view._clip.start, "restart")
	_scrub(view, 0.95)
	_key(a, KEY_SPACE)
	await _wait(46)
	_check(not view.is_processing() and view._tick == view._clip.end, "play to impact")
	await _capture("impact")
	a.navigate_back()
	_check(panel.visible and not view.visible, "Android back from replay")
	_key(a, KEY_P)
	_check(view.visible and view.is_processing(), "keyboard replay")
	_key(a, KEY_ESCAPE)
	_check(panel.visible and not view.visible, "close on escape")
	_tap(b, other.button("replay"))
	_check(other.viewer.is_processing(), "guest can review")
	a.navigate_back()
	b.navigate_back()
	b.navigate_back()
	await _board(b, "again")
	_key(a, KEY_H)
	_key(a, KEY_P)
	_check(view.visible, "reopen while waiting")
	a.navigate_back()
	a.navigate_back()
	await _board(a, "again")
	_check(panel.replay._clip.is_empty() and other.replay._clip.is_empty(), "countdown clears both clips")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS replay through live shots, two clients, controls, rematch, touch=", a.mobile)
	quit(int(failed))
