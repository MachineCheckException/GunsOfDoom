extends "res://tests/royale_targets.gd"
## A real spectator camera with interpolated remote actors. Advance the
## reliable room status ahead of movement to reproduce an elimination race.

func _person(slot: int) -> Dictionary:
	return {"id": 0 if slot == 2 else slot + 1, "slot": slot,
			"name": ["Ветер", "Пепел", "БОТ-03", "Север", "Клык", "Пилот"][slot],
			"ready": slot == 0, "kills": 3 if slot == 0 else 0, "deaths": int(slot in [0,4,5]),
			"assists": 0, "damage": 426 if slot == 0 else 0, "away": slot == 3}

func _remote(slot: int) -> Dictionary:
	return {"slot": slot, "team": -1, "hp": 73 if slot else 0, "life": slot + 5, "bot": slot == 2,
			"weapon": 1, "kills": 0, "position": Zone.LANDINGS[slot][0], "velocity": Vector3.ZERO,
			"yaw": PI if slot == 1 else PI * .5, "pitch": -.06, "crouched": false, "grounded": true}

func _next() -> void:
	if run.mobile:
		var touch := InputEventScreenTouch.new()
		touch.position = run.spectator.button("next").get_center()
		touch.index = 2
		touch.pressed = true
		run._input(touch)
		touch.pressed = false
		run._input(touch)
	else:
		var key := InputEventKey.new()
		key.pressed = true
		key.physical_keycode = KEY_D
		run._input(key)

func _exercise() -> void:
	run.set_physics_process(false)
	run.get_node("DustII").show()
	run.layout.configure(Layout.FULL, false)
	run.runner.world_mask(Layout.mask(Layout.FULL))
	await physics_frame
	run.local_team = -1
	run.life = 5
	run.runner.hp = 0
	run.deaths = 1
	run.arena._member = 1
	var room := run.arena.room_state
	room.merge({"rules": Rules.preset(Rules.ROYALE), "you": 1, "round_id": 1, "tick": START + 61 * Zone.HZ,
			"host": 1, "start_tick": START, "red": 3, "yellow": 0, "seconds": 59, "winner": -1,
			"reason": Rules.NONE, "can_start": false, "hint": "", "players": []}, true)
	room.rules.size = 6
	var obj := Zone.plan(1, 1, START)
	obj.merge({"points": {0: 1, 1: 6, 2: 6, 3: 6, 4: 3, 5: 3}, "out": 49, "title": "Зона 2/3"})
	for slot in 6:
		room.players.append(_person(slot))
		run.peers.append(_remote(slot))
	run.arena._server_tick = room.tick
	_status(Rules.ROYALE, obj)
	Wire.apply(room)
	for slot in range(1, 6):
		run._sync_remote(run.peers[slot])
	run._refresh_camera()
	var view := run.spectator
	view.sync(run, run._eliminated())
	run.callouts.sync()
	run.objective_models.sync(run)
	_check(view.active and view.target == 1 and view._slots == [1, 2], "living humans and bots only")
	_check(view.camera.current and not run.hands.visible, "camera transition")
	_check(not run.callouts.visible and not run.callouts.mini.visible, "no corpse minimap")
	_check(view._round_clock.contains("Живы 3") and view._round_clock.contains("Зона 2/3"), "observer clock")
	_check(not run.avatars[1].visible and run.avatars[2].visible, "no armour in view")
	if view.target < 0:
		return
	await _capture("watch")
	_next()
	_check(view.target == 2 and run.avatars[1].visible and not run.avatars[2].visible, "cycle targets")
	_unchanged_controls()
	room.objective.out |= 1 << 2
	room.objective.points[2] = 4
	room.red = 2
	room.seconds = 48
	Wire.apply(room)
	view.sync(run, run._eliminated())
	_check(view.target == 1 and view._slots.size() == 1 and run.peers[2].hp > 0, "late movement")
	_check(view._round_clock.ends_with("00:48") and not view.button("next").has_area(), "last target")
	run.standings()
	var board := run.party.board
	_check(board.visible and not view.visible, "open table")
	_check(board._my_index == 5 and board._place(5) == 6, "rank by survival over frags")
	_check(board._place(3) == 4 and board._place(4) == 4, "shared storm rank")
	await _capture("live_table")
	run.change_mode(Run.Mode.PLAY)
	_check(view.active and view.target == 1, "resume observation")
	room.objective.out |= 1 << 3
	room.objective.points[3] = 5
	room.objective.marks.clear()
	room.objective.reason = "Остался один боец"
	room.players.remove_at(3)
	room.red = 1
	room.winner = 1
	room.reason = Rules.LIMIT
	room.phase = Rules.RESULTS
	Wire.apply(room)
	run.change_mode(Run.Mode.FRIENDS)
	run.party.show_room(room, false)
	_check(not view.active and not view.camera.current, "return to results")
	_check(board._title().ends_with("Пепел") and board._place(0) == 1, "winner")
	_check(board._my_index == 4 and board._place(board._my_index) == 6, "departed player retains rank")
	await _capture("standings")
	room.winner = -1
	room.objective.out |= 1 << 1
	room.objective.points[2] = 6
	room.objective.reason = "Последние бойцы выбыли вместе"
	room.red = 0
	Wire.apply(room)
	run.party.show_room(room, false)
	_check(board._title() == "Ничья" and board._place(1) == 1, "no invented winner")
	await _capture("draw")
	if not failed:
		print("PASS ROYALE WATCH checks=", checks, " touch=", run.mobile)

func _unchanged_controls() -> void:
	for code in [KEY_G, KEY_R]:
		var key := InputEventKey.new()
		key.pressed = true
		key.physical_keycode = code
		run._input(key)
		_check(run.mode == Run.Mode.PLAY and run.spectator.target == 2 and not run.action.visible,
				"no map, fire, reload or item use")
