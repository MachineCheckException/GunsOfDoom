extends SceneTree
## Send events to Godot's internal input queue. No OS-level mouse or keyboard control.
## This check runs at real speed, so the dummy audio driver can mix active voices.
const Game = preload("res://logic/game.gd")
var game: Game
var tick := 0

func _initialize() -> void:
	if DisplayServer.get_name() != "headless":
		printerr("FAIL run input.gd with --headless")
		quit(1)
		return
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _physics_process(_delta: float) -> bool:
	tick += 1
	match tick:
		1:
			key(KEY_ENTER, true)
		2:
			key(KEY_ENTER, false)
			key(KEY_W, true)
			key(KEY_SHIFT, true)
		25:
			if game.player.position.x < 5.7 or game.mode != Game.Mode.PLAY:
				printerr("FAIL key dispatch")
				quit(1)
			key(KEY_W, false)
			key(KEY_SHIFT, false)
			var button := InputEventMouseButton.new()
			button.pressed = true
			button.button_index = MOUSE_BUTTON_LEFT
			Input.parse_input_event(button)
			Input.flush_buffered_events()
		48:
			if game.combat.shots != 3 or game.player.cells != 61:
				printerr("FAIL sustained fire")
				quit(1)
			key(KEY_TAB, true)
		52:
			if game.mode != Game.Mode.MAP:
				printerr("FAIL map key")
				quit(1)
			else:
				print("PASS: native input dispatch for Enter, Shift+W, held LMB and Tab")
				game.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
		95:
			printerr("FAIL window close")
			quit(1)
	return false
