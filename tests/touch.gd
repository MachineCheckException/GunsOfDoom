extends SceneTree
## Push multi-finger gestures through the Godot viewport, without OS input.
const Run = preload("res://logic/dust_run.gd")
const Game = preload("res://logic/game.gd")
const Pad = preload("res://logic/touch_panel.gd")
var photos := ""
var failed := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--touch" not in args:
		printerr("FAIL use -- --touch --mute")
		quit(1)
		return
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _capture(id: String) -> void:
	if photos.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("touch_" + id + ".png")) == OK, "capture " + id)

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL touch: ", message)
		failed = true
		quit(1)

func _press(id: int, pos: Vector2, down := true) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.pressed = down
	event.position = pos
	root.push_input(event, true)

func _tap(pos: Vector2) -> void:
	_press(0, pos)
	_press(0, pos, false)

func _drag(id: int, pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = pos
	root.push_input(event, true)

func _run() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	for i in 12:
		await process_frame
	if not current_scene is Run:
		_check(false, "direct start on Dust II")
		return
	var dust: Run = current_scene
	_check(dust.mode == Run.Mode.TITLE and dust.ticks == 0 and not dust.hands.visible and not dust.connecting, "menu before gameplay")
	await _capture("menu")
	_tap(dust.front.button("play").get_center())
	_check(dust.front.modes, "game modes")
	await _capture("modes")
	_tap(dust.front.button("roam").get_center())
	var panel: Pad = dust.touch
	var p := dust.runner
	_check(dust.mode == Run.Mode.PLAY and panel.visible, "spawn and game controls")
	print("Touch viewport ", panel.size, " pad ", panel.stick_home, " fire ", panel.fire)
	await _capture("start")
	_press(1, panel.stick_home)
	_drag(1, panel.stick_home + Vector2.UP * 38)
	_press(2, panel.fire)
	_drag(2, panel.fire + Vector2(17, -8))
	var start_yaw := p.yaw
	for i in 27:
		await physics_frame
	_check(p.position.x - dust.spawn.position.x > 1.8 and p.velocity.length() > 7, "full stick run")
	_check(p.yaw > start_yaw + 0.1 and p.pitch > 0.0, "aim while firing")
	_check(dust.combat.shots >= 3, "held fire")
	await _capture("run")
	_press(2, panel.fire, false)
	_press(1, panel.stick_home, false)
	_tap(panel.jump)
	for i in 22:
		await physics_frame
	_check(p.position.y > dust.spawn.position.y + 1.0, "jump")
	_tap(panel.duck)
	_tap(panel.weapon.get_center())
	for i in 45:
		await physics_frame
	_check(p.is_on_floor() and p.crouched and p.weapon == Run.Ballistics.PISTOL, "crouch and switch")
	await _capture("crouch")
	_tap(panel.duck)
	_tap(panel.fire)
	for i in 2:
		await physics_frame
	_check(dust.combat.shots == 4, "quick tap fire")
	_tap(panel.map.get_center())
	_check(dust.mode == Run.Mode.MAP, "map open")
	await _capture("map")
	_tap(panel.center)
	_check(dust.mode == Run.Mode.PLAY, "map close")
	_press(1, panel.fire)
	_press(2, panel.stick_home + Vector2.UP * 36)
	dust.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(dust.mode == Run.Mode.PAUSE, "background pause")
	_tap(panel._area(0).get_center())
	var cmd := dust.take_command()
	_check(cmd.move.is_zero_approx() and not cmd.shoot, "stale input on focus change")
	dust.navigate_back()
	await _capture("pause")
	_tap(panel._area(1).get_center())
	_check(dust.mode == Run.Mode.PLAY and p.position == dust.spawn.position, "restart")
	_tap(panel.pause)
	_tap(panel._area(2).get_center())
	for i in 8:
		await process_frame
	_check(current_scene == dust and dust.mode == Run.Mode.TITLE and not dust.front.modes, "return to main menu")
	_tap(dust.front.button("play").get_center())
	_tap(dust.front.button("campaign").get_center())
	for i in 6:
		await process_frame
	var main: Game = current_scene
	var controls: Pad = main.touch
	_check(main.mode == Game.Mode.PLAY, "start campaign")
	var prefs := Game.Options.new()
	prefs.read("", true)
	prefs.change(main, "move_stick", 0)
	prefs.change(main, "fire_swipe", 8)
	_check(is_equal_approx(controls.move_sensitivity, 0.5) and is_equal_approx(controls.fire_sensitivity, 1.0), "campaign uses both stick sensitivities")
	prefs.change(main, "swipe_invert_x", 1)
	prefs.change(main, "swipe_invert_y", 1)
	_check(controls.fire_direction == -Vector2.ONE, "campaign uses both fire inversion settings")
	_tap(controls.jump)
	_check(main.take_command().interact, "campaign use button")
	await _capture("mission")
	_tap(controls.pause)
	_tap(controls._area(2).get_center())
	for i in 7:
		await process_frame
	dust = current_scene
	_check(dust.mode == Run.Mode.TITLE and not dust.front.modes, "campaign returns to menu")
	_tap(dust.front.button("play").get_center())
	_tap(dust.front.button("roam").get_center())
	_check(current_scene is Run and current_scene.mode == Run.Mode.PLAY, "back to Dust II")
	if not failed:
		print("PASS: touch controls, multi-finger run and fire, camera, jump, crouch, weapon, pause, map and both scenes")
	quit(1 if failed else 0)
