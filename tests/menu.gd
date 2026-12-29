extends SceneTree
## Exercise the same scene switches as the two main-menu buttons.
const Game = preload("res://logic/game.gd")
const Run = preload("res://logic/dust_run.gd")

func _initialize() -> void:
	if DisplayServer.get_name() != "headless":
		printerr("FAIL menu.gd runs headless only")
		quit(1)
		return
	_test.call_deferred()

func _key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _tap(code: Key) -> void:
	_key(code)
	_key(code, false)

func _test() -> void:
	var initial := root.content_scale_mode
	change_scene_to_file("res://scenes/main.tscn")
	for i in 6:
		await process_frame
	if not current_scene is Game or current_scene.mode != Game.Mode.TITLE:
		printerr("FAIL campaign menu")
		quit(1)
		return
	_tap(KEY_2)
	for i in 6:
		await process_frame
	if not current_scene is Run or current_scene.mode != Run.Mode.PLAY or root.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS:
		printerr("FAIL opening Dust II from menu")
		quit(1)
		return
	var dust: Run = current_scene
	_key(KEY_W)
	_key(KEY_SHIFT)
	_tap(KEY_SPACE)
	for i in 16:
		await physics_frame
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	if dust.runner.position.x < dust.spawn.position.x + 0.18 or dust.runner.position.y < dust.spawn.position.y + 0.5:
		printerr("FAIL moving and jumping after menu selection")
		quit(1)
		return
	_tap(KEY_R)
	_key(KEY_C)
	for i in 6:
		await physics_frame
	_key(KEY_C, false)
	if not dust.runner.crouched:
		printerr("FAIL pressing C")
		quit(1)
		return
	_tap(KEY_TAB)
	if dust.mode != Run.Mode.MAP:
		printerr("FAIL opening map")
		quit(1)
		return
	_tap(KEY_TAB)
	_tap(KEY_ESCAPE)
	_tap(KEY_Q)
	for i in 6:
		await process_frame
	if not current_scene is Game or current_scene.mode != Game.Mode.TITLE or root.content_scale_mode != initial:
		printerr("FAIL restoring the campaign and screen size")
		quit(1)
		return
	_tap(KEY_ENTER)
	if current_scene.mode != Game.Mode.PLAY or current_scene.enemies <= 0 or current_scene.combat.practice:
		printerr("FAIL returning to The Spillway")
		quit(1)
		return
	print("PASS: title -> Dust II -> sprint, jump, crouch, map -> title -> The Spillway")
	quit()
