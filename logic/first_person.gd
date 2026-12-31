extends Node3D
## Shared first-person session. The mission and Dust II have
## independent physics loops and worlds, but use the same commands and weapons.
const Player = preload("res://logic/player.gd")
const Command = preload("res://logic/controls.gd")
const Gamepad = preload("res://logic/gamepad.gd")
const Sound = preload("res://logic/sound.gd")
const Combat = preload("res://logic/combat.gd")

enum Mode { TITLE, PLAY, MAP, PAUSE, DEAD, WON, NETWORK, ARMORY, SETTINGS, HUD_EDIT, FRIENDS, STANDINGS }
var mode := Mode.TITLE
var ticks := 0
var seconds := 0.0
var note := ""
var note_time := 0
@export_range(0.0001, 0.03, 0.0001) var sensitivity := 0.0025
var indexed := false
var invert_y := false
var automated := false
var mobile := false
var rng := RandomNumberGenerator.new()
var gamepad := Gamepad.new()
var _pending := Command.new()
var _closing := false

@onready var player: Player = $Player
@onready var combat: Combat = $Combat
@onready var sound: Sound = $Sound
@onready var world := get_world_3d().direct_space_state
@onready var hud = $Interface/Hud
@onready var touch = $Interface/Touch
@onready var palette: ColorRect = $Palette/Colors

func configure() -> void:
	Input.joy_connection_changed.connect(_joy_connection_changed)
	var args := OS.get_cmdline_user_args()
	mobile = OS.has_feature("android") or "--touch" in args
	touch.visible = mobile
	if mobile:
		get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		get_tree().quit_on_go_back = false
		if OS.has_feature("android"):
			Engine.max_fps = 60
		touch.layout_controls()
	indexed = get_tree().get_meta("indexed", "--indexed" in args)
	sound.muted = automated or get_tree().get_meta("muted", "--mute" in args)
	if "--fullscreen" in args and not automated:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var at := args.find("--sensitivity")
	if at >= 0 and at + 1 < args.size() and args[at + 1].is_valid_float():
		sensitivity = clampf(args[at + 1].to_float(), 0.0001, 0.03)
	if automated:
		set_physics_process(false)
		set_process_input(false)
	else:
		get_tree().auto_accept_quit = false
	palette.visible = indexed

func switch_scene(path: String) -> void:
	var tree := get_tree()
	if mobile:
		touch.release_all()
	tree.set_meta("muted", sound.muted)
	tree.set_meta("indexed", indexed)
	sound.stop_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	tree.change_scene_to_file.call_deferred(path)

func change_mode(next: Mode) -> void:
	mode = next
	_pending = Command.new()
	gamepad.release_all()
	if mobile:
		touch.release_all()
	elif not automated and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if next == Mode.PLAY else Input.MOUSE_MODE_VISIBLE
	hud.queue_redraw()

func _notification(what: int) -> void:
	if not is_node_ready() or automated or _closing:
		return
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_exit()
	elif what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		gamepad.release_all()
		_focus_lost()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST and mobile:
		navigate_back()

func _focus_lost() -> void:
	if mode in [Mode.MAP, Mode.PLAY, Mode.ARMORY]:
		change_mode(Mode.PAUSE)

func navigate_back() -> void:
	match mode:
		Mode.MAP, Mode.PAUSE:
			change_mode(Mode.PLAY)
		Mode.PLAY:
			change_mode(Mode.PAUSE)
		Mode.DEAD, Mode.WON:
			return_to_title()
		Mode.TITLE:
			_request_exit()

func _request_exit() -> void:
	if _closing:
		return
	_closing = true
	set_process_input(false)
	set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if sound.get_child_count() > 0:
		# Let the mixer retire stopped WAV voices before it tears down the audio driver.
		sound.stop_all()
		await get_tree().create_timer(0.1, true, false, true).timeout
	get_tree().quit()

func _joy_connection_changed(device: int, connected: bool) -> void:
	if not connected and device == gamepad.device:
		gamepad.disconnect_device()
		if mode == Mode.PLAY:
			change_mode(Mode.PAUSE)

func _gamepad_layer() -> Gamepad.Layer:
	match mode:
		Mode.PLAY: return Gamepad.Layer.PLAY
		Mode.PAUSE: return Gamepad.Layer.PAUSE
		Mode.MAP: return Gamepad.Layer.MAP
		Mode.SETTINGS: return Gamepad.Layer.SETTINGS
		Mode.ARMORY: return Gamepad.Layer.SHOP
		Mode.DEAD, Mode.WON: return Gamepad.Layer.RESULT
	return Gamepad.Layer.MENU

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion or event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		var key := gamepad.translate(event, _gamepad_layer())
		# The viewport won't forward a synthetic Enter to the focused LineEdit.
		if key and key.keycode == KEY_ENTER and mode == Mode.FRIENDS:
			var field := get_viewport().gui_get_focus_owner() as LineEdit
			if field and field.is_editing():
				field.text_submitted.emit(field.text)
				return
		if key:
			_route_input(key)
		return
	_route_input(event)

func _route_input(event: InputEvent) -> void:
	if mobile:
		if event is InputEventScreenTouch or event is InputEventScreenDrag:
			touch.handle_touch(event)
			return
		if event is InputEventMouse:
			return
	if event is InputEventMouseMotion:
		if mode == Mode.PLAY:
			_pending.look += event.screen_relative * Vector2(1.0, -0.75) * sensitivity
		return
	if not event.is_pressed() or event.is_echo():
		return
	var key := 0
	var left := false
	var cycle := false
	if event is InputEventKey:
		key = event.physical_keycode if event.physical_keycode else event.keycode
	elif event is InputEventMouseButton:
		left = event.button_index == MOUSE_BUTTON_LEFT
		cycle = event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
	var accept := key in [KEY_ENTER, KEY_KP_ENTER]
	match key:
		KEY_F11:
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
			return
		KEY_P:
			indexed = not indexed
			palette.visible = indexed
			hud.queue_redraw()
			return
		KEY_M:
			sound.muted = not sound.muted
			hud.queue_redraw()
			return
	match mode:
		Mode.TITLE:
			title_input(key, left, accept, event)
		Mode.PLAY:
			if key == KEY_ESCAPE:
				change_mode(Mode.PAUSE)
			elif key == KEY_TAB:
				change_mode(Mode.MAP)
			elif key == KEY_Q or cycle:
				_pending.switch_to = -1
			elif key in [KEY_1, KEY_2]:
				_pending.switch_to = 1 if key == KEY_1 else 2
			elif key == KEY_CTRL or left:
				_pending.shoot = true
			else:
				play_key(key)
		Mode.MAP:
			if key in [KEY_ESCAPE, KEY_TAB]:
				change_mode(Mode.PLAY)
		Mode.PAUSE:
			if accept or key == KEY_ESCAPE:
				change_mode(Mode.PLAY)
			elif key == KEY_R:
				restart_selection()
			elif key == KEY_Q:
				return_to_title()
		Mode.DEAD, Mode.WON:
			if accept:
				continue_round()
			elif key == KEY_R:
				reset()
			elif key == KEY_ESCAPE:
				return_to_title()

func restart_selection() -> void:
	reset()

func continue_round() -> void:
	reset()

func reset(_next := Mode.PLAY) -> void:
	pass

func title_input(_key: int, _left: bool, _accept: bool, _event: InputEvent) -> void:
	pass

func play_key(_key: int) -> void:
	pass

func return_to_title() -> void:
	reset(Mode.TITLE)

func take_command(delta := 1.0 / 70.0) -> Command:
	var cmd := _pending
	_pending = Command.new()
	cmd.sample_held()
	if mobile:
		touch.sample(cmd)
	if mode == Mode.PLAY:
		gamepad.sample(cmd, delta)
	if invert_y:
		cmd.look.y = -cmd.look.y
	return cmd

func trace(a: Vector3, b: Vector3) -> Dictionary:
	return world.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1))

func sight(a: Vector3, b: Vector3) -> bool:
	return trace(a, b).is_empty()

func toast(text: String, duration := 117) -> void:
	note = text
	note_time = duration
