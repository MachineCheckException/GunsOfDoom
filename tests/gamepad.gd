extends SceneTree
## Route standardised joypad events through the real viewport in desktop and
## --touch builds. The only simulated hardware is the controller itself.
const Run = preload("res://logic/dust_run.gd")
const Story = preload("res://logic/game.gd")
const Scene = preload("res://scenes/dust_run.tscn")
const Campaign = preload("res://scenes/main.tscn")
const Gear = preload("res://logic/gear_slot.gd").Gear
const DT := 1.0 / 70.0
const PAD := 3
var game: Run
var checks := 0
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL gamepad: ", label)

func _axis(axis: JoyAxis, value: float, device := PAD) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = device
	motion.axis = axis
	motion.axis_value = value
	root.push_input(motion, true)

func _button(button: JoyButton, down: bool, device := PAD) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = down
	root.push_input(event, true)

func _tap(button: JoyButton) -> void:
	_button(button, true)
	_button(button, false)

func _menus() -> void:
	_axis(JOY_AXIS_LEFT_Y, 0.21)
	_check(game.front._buttons.focus == 0, "drift selected another menu entry")
	_axis(JOY_AXIS_LEFT_Y, 0.8)
	_axis(JOY_AXIS_LEFT_Y, 1)
	_axis(JOY_AXIS_LEFT_X, 0.55)
	_check(game.front._buttons.focus == 1, "one stick deflection did not move one row")
	_axis(JOY_AXIS_LEFT_X, 0)
	_axis(JOY_AXIS_LEFT_Y, 0)
	_tap(JOY_BUTTON_A)
	_check(game.mode == Run.Mode.SETTINGS, "open settings from title")
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_check(game.settings.page == 1, "next settings tab")
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	_check(game.settings.page == 0, "previous settings tab")
	_tap(JOY_BUTTON_Y)
	_check(game.settings.page == Run.Options.PAD_TAB, "open pad preferences")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(is_equal_approx(game.gamepad.speed, 1.1), "adjust pad speed")
	_tap(JOY_BUTTON_DPAD_LEFT)
	_tap(JOY_BUTTON_DPAD_DOWN)
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(is_equal_approx(game.gamepad.move_dead, 0.20), "adjust movement dead zone")
	_tap(JOY_BUTTON_DPAD_LEFT)
	_tap(JOY_BUTTON_DPAD_DOWN)
	_tap(JOY_BUTTON_DPAD_LEFT)
	_check(is_equal_approx(game.gamepad.look_dead, 0.14), "adjust camera dead zone")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_tap(JOY_BUTTON_Y)
	_check(game.settings.page == 0, "return to controls")
	_tap(JOY_BUTTON_B)
	_check(game.mode == Run.Mode.TITLE, "back to title")
	_tap(JOY_BUTTON_A)
	_check(game.front.modes, "mode grid")
	_tap(JOY_BUTTON_A)
	_check(game.mode == Run.Mode.FRIENDS, "friends")
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(game.party.gate.input.has_focus(), "focus nickname")
	_tap(JOY_BUTTON_A)
	_check(game.party.gate.code_input.has_focus(), "submit nickname into room code")
	_tap(JOY_BUTTON_A)
	_check(game.party.gate.code_input.has_focus() and not game.party.gate._message.is_empty(), "invalid code stays in the room form")
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(not game.party.gate.code_input.has_focus(), "leave text field for action")
	_tap(JOY_BUTTON_B)
	_check(game.mode == Run.Mode.TITLE, "back from room form")
	if not game.front.modes:
		_tap(JOY_BUTTON_A)
	_tap(JOY_BUTTON_DPAD_DOWN)
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_tap(JOY_BUTTON_A)
	_check(game.mode == Run.Mode.PLAY and not game.online and not game.range_session.active, "open roam by grid")
	game.reset()

func _sticks() -> void:
	_axis(JOY_AXIS_LEFT_X, 0.16)
	_axis(JOY_AXIS_RIGHT_Y, -0.14)
	var cmd := game.take_command()
	_check(cmd.look == Vector2.ZERO and cmd.move == Vector2.ZERO, "neutral radial dead zones")
	_axis(JOY_AXIS_LEFT_X, 0.5)
	cmd = game.take_command()
	_check(cmd.move.y > 0 and cmd.move.y < 0.5 and not cmd.sprint, "walk")
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	_axis(JOY_AXIS_RIGHT_X, 0.5)
	_axis(JOY_AXIS_RIGHT_Y, 0)
	cmd = game.take_command(DT)
	_check(cmd.sprint and cmd.move.x > cmd.move.y and is_equal_approx(cmd.move.length(), 1), "forward diagonal run")
	_check(cmd.look.x > 0 and cmd.look.x < 0.5 * Run.Gamepad.TURN_SPEED.x * DT, "fine horizontal control")
	_check((game.take_command(DT / 2).look * 2).is_equal_approx(cmd.look), "consistent turn speed across tick rates")
	game.runner.aim_blend = 1.0
	game.ads_sensitivity = 0.5
	_check((game.take_command().look * game.runner.magnification() * 2).is_equal_approx(cmd.look), "ADS multiplier and scope zoom")
	game.runner.aim_blend = 0
	game.ads_sensitivity = 1
	_axis(JOY_AXIS_RIGHT_Y, -1)
	_check(game.take_command().look.y > 0, "look up")
	game.invert_y = true
	_check(game.take_command().look.y < 0, "vertical inversion")
	game.invert_y = false
	_axis(JOY_AXIS_LEFT_Y, 0)
	_axis(JOY_AXIS_LEFT_X, 0)
	_axis(JOY_AXIS_RIGHT_X, 0)
	_axis(JOY_AXIS_RIGHT_Y, 0)
	cmd = game.take_command()
	_check(cmd.move.is_zero_approx() and cmd.look.is_zero_approx(), "no momentum at rest")

func _shoot() -> void:
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.4)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.3)
	var cmd := game.take_command()
	_check(not cmd.shoot and not cmd.aim, "trigger rest")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.6)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.7)
	cmd = game.take_command()
	_check(cmd.shoot and cmd.aim, "fire and aim together")
	var before := game.runner.ammo()
	game.step(cmd, DT)
	_check(game.runner.ammo() == before - 1, "local shot")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.4)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.4)
	cmd = game.take_command()
	_check(cmd.aim and cmd.shoot, "trigger hysteresis")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	_tap(JOY_BUTTON_X)
	cmd = game.take_command()
	_check(not cmd.shoot and cmd.reload and not game.take_command().reload, "reload edge")
	game.step(cmd, DT)
	_check(game.waiting_for_aim() and not game.take_command().aim, "hold L2 while reloading")
	for i in 240:
		if game.runner.reload_ticks <= 0:
			break
		game.step(game.take_command(), DT)
	_check(game.runner.reload_ticks == 0 and game.take_command().aim, "restore held L2")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	_check(game.take_command().shoot and not game.take_command().shoot, "fast trigger tap between ticks")
	_check(not game.take_command().aim, "release L2")
	game.restore_aim = false
	_axis(JOY_AXIS_TRIGGER_LEFT, 1)
	game.runner.reload_ticks = 5
	game.step(game.take_command(), DT)
	game.runner.reload_ticks = 0
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.9)
	_check(not game.take_command().aim, "disabled restore stays off until a new L2 pull")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0)
	game.restore_aim = true
	if game.mobile:
		var finger := InputEventScreenTouch.new()
		finger.index = 4
		finger.position = game.touch.fire
		finger.pressed = true
		root.push_input(finger, true)
		_axis(JOY_AXIS_RIGHT_X, 0.8)
		cmd = game.take_command()
		_check(cmd.shoot and cmd.look.x > 0, "touch fire and pad turn")
		finger.pressed = false
		root.push_input(finger, true)
		_axis(JOY_AXIS_RIGHT_X, 0)
		_check(not game.take_command().shoot, "touch release")
	else:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_CTRL
		key.pressed = true
		root.push_input(key, true)
		_check(game.take_command().shoot, "keyboard still fires")

func _actions() -> void:
	_button(JOY_BUTTON_A, true)
	_check(game.take_command().jump and not game.take_command().jump, "one jump on press")
	_button(JOY_BUTTON_A, false)
	_button(JOY_BUTTON_B, true)
	_check(game.take_command().crouch and game.take_command().crouch, "hold crouch")
	_button(JOY_BUTTON_B, false)
	_check(not game.take_command().crouch, "release crouch")
	_tap(JOY_BUTTON_Y)
	var cmd := game.take_command()
	_check(cmd.switch_to == -1 and game.take_command().switch_to == 0, "cycle once")
	game.step(cmd, DT)
	var previous := game.runner.weapon
	_tap(JOY_BUTTON_RIGHT_STICK)
	game.step(game.take_command(), DT)
	_check(game.runner.weapon == Run.Ballistics.BLADE, "select knife")
	_tap(JOY_BUTTON_DPAD_LEFT)
	game.step(game.take_command(), DT)
	_check(game.runner.weapon == previous, "restore previous weapon")
	game.action.present(&"objective", 1, "Использовать")
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	_check(game.action.held, "hold objective")
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	_check(not game.action.held, "release objective")
	game.action.dismiss(true)
	var uses := []
	game.equipment.slot.used.connect(func(which): uses.append(which))
	game.equipment.slot.present(Gear.FRAG)
	_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	_check(game.equipment.slot.preparing() and uses.is_empty(), "prepare gear without throwing")
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	_check(uses == [Gear.FRAG], "release gear once")
	_tap(JOY_BUTTON_DPAD_UP)
	_check(not game.callouts.messages.rows.is_empty(), "ping")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(game.mode == Run.Mode.MAP, "map")
	_tap(JOY_BUTTON_BACK)
	_check(game.mode == Run.Mode.PLAY, "close map")
	_tap(JOY_BUTTON_DPAD_DOWN)
	_check(game.mode == Run.Mode.ARMORY, "shop")
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_check(game.armory._page == 1, "next shop page")
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	_check(game.armory._page == 0, "previous shop page")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_tap(JOY_BUTTON_A)
	_check(game.mode == Run.Mode.PLAY and game.take_command().switch_to == 2, "select a weapon")
	_tap(JOY_BUTTON_DPAD_DOWN)
	_tap(JOY_BUTTON_B)
	_check(game.mode == Run.Mode.PLAY and not game.take_command().crouch, "cancel shop without crouching")
	game.begin_range()
	_tap(JOY_BUTTON_DPAD_DOWN)
	_tap(JOY_BUTTON_Y)
	_check(game.armory._device_tab, "open equipment tab")
	_tap(JOY_BUTTON_B)
	_tap(JOY_BUTTON_BACK)
	var distance := game.range_session.drill.metres
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_check(game.mode == Run.Mode.MAP and game.range_session.drill.metres != distance, "range distance")
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	_check(game.range_session.drill.metres == distance, "restore range distance")
	_tap(JOY_BUTTON_B)
	game.return_to_title()

func _respawn() -> void:
	game.begin_bot()
	var room := game.bot_match
	var player: Run.BotMatch.Fighter = room.fighters[1]
	var life := game.life
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	_axis(JOY_AXIS_LEFT_X, 1)
	game.action.present(&"objective", 1, "Использовать")
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	player.body.hp = 0
	room._die(player, room.fighters[2])
	for i in Run.ArenaLink.Wire.STATE_TICKS:
		room.step(Run.Command.new(), DT)
	_check(game.runner.hp <= 0 and not game.action.held, "death cancels interaction")
	player.respawn = DT
	for i in Run.ArenaLink.Wire.STATE_TICKS:
		room.step(Run.Command.new(), DT)
	_check(game.runner.hp > 0 and game.life != life, "new life")
	var cmd := game.take_command()
	_check(not cmd.shoot and cmd.move == Vector2.ZERO, "new life waits for physical releases")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	_axis(JOY_AXIS_LEFT_X, 0)
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	game.action.present(&"objective", 1, "Использовать")
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	_check(game.action.held, "context button rearmed after death")
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	game.leave_match()

func _interruptions() -> void:
	game.reset()
	_axis(JOY_AXIS_TRIGGER_LEFT, 1)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	_axis(JOY_AXIS_LEFT_Y, -1)
	_axis(JOY_AXIS_RIGHT_X, -1)
	_button(JOY_BUTTON_B, true)
	_tap(JOY_BUTTON_START)
	_check(game.mode == Run.Mode.PAUSE, "pause")
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	_check(game.mode == Run.Mode.SETTINGS, "pause settings")
	_tap(JOY_BUTTON_B)
	_tap(JOY_BUTTON_A)
	_check(game.mode == Run.Mode.PLAY, "resume")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.9)
	_axis(JOY_AXIS_LEFT_Y, -0.95)
	_axis(JOY_AXIS_RIGHT_X, -0.95)
	var cmd := game.take_command()
	_check(not cmd.shoot and not cmd.aim and not cmd.crouch and cmd.move == Vector2.ZERO and cmd.look == Vector2.ZERO, "no held input across pause")
	_axis(JOY_AXIS_LEFT_Y, 0)
	_axis(JOY_AXIS_RIGHT_X, 0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0)
	_button(JOY_BUTTON_B, false)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0, PAD + 1)
	_check(game.take_command().shoot, "second controller didn't steal active trigger")
	game.equipment.slot.present(Gear.FRAG)
	_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	Input.joy_connection_changed.emit(PAD + 1, false)
	_check(game.mode == Run.Mode.PLAY, "unrelated disconnect")
	Input.joy_connection_changed.emit(PAD, false)
	_check(game.mode == Run.Mode.PAUSE and not game.equipment.slot.preparing(), "disconnect paused and canceled gear")
	_button(JOY_BUTTON_A, true, PAD + 1)
	_button(JOY_BUTTON_A, false, PAD + 1)
	_check(game.mode == Run.Mode.PLAY and not game.take_command().shoot, "another pad resumes safely")
	game._focus_lost()
	_check(game.mode == Run.Mode.PAUSE, "focus loss")
	_button(JOY_BUTTON_Y, true, PAD + 1)
	_check(game.mode == Run.Mode.TITLE, "pause exit")

func _story() -> void:
	var story: Story = Campaign.instantiate()
	story.automated = true
	root.add_child(story)
	story.set_process_input(true)
	await physics_frame
	_axis(JOY_AXIS_LEFT_Y, -1)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	_tap(JOY_BUTTON_A)
	var cmd := story.take_command()
	_check(cmd.shoot and cmd.move.x > 0 and cmd.interact and not cmd.jump, "campaign controls")
	story.invert_y = true
	_axis(JOY_AXIS_RIGHT_Y, -1)
	_check(story.take_command().look.y < 0, "campaign vertical inversion")
	_tap(JOY_BUTTON_START)
	story.unlocked = 1
	_tap(JOY_BUTTON_DPAD_RIGHT)
	_check(story.mode == Story.Mode.PAUSE and story.selected == 1, "choose campaign chapter")
	_tap(JOY_BUTTON_X)
	_check(story.mode == Story.Mode.PLAY and story.chapter == 1 and not story.take_command().shoot, "restart on selected chapter")
	story.free()

func _run() -> void:
	game = Scene.instantiate()
	game.automated = true
	root.add_child(game)
	game.set_process_input(true)
	await physics_frame
	_menus()
	_sticks()
	_shoot()
	_actions()
	_respawn()
	_interruptions()
	game.free()
	await _story()
	if not failed:
		print("PASS: ", checks, " joypad controls, menus, gunplay, interruptions and campaign")
	quit(1 if failed else 0)
