extends "res://tests/objective_targets.gd"
## Render the three public goals through the real HUD, projector and action
## controls. The movement and wire round-trip are covered by test_mission.py.
const Mission = preload("res://logic/mission_match.gd")
const Deck = Mission.Deck

func _show(stage: int, amount := 0, frozen := false) -> void:
	var state := run.arena.room_state
	state.red = stage + 1
	_status(Rules.MISSION, {"stage": stage, "title": Mission.TITLE[stage], "detail": Mission.DETAILS[stage],
			"marks": [[Deck.FUSE], Deck.SWITCHES, [Deck.PAD]][stage], "progress": amount,
			"total": Mission.SYNC, "frozen": 3 if frozen else 0})
	run._nearby()
	run.hud.queue_redraw()
	run.touch.queue_redraw()

func _here(at: Vector3, yaw := 0.0) -> void:
	run.runner.position = at
	run.runner.yaw = yaw
	run.runner.pitch = -.1
	run._refresh_camera()

func _use(pressed: bool) -> void:
	if run.mobile:
		var e := InputEventScreenTouch.new()
		e.index = 3
		e.position = run.action.button.get_center()
		e.pressed = pressed
		_check(run.action.handle(e), "touch hold")
	else:
		var e := InputEventKey.new()
		e.physical_keycode = KEY_E
		e.pressed = pressed
		_check(run.action.handle(e), "keyboard hold")

func _directions(a: Vector3, b: Vector3) -> void:
	var route := run.callouts.targets.route
	var path := route.find(run.world, Layout.SPILLWAY, a, b)
	_check(path.size() >= 2, "missing directions from %s to %s" % [a, b])
	for i in range(1, path.size()):
		_check(route._walk(run.world, path[i - 1], path[i]), "arrow through wall")

func _results() -> void:
	var board := run.party.board
	var state := {"you": 1, "host": 1, "round_id": 1, "tick": 100, "start_tick": 80,
			"phase": Rules.RESULTS, "rules": Rules.preset(Rules.MISSION), "seconds": 0, "red": 3, "yellow": 2,
			"winner": 0, "reason": Rules.LIMIT, "players": [], "hint": "", "can_start": false,
			"objective": {"points": {0: 3, 1: 2}, "stage": 2, "reason": "Второй контур включён. Оба вышли"}}
	for i in 2:
		state.players.append({"id": i + 1, "name": ["Лис", "Волчок"][i], "slot": i, "left": false,
				"ready": i == 0, "kills": 2, "deaths": i, "damage": 242, "assists": 1, "objective": 3 - i})
	for winner in [0, 1, -1]:
		state.winner = winner
		run.party.show_room(state, false)
		_check(board._title() == ["Отряд вышел", "Отряд потерян", "Задание отменено"][winner],
				"shared outcomes")
		_check(not board._teams and board._played_arena == Deck.TITLE, "shared table")
		if winner == 0:
			await _capture("results")

func _exercise() -> void:
	run.layout.configure(Layout.SPILLWAY, true)
	run.runner.world_mask(Layout.mask(Layout.SPILLWAY))
	run.runner.equip_fixed(1, true)
	_here(Deck.START[0])
	await physics_frame
	var state := run.arena.room_state
	state.rules = Rules.preset(Rules.MISSION)
	state.players.resize(2)
	state.yellow = 3
	var targets := run.callouts.targets
	var mini := run.callouts.mini
	_show(0)
	_check(not run.shop_enabled() and not run.action.visible, "unexpected shopping or manual fuse")
	_check(targets.rows.size() == 1 and targets.rows[0].at == Deck.FUSE, "fuse")
	_check(mini.frame.pins.size() == 1 and run.layout.spillway._cell.visible, "beacon")
	_check(mini.frame.hint == "Предохранитель", "missing full name")
	_directions(Deck.START[0], Deck.FUSE)
	await _capture("inlet")
	run.change_mode(Run.Mode.MAP)
	await _capture("objective")
	run.change_mode(Run.Mode.PLAY)
	_here(Vector3(-10.2, 0, -5.8), -1.42)
	_show(0)
	await _capture("fuse")
	for i in 2:
		run.local_slot = i
		var point: Vector3 = Deck.SWITCHES[i]
		_directions(Deck.FUSE, point)
		_directions(point, Deck.PAD)
		_directions(Deck.CHECKPOINT[i], Deck.PAD)
		_here(point + Vector3.BACK * (1 if i == 0 else -1), -PI / 2 if not i else PI / 2)
		_show(1)
		_check(targets.rows.size() == 2 and targets.rows[0].at == point, "split assignments")
		_check(mini.frame.pins.size() == 2 and not run.layout.spillway._cell.visible, "shared pickup")
		_check(run.action.visible and run.action.kind == &"objective" and run.action.item == 200 + i,
				"button at a console")
		_use(true)
		_show(1)
		_check(run.action.held and run.action.detail.contains("Ждём"), "waiting for partner")
		_show(1, Mission.SYNC / 2)
		_check(run.action.progress == .5 and targets.rows[0].progress == .5, "shared progress")
		await _capture("panel%d" % (i + 1))
		_use(false)
		_show(1, 0, true)
		_check(not run.action.visible and not run.action.held, "pause blocks control")
		_here(point + Vector3.RIGHT * 2)
		_show(1)
		_check(not run.action.visible, "out of reach")
	_here(Vector3(15, 0, 2.8))
	_show(2)
	_check(targets.rows.size() == 1 and targets.rows[0].at == Deck.PAD, "extraction")
	_check(run.layout.spillway.paints["core"].get_shader_parameter("online"), "checkpoint power")
	await _capture("evacuation")
	run.change_mode(Run.Mode.MAP)
	await _capture("exit_map")
	state.phase = Rules.RESULTS
	run.change_mode(Run.Mode.FRIENDS)
	_check(targets.rows.is_empty() and not mini.visible, "clear guidance")
	await _results()
