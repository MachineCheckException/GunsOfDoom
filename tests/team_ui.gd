extends SceneTree
## Exercise both input paths without opening a socket. Include both teams,
## a high client slot, a human teammate and one dead teammate.
const Wire = preload("res://logic/net_wire.gd")
const Run = preload("res://logic/dust_run.gd")
const TeamPanel = preload("res://logic/duel_panel.gd")

var mobile := false
var captures := ""
var failed := false
var selections := []
var run: Run

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(captures)
	set_meta("dust_started", true)
	_test.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL team UI: ", why)
		failed = true

func _capture(id: String) -> void:
	if captures.is_empty():
		return
	await RenderingServer.frame_post_draw
	var filename := "team_ui_%s_%s.png" % ["mobile" if mobile else "desktop", id]
	_check(root.get_texture().get_image().save_png(captures.path_join(filename)) == OK, "photo")

func _tap(scene: Node, pos: Vector2) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if mobile else InputEventMouseButton.new()
	if not mobile:
		event.button_index = MOUSE_BUTTON_LEFT
	event.position = pos
	event.pressed = true
	scene._input(event)
	event.pressed = false
	scene._input(event)

func _key(scene: Node, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	scene._input(event)

func _layout(buttons: Array, frame: Rect2) -> void:
	for i in buttons.size():
		var box: Rect2 = buttons[i]
		_check(frame.encloses(box), "button outside frame")
		for j in i:
			_check(not box.intersects(buttons[j]), "buttons overlap")

func _select() -> void:
	var panel := run.duel
	# Keep the real panel and input dispatch but intercept its requests.
	for connection in panel.team_requested.get_connections():
		panel.team_requested.disconnect(connection.callable)
	panel.team_requested.connect(func(side): selections.append(side))
	var center := (panel.size * 0.5).round()
	_layout([TeamPanel.RED, TeamPanel.YELLOW, TeamPanel.BACK], TeamPanel.CARD)
	_key(run, KEY_ENTER)
	_check(selections.is_empty(), "Enter picked a team without a color selection")
	for team in 2:
		_tap(run, center + panel.team_button(team).get_center())
	_check(selections == [0, 1], "team only without address entry")
	_tap(run, center + TeamPanel.BACK.get_center())
	_check(run.mode == Run.Mode.TITLE and run.front.modes, "back to mode selection")
	run.navigate_back()
	_check(run.mode == Run.Mode.TITLE and not run.front.modes, "back to home")

func _pause_entry() -> void:
	for state in ["solo", "connecting", "duel", "bot", "teams"]:
		run.connecting = state == "connecting"
		run.online = state in ["duel", "bot", "teams"]
		run.bot_mode = state == "bot"
		run.local_team = 1 if state == "teams" else -1
		run.local_slot = Wire.TEAM_SLOTS - 1 if state == "teams" else (0 if run.online else -1)
		run.change_mode(Run.Mode.PAUSE)
		if mobile:
			var pad = run.touch
			var buttons := [pad._area(0), pad._area(1), pad._area(2), pad._area(5), pad.settings_button()]
			if not run.bot_mode:
				buttons.append(pad._area(4))
			if state == "solo":
				buttons.append(pad._area(3))
			_layout(buttons, Rect2(Vector2.ZERO, pad.size))
			var title := "TEAMS " + TeamPanel.TEAM_FORMAT
			_check(title.length() * 12 - 2 <= pad._area(5).size.x - 12, "teams button label clipped")
			_tap(run, pad._area(5).get_center())
		elif state == "solo":
			_key(run, KEY_F4)
		else:
			_tap(run, run.hud.teams_button.get_center())
		_check(run.mode == Run.Mode.NETWORK and run.duel.visible, "pause -> teams from " + state)
		run.navigate_back()
		_check(run.mode == Run.Mode.PAUSE, "pause after cancel")
	run.bot_mode = false

func _fixture() -> void:
	run.online = true
	run.local_team = 1
	run.local_slot = Wire.TEAM_SLOTS - 1
	run.team_scores = [12, 16]
	run.kills = 4
	run.deaths = 2
	var allies := PackedVector2Array()
	for slot in Wire.TEAM_SLOTS:
		var team := Wire.side(slot)
		var point := Vector3(-35 + (slot % 10) * 7, 0, -60 + floori(slot / 10.0) * 12)
		var alive := slot != Wire.TEAM_SIZE + 1
		var bot := slot not in [0, Wire.TEAM_SIZE, run.local_slot]
		run.peers.append({"slot": slot, "team": team, "bot": bot, "position": point, "hp": 100 if alive else 0})
		if team == 1 and slot != run.local_slot and alive:
			allies.append(run.hud._project(point).round())
	_check(TeamPanel.TEAM_FORMAT == "30V30", "team size")
	_check(run.hud.side_name() == "YELLOW", "highest slot is yellow")
	_check(run.hud.roster_summary() == "ИГРОКОВ 3   БОТОВ 57", "human and bot counts")
	_check(run.hud._ally_points() == allies, "map must only show living teammates")
	_check(run.hud._human_allies == PackedVector2Array([allies[0]]), "human ally icon")
	run.peers[Wire.TEAM_SIZE].bot = true
	_check(run.hud._track_allies() and run.hud._human_allies.is_empty(), "same-position player replacement")
	run.peers[Wire.TEAM_SIZE].bot = false

func _test() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	for i in 6:
		await process_frame
	run = current_scene
	mobile = run.mobile
	_check(run.mode == Run.Mode.TITLE and run.front.visible and not run.connecting, "home first")
	await _capture("title")
	_tap(run, run.front.button("play").get_center())
	_check(run.front.modes and not run.connecting and run.ticks == 0, "play opens modes")
	await _capture("modes")
	if mobile:
		_tap(run, run.front.button("teams").get_center())
	else:
		_key(run, KEY_1)
	run.automated = true
	run.set_physics_process(false)
	run.set_process_input(false)
	_check(run.mode == Run.Mode.NETWORK and run.duel.visible, "main menu -> team selection")
	await _capture("selection")
	_select()
	_pause_entry()
	_fixture()
	for mode in [Run.Mode.PLAY, Run.Mode.MAP, Run.Mode.PAUSE]:
		run.change_mode(mode)
		await _capture({Run.Mode.PLAY:"game", Run.Mode.MAP:"map", Run.Mode.PAUSE:"pause"}[mode])
		await process_frame
	run.team_scores = [99999, 4294967295]
	run.change_mode(Run.Mode.PLAY)
	await _capture("scores")
	await process_frame
	if not failed:
		print("PASS: 30v30 menu, team colors, no address entry, pause modes and map privacy, mobile=", mobile)
	quit(1 if failed else 0)
