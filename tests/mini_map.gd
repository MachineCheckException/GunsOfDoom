extends "res://tests/team_signals.gd"
## Verify the exact data passed to the renderer, including transitions where
## room metadata arrives before the next movement packet.
const Mini = preload("res://logic/mini_map.gd")
const Layout = preload("res://logic/arena_layout.gd")

func _kind(frame: Dictionary, kind: int) -> int:
	var count := 0
	for pin: Vector3 in frame.pins:
		count += int(pin.z == kind)
	return count

func _projection(mini: Mini) -> void:
	for arena in range(Layout.FULL, Layout.LAB + 1):
		run.layout.configure(arena, true)
		run.runner.position = Vector3(-9.92, 0, -26.91) if not Layout.original(arena) else Vector3(3.43, 0, -2.91)
		mini.update_plan()
		var crop: Rect2 = mini.frame.crop
		var dimension: Vector2 = mini.frame.plan.get_size()
		var uv := run.layout.map_uv(run.runner.position)
		var offset := ((uv * dimension - crop.get_center()) / crop.size * Mini.WINDOW).abs()
		_check(offset.x < 0.51 and offset.y < 0.51, "projection arena %d" % arena)
		_check(mini.frame.plan == (run.layout.overview if Layout.original(arena) else Mini.PLAN), "correct plan")
	run.layout.configure(Layout.FULL, false)
	run.runner.position = run.spawn.position
	run._refresh_camera()

func _privacy_map(mini: Mini) -> void:
	var here := run.runner.position
	run.peers.append({"slot": 1, "team": 0, "position": here + Vector3(5, 0, -3), "hp": 1, "bot": false})
	run.peers.append({"slot": 2, "team": 0, "position": here + Vector3(-7, 0, 3), "hp": 40, "bot": true})
	run.peers.append({"slot": 3, "team": 0, "position": here + Vector3(8, 0, 1), "hp": 0, "bot": false})
	run.peers.append({"slot": 30, "team": 1, "position": here + Vector3(0, 0, -5), "hp": 100, "bot": false})
	for peer: Dictionary in run.peers:
		peer.kills = 0
	mini.update_plan()
	_check(_kind(mini.frame, Mini.ALLY) == 1 and _kind(mini.frame, Mini.BOT) == 1, "living teammates")
	var previous := mini.frame.duplicate(true)
	run.peers[3].position.x += 8
	mini.update_plan()
	_check(previous == mini.frame, "hidden opponent movement")
	run.runner.yaw += PI * 0.25
	mini.update_plan()
	_check(previous.yaw != mini.frame.yaw and mini.frame.crop == previous.crop, "north-up with rotating heading")
	run.arena.room_state.objective = {"sides": true, "yellow": 1 << 1}
	run.callouts.sync()
	_check(_kind(mini.frame, Mini.ALLY) == 0 and _kind(mini.frame, Mini.BOT) == 1, "side switch blocks stale peer")
	run.arena.room_state.rules = Rules.preset(Rules.SURVIVAL)
	var patient: Vector3 = run.peers[0].position
	var gate := here + Vector3(4, 0, -9)
	run.arena.room_state.objective = {"wounded": 1 << 1, "marks": [patient, gate]}
	run.callouts.sync()
	_check(run.callouts.objectives() == PackedVector3Array([gate]), "patient not duplicated as gate")
	_check(mini.wounded() == PackedVector3Array([patient]), "friendly patient")
	_check(_kind(mini.frame, Mini.WOUND) == 1 and mini.frame.hint.begins_with("Ранен"), "medical cross and distance")
	await _capture("aid")
	run.change_mode(Run.Mode.MAP)
	_check(not mini.visible, "expanded map replaces thumbnail")
	await _capture("map")
	run.change_mode(Run.Mode.PLAY)
	run.arena.room_state.objective = {"wounded": 1 << 30}
	run.callouts.sync()
	_check(mini.wounded().is_empty(), "never reveal opposing wounded")
	run.local_team = -1
	run.arena.room_state.rules = Rules.preset(Rules.HUNT)
	run.arena.room_state.objective = {"star": 30, "marks": [gate], "until": 210}
	run.callouts.sync()
	_check(_kind(mini.frame, Marks.Kind.ENEMY) == 1 and mini.frame.pins.size() == 1, "only the public sighting")
	previous = mini.frame.duplicate(true)
	run.peers[3].position.x += 10
	mini.update_plan()
	_check(previous == mini.frame, "leader position remains static")
	await _capture("hunt")
	run.arena._server_tick = 210
	mini.update_plan()
	_check(mini.frame.pins.is_empty(), "leader timeout")

func _mobile_plan(mini: Mini) -> void:
	var pad = run.touch
	var layout = pad.touch_layout
	layout.toggle("map")
	pad.sync_controls()
	mini.update_plan()
	_check(not mini.visible, "hidden with control")
	layout.toggle("map")
	var saved: Vector2 = layout.points.map
	var next: Vector2 = layout._nearest_free("map", Vector2(130, 110))
	layout.move("map", next)
	pad.sync_controls()
	mini.update_plan()
	_check(mini.visible and next != saved and mini.frame.origin == pad.map.position, "follows editor")
	await _capture("moved")
	_finger_map(pad.map.get_center())
	_check(run.mode == Run.Mode.MAP and not mini.visible, "tap still opens map")

func _finger_map(at: Vector2) -> void:
	var tap := InputEventScreenTouch.new()
	tap.index = 4
	tap.position = at
	tap.pressed = true
	run._input(tap)
	tap.pressed = false
	run._input(tap)

func _drive() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	await physics_frame
	var mini := run.callouts.mini
	_check(mini.visible and mini.frame.pins.is_empty(), "solo map")
	_projection(mini)
	_room()
	await _privacy_map(mini)
	if run.mobile:
		await _mobile_plan(mini)
	run.free()
	if not failed:
		print("PASS mini map: ", checks, " checks, 10 arenas, side changes, wounds, public sighting, touch=", "--touch" in OS.get_cmdline_user_args())
	quit(1 if failed else 0)
