extends SceneTree
## Exercise settings through real arena events and a disposable config.
const Run = preload("res://logic/dust_run.gd")
const Options = preload("res://logic/arena_options.gd")
const SettingsPanel = preload("res://logic/settings_panel.gd")
var run: Run
var menu: SettingsPanel
var failed := false
var checks := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_start.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL settings: ", why)
		failed = true

func _capture(id: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var file := photos.path_join("settings_" + id + ".png")
	_check(root.get_texture().get_image().save_png(file) == OK, "save " + id)

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	run._input(event)

func _point(pos: Vector2, down: bool) -> void:
	if run.mobile:
		var touch := InputEventScreenTouch.new()
		touch.pressed = down
		touch.position = pos
		run._input(touch)
	else:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = pos
		mouse.pressed = down
		run._input(mouse)

func _tap(pos: Vector2) -> void:
	_point(pos, true)
	_point(pos, false)

func _choose(id: int, prev := false) -> void:
	var pos := menu.rect(id).get_center()
	if prev:
		pos.x = 288
	_tap(menu._origin() + pos)

func _persistence() -> void:
	var file := "user://arena-settings-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
	var prefs := Options.new()
	prefs.read(file, run.mobile)
	_check(prefs.change(run, "restore", 0) and prefs.change(run, "gun", 2), "save preferences")
	_check(not prefs.change(run, "gun", -1) and not prefs.change(run, "credits", 1), "invalid index and game data")
	var copy := Options.new()
	copy.read(file, run.mobile)
	_check(copy.values.restore == 0 and copy.values.gun == 2, "fresh instance restores settings")
	var cfg := ConfigFile.new()
	_check(cfg.load(file) == OK, "read settings file")
	cfg.set_value("arena", "gun", 99)
	cfg.set_value("arena", "step", "oops")
	cfg.set_value("arena", "ads", -5)
	cfg.set_value("arena", "weapon", 4)
	_check(cfg.save(file) == OK, "write test settings")
	copy.read(file, run.mobile)
	_check(copy.values.gun == 5 and copy.values.step == 5 and copy.values.ads == 4 and copy.values.restore == 0, "bad choices reset independently")
	_check(not copy.values.has("weapon"), "no local authority over gear")
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(file)) == OK, "remove temporary file")

func _start() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	menu = run.settings
	await physics_frame
	var prefs := run.options
	_check(run.mode == Run.Mode.TITLE and not run.hands.visible and prefs._path.is_empty(), "clean launch")
	_tap(run.front.button("settings").get_center())
	_check(run.mode == Run.Mode.SETTINGS and menu.visible and run.restore_aim, "title opens controls")
	await _capture("controls")
	var center := menu._origin() + menu.rect(SettingsPanel.ROW).get_center()
	_point(center, true)
	_point(center + Vector2(130, 0), false)
	_check(run.restore_aim, "drag does not toggle")
	_choose(SettingsPanel.ROW)
	_check(not run.restore_aim, "restore aim opt out")
	var base := run.sensitivity
	_choose(SettingsPanel.ROW + 1)
	_check(run.touch.look_index() == 2 if run.mobile else is_equal_approx(run.sensitivity, base * 1.35), "sensitivity")
	_choose(SettingsPanel.ROW + 2, true)
	_choose(SettingsPanel.ROW + 3)
	_check(run.invert_y and is_equal_approx(run.ads_sensitivity, 0.9), "invert and aim modifiers")
	_choose(SettingsPanel.RESET)
	_check(not run.restore_aim, "reset asks twice")
	_choose(SettingsPanel.RESET)
	_check(run.restore_aim and not run.invert_y and run.touch.look_index() == 1 and is_equal_approx(run.sensitivity, base), "reset tab")
	_key(KEY_TAB)
	_check(menu.page == 1, "tab navigation")
	await _capture("hud")
	for i in 4:
		_choose(SettingsPanel.ROW + i)
	_check(not run.show_damage and not run.show_direction and run.hud.stats_enabled and run.hud._dot_color == Options.TINT[1], "HUD options")
	_choose(2)
	await _capture("display")
	var limit: int = prefs.values.fps
	for i in 4:
		_choose(SettingsPanel.ROW + i, true)
	_check(prefs.values.fps == limit - 1 and prefs.values.scale == 3 and run.palette.visible, "display settings")
	_check((prefs.values.opacity == 3 if run.mobile else prefs.values.fullscreen == 1), "platform preference")
	_choose(SettingsPanel.ROW + 2)
	_choose(3)
	_choose(SettingsPanel.ROW)
	_check(not run.sound.muted, "audio master")
	for i in range(1, 4):
		for step in i:
			_choose(SettingsPanel.ROW + i, true)
	_check(is_equal_approx(run.sound.gun_level, 0.8) and is_equal_approx(run.sound.step_level, 0.6) and is_equal_approx(run.sound.effect_level, 0.4), "independent channels")
	await _capture("audio")
	_choose(SettingsPanel.ROW)
	_check(run.sound.muted, "mute")
	_choose(SettingsPanel.EDIT)
	_check(run.mode == Run.Mode.HUD_EDIT and run.editor.visible, "HUD editor from title")
	await _capture("layout")
	_tap(run.editor.button("buttons").get_center())
	_tap(run.editor.button("jump").get_center())
	await _capture("buttons")
	_check(not run.touch.touch_layout.enabled("jump"), "hide jump")
	run._focus_lost()
	_check(run.mode == Run.Mode.TITLE and not run.hands.visible and run.touch.touch_layout.enabled("jump"), "background cancels draft without entering game")
	_key(KEY_F1)
	_choose(SettingsPanel.DONE)
	_check(run.mode == Run.Mode.TITLE and run.ticks == 0 and not run.online, "done does not deploy")
	run.reset()
	_check(run.hands.visible and run.runner.camera.current, "first person camera")
	if run.mobile:
		_check(is_equal_approx(run.touch.modulate.a, 0.85), "control opacity in game")
		_tap(run.touch.pause)
		_tap(run.touch.settings_button().get_center())
	else:
		_key(KEY_ESCAPE)
		_tap(run.hud.settings_button.get_center())
	_check(run.mode == Run.Mode.SETTINGS, "settings in pause")
	_key(KEY_1)
	_key(KEY_ENTER)
	_check(not run.restore_aim and not run.show_damage and run.sound.muted, "values survive menu transitions")
	run.navigate_back()
	_check(run.mode == Run.Mode.PAUSE, "return to pause")
	run.navigate_back()
	_key(KEY_F1)
	_key(KEY_ESCAPE)
	var cmd := run.take_command()
	_check(run.mode == Run.Mode.PLAY and not cmd.shoot and not cmd.jump and not cmd.reload and not cmd.aim, "settings did not fire or move")
	_persistence()
	if not failed:
		print("PASS: ", checks, " settings, persistence, HUD editor, focus and navigation checks, touch=", run.mobile)
	quit(1 if failed else 0)
