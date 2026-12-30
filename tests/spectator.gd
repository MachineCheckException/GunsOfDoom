extends "res://tests/party_client.gd"
## Capture a real team round, then freeze only the listener so stale room
## records and lifetime changes can be tested independently of the snapshots.
const Watch = preload("res://logic/spectator.gd")
const Wire = preload("res://logic/net_wire.gd")

func _state(slot: int) -> Dictionary:
	for row: Dictionary in a.peers:
		if row.slot == slot:
			return row
	return {}

func _swipe(offset: Vector2, canceled := false) -> void:
	var begin := InputEventScreenTouch.new()
	begin.index = 4
	begin.position = Vector2(193, 111)
	begin.pressed = true
	a._input(begin)
	var move := InputEventScreenDrag.new()
	move.index = 4
	move.position = begin.position + offset
	a._input(move)
	var other := InputEventScreenTouch.new()
	other.index = 3
	other.position = move.position
	a._input(other)
	begin.pressed = false
	begin.position = move.position
	begin.canceled = canceled
	a._input(begin)

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	c = _client()
	await _wait(5)
	await _enter(a, "Пламя")
	await _enter(b, "Стриж")
	await _enter(c, "ЩЩЩЩЩЩЩЩЩЩЩЩ")
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _lobby(a, "primary")
	await _wait(227)
	var room := server.party
	var watch: Watch = a.spectator
	_check(a.online and a.team_mode and a.peers.size() == 6 and a.local_slot == 0, "team round")
	watch.sync(a, true)
	_check(not watch.active and a.runner.camera.current, "alive")
	var player := room.fighters[a.arena._peer.get_unique_id()]
	room._die(player, null)
	await _wait(7)
	_check(not watch.active and a.runner.hp <= 0, "ordinary respawn stays in first person")
	a.arena.set_physics_process(false)
	var pos := a.runner.position
	watch.sync(a, true)
	_check(watch.active and watch.visible and watch.camera.current, "observer entered")
	_check(watch._slots == [1, 2] and watch.target == 1, "allow only two allies")
	if failed:
		return
	await _wait(3)
	var ally := a.avatars[1]
	var eyes := ally.global_position + Vector3.UP * Run.Runner.EYE
	_check(not ally.visible and a.avatars[2].visible and watch._name == "ЩЩЩЩЩЩЩЩЩЩЩЩ", "first person and name")
	_check(watch.camera.global_position.is_equal_approx(eyes) and a.runner.position == pos, "remote eyes, independent runner")
	await _capture("ally")
	_tap(a, watch.button("next"))
	_check(watch.target == 2 and ally.visible and not a.avatars[2].visible, "switch with button")
	await _capture("switched")
	_swipe(Vector2(50, 0), true)
	_swipe(Vector2(32, 0))
	_swipe(Vector2(40, 63))
	_check(watch.target == 2, "canceled, short and vertical swipes")
	_swipe(Vector2(52, 4))
	_check(watch.target == 1, "horizontal swipe")
	_swipe(Vector2(-48, 0))
	_check(watch.target == 2, "swipe back")
	for i in 5:
		_key(a, KEY_RIGHT)
		_check(watch.target in [1, 2], "cannot cycle into opposing side")
	_check(watch.target == 1, "keyboard next")
	_key(a, KEY_LEFT)
	_check(watch.target == 2, "keyboard previous")
	for key in [KEY_G, KEY_B, KEY_1, KEY_R]:
		_key(a, key)
	_check(a.mode == Run.Mode.PLAY and a._pending.switch_to == 0, "block game and map input")
	if a.mobile:
		_tap(a, Rect2(a.touch.fire - Vector2.ONE, Vector2(2, 2)))
		_check(not a.touch._trigger, "fire control disabled")
	else:
		var mouse := InputEventMouseMotion.new()
		mouse.screen_relative = Vector2(90, 15)
		a._input(mouse)
		_check(a._pending.look.is_zero_approx(), "no free look")
	_tap(a, watch.button("board"))
	_check(a.mode == Run.Mode.STANDINGS and not watch.visible, "board accessible")
	a.navigate_back()
	watch.sync(a, true)
	_tap(a, watch.button("pause"))
	_check(a.mode == Run.Mode.PAUSE and not watch.visible, "pause accessible")
	a.navigate_back()
	watch.sync(a, true)
	var guest := Rules.by_slot(a.arena.room_state, 1)
	guest.away = true
	watch.sync(a, true)
	_check(watch.target == 2 and not watch.button("next").has_area(), "missing player cannot be watched")
	guest.away = false
	var other := _state(2)
	other.life += 1
	watch.sync(a, true)
	_check(watch.target == 1, "actor with stale lifetime")
	other.life -= 1
	var old := _state(1)
	old.hp = 0
	watch.sync(a, true)
	_check(watch.target == 2, "target eliminated")
	other.hp = 0
	var enemy := _state(Wire.TEAM_SIZE)
	enemy.team = a.local_team
	a.avatars[enemy.slot].team = a.local_team
	watch.sync(a, true)
	_check(watch.active and watch.target == -1 and watch.camera.current and watch.camera.cull_mask == 0, "enemy slot cannot spoof side")
	_check(a.avatars[2].visible and watch._slots.is_empty(), "no allies hides all camera content")
	await _capture("no_allies")
	other.hp = 94
	a.arena.room_state.you = 0
	watch.sync(a, true)
	_check(watch.target == -1, "invalid local identity fails closed")
	a.arena.room_state.you = a.arena._member
	watch.sync(a, true)
	_check(watch.target == 2 and watch.camera.cull_mask != 0, "valid room restored")
	a.runner.hp = 100
	watch.sync(a, true)
	_check(not watch.active and a.runner.camera.current and a.avatars[2].visible, "respawn releases actor and camera")
	a.runner.hp = 0
	# FFA peers have no assigned side. Only living players in the current room
	# are eligible; a stale team packet must not widen the target list.
	a.local_team = -1
	a.arena.room_state.rules.mode = Rules.FFA
	_state(a.local_slot).team = -1
	enemy.team = -1
	a.avatars[enemy.slot].team = -1
	other.team = -1
	a.avatars[other.slot].team = -1
	watch.sync(a, true)
	_check(watch.target == other.slot and watch._slots.size() == 1, "FFA living opponent, no stale team slots")
	a.arena.room_state.phase = Rules.RESULTS
	watch.sync(a, true)
	_check(not watch.active and watch.target == -1 and a.runner.camera.current, "end releases lens")
	# Return to the live authority. Play a whole elimination cycle on a
	# published card without injecting any viewer state or camera events.
	a.local_team = 0
	a.arena.room_state = room.state()
	a.arena.room_state.you = a.arena._member
	a.arena.set_physics_process(true)
	room.scores[0] = room.rules.limit
	await _wait(24)
	await _board(a, "lobby")
	await _card(a, Rules.CHAMBER)
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _lobby(a, "primary")
	await _wait(227)
	_check(a.online and not a.team_mode and room.fighters.size() == 3, "one bullet, three humans")
	if failed:
		return
	player = room.fighters[a.arena._peer.get_unique_id()]
	for i in Rules.LIVES - 1:
		room._die(player, null)
		await _wait(10)
		_check(not watch.active and a.runner.hp == 0 and a.deaths == i + 1, "spectating too soon")
		await _wait(174)
		_check(not watch.active and a.runner.hp == 100, "normal respawn")
	_key(a, KEY_G)
	_check(a.mode == Run.Mode.MAP, "alive map")
	room._die(player, null)
	await _wait(12)
	_check(a.mode == Run.Mode.PLAY and watch.active and watch._slots.size() == 2, "third life closes map and starts camera")
	if failed:
		return
	_tap(a, watch.button("next"))
	var chosen := watch.target
	await _capture("ffa")
	_tap(a, watch.button("pause"))
	await _wait()
	_check(watch.active and not watch.visible and watch.camera.current and watch.camera.cull_mask == 0, "pause world closed")
	a.navigate_back()
	_check(watch.visible and watch.target == chosen, "pause preserves choice")
	_key(a, KEY_TAB)
	_check(a.mode == Run.Mode.STANDINGS and not watch.visible, "live scoreboard")
	_key(a, KEY_TAB)
	_check(watch.active and watch.visible and watch.target == chosen, "board preserves choice")
	var victim := b if chosen == b.local_slot else c
	room._die(room.fighters[victim.arena._peer.get_unique_id()], null)
	await _wait()
	_check(watch._slots.size() == 1 and watch.target != chosen and watch.target >= 0, "live switch when current target dies")
	await _capture("last_alive")
	await _wait(175)
	_check(watch._slots.size() == 2 and a.runner.hp == 0 and watch.active, "spectator persists beyond respawn timer")
	victim.leave_match()
	await _wait()
	_check(not watch.active and a._title_camera.current and a.avatars.is_empty() and a.party.board.is_visible_in_tree(), "real conclusion")
	a.leave_match()
	if b.friends:
		b.leave_match()
	if c.friends:
		c.leave_match()
	await _wait()
	_check(not watch.active and a._title_camera.current and a.avatars.is_empty(), "leave")
	if not failed:
		print("PASS spectator, allied eyes, enemy exclusion, live three-life elimination, touch=", a.mobile)
	quit(int(failed))
