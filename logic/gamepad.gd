extends RefCounted
## Godot maps DualShock, DualSense and Xbox pads to the same physical positions.
## Keep analogue input local and emit key events only to this game's menus and
## action handlers. Injecting them into Input would also activate focused controls.
const Command = preload("res://logic/controls.gd")
enum Layer { PLAY, FRIENDS_PLAY, MENU, PAUSE, MAP, SHOP, SETTINGS, ENTRY, WATCH, RESULT }
const TURN_SPEED := Vector2(4.5, -3.2) # radians per second at full deflection
const DIRECTIONS := {
	JOY_BUTTON_DPAD_UP: KEY_UP, JOY_BUTTON_DPAD_DOWN: KEY_DOWN,
	JOY_BUTTON_DPAD_LEFT: KEY_LEFT, JOY_BUTTON_DPAD_RIGHT: KEY_RIGHT,
}
const ACTIONS := {
	JOY_BUTTON_A: KEY_SPACE, JOY_BUTTON_X: KEY_R, JOY_BUTTON_RIGHT_STICK: KEY_7,
	JOY_BUTTON_LEFT_SHOULDER: KEY_E, JOY_BUTTON_RIGHT_SHOULDER: KEY_X,
	JOY_BUTTON_DPAD_UP: KEY_Z, JOY_BUTTON_DPAD_DOWN: KEY_B,
	JOY_BUTTON_DPAD_LEFT: KEY_Q, JOY_BUTTON_DPAD_RIGHT: KEY_TAB,
	JOY_BUTTON_BACK: KEY_TAB, JOY_BUTTON_START: KEY_ESCAPE,
}
var device := -1
var speed := 1.0
var move_dead := 0.18
var look_dead := 0.16
var aiming := false
var _left := Vector2.ZERO
var _right := Vector2.ZERO
var _block_left := false
var _block_right := false
var _lt := false
var _rt := false
var _firing := false
var _tap := false
var _cycle := false
var _held: Dictionary[int, int] = {}
var _navigation := JOY_BUTTON_INVALID

func release_all() -> void:
	# A held trigger must physically pass the release threshold before it can
	# fire again. The same applies to a menu stick when entering a match.
	_block_left = _left.length() > maxf(0.1, move_dead)
	_block_right = _right.length() > maxf(0.1, look_dead)
	_navigation = JOY_BUTTON_INVALID
	_held.clear()
	aiming = false
	_firing = false
	_tap = false
	_cycle = false

func disconnect_device() -> void:
	_left = Vector2.ZERO
	_right = Vector2.ZERO
	_lt = false
	_rt = false
	device = -1
	release_all()

func _stick(value: Vector2, dead: float) -> Vector2:
	var length := value.length()
	if length <= dead:
		return Vector2.ZERO
	return value / length * ((minf(length, 1.0) - dead) / (1.0 - dead))

func sample(cmd: Command, delta: float) -> void:
	if device < 0:
		return
	var move := Vector2.ZERO if _block_left else _stick(_left, move_dead)
	if move.length_squared() > cmd.move.length_squared():
		cmd.move = Vector2(-move.y, move.x)
		cmd.sprint = move.length() >= 0.84 or _held.has(JOY_BUTTON_LEFT_STICK)
	if not _block_right:
		var look := _stick(_right, look_dead)
		# A soft centre for tracking and a fast outer edge for turning around.
		cmd.look += look * TURN_SPEED * lerpf(0.28, 1.0, look.length()) * speed * delta
	cmd.aim = cmd.aim or aiming
	cmd.shoot = cmd.shoot or _firing or _tap
	cmd.crouch = cmd.crouch or _held.has(JOY_BUTTON_B)
	if _cycle:
		cmd.switch_to = -1
	_cycle = false
	_tap = false

func _motion(event: InputEventJoypadMotion, playing: bool) -> int:
	match event.axis:
		JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y:
			_left[event.axis - JOY_AXIS_LEFT_X] = event.axis_value
			if _left.length() <= maxf(0.1, move_dead):
				_block_left = false
			# One navigation step per deliberate push. Release to centre before
			# accepting a new direction so diagonal axis events don't skip rows.
			if _left.length() < 0.32:
				_navigation = JOY_BUTTON_INVALID
			if playing or _block_left or _navigation != JOY_BUTTON_INVALID or _left.length() < 0.62:
				return JOY_BUTTON_INVALID
			if absf(_left.x) > absf(_left.y):
				_navigation = JOY_BUTTON_DPAD_RIGHT if _left.x > 0 else JOY_BUTTON_DPAD_LEFT
			else:
				_navigation = JOY_BUTTON_DPAD_DOWN if _left.y > 0 else JOY_BUTTON_DPAD_UP
			return _navigation
		JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y:
			_right[event.axis - JOY_AXIS_RIGHT_X] = event.axis_value
			if _right.length() <= maxf(0.1, look_dead):
				_block_right = false
		JOY_AXIS_TRIGGER_LEFT:
			var down := event.axis_value >= (0.25 if _lt else 0.50)
			if down != _lt:
				_lt = down
				aiming = playing and down
		JOY_AXIS_TRIGGER_RIGHT:
			var down := event.axis_value >= (0.25 if _rt else 0.50)
			if down != _rt:
				_rt = down
				_firing = playing and down
				_tap = _tap or _firing
	return JOY_BUTTON_INVALID

func _binding(button: int, layer: Layer) -> int:
	if layer in [Layer.PLAY, Layer.FRIENDS_PLAY]:
		if button == JOY_BUTTON_Y:
			_cycle = true
		if button == JOY_BUTTON_DPAD_RIGHT and layer == Layer.FRIENDS_PLAY:
			return KEY_G
		return ACTIONS.get(button, KEY_NONE)
	if layer == Layer.MAP:
		if button in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_START, JOY_BUTTON_BACK, JOY_BUTTON_DPAD_RIGHT]:
			return KEY_ESCAPE
		if button in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
			return KEY_BRACKETLEFT if button == JOY_BUTTON_LEFT_SHOULDER else KEY_BRACKETRIGHT
	if layer == Layer.PAUSE:
		match button:
			JOY_BUTTON_X: return KEY_R
			JOY_BUTTON_Y: return KEY_Q
			JOY_BUTTON_RIGHT_SHOULDER: return KEY_F1
	if layer == Layer.RESULT and button == JOY_BUTTON_X:
		return KEY_R
	if layer == Layer.SETTINGS and button == JOY_BUTTON_Y:
		return KEY_G
	if layer == Layer.WATCH and button == JOY_BUTTON_A:
		return KEY_SPACE
	if layer == Layer.SHOP:
		match button:
			JOY_BUTTON_Y: return KEY_TAB
			JOY_BUTTON_X: return KEY_I
	if layer == Layer.ENTRY and button in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]:
		return KEY_TAB
	match button:
		JOY_BUTTON_A: return KEY_ENTER
		JOY_BUTTON_B, JOY_BUTTON_START: return KEY_ESCAPE
		JOY_BUTTON_BACK: return KEY_TAB
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			if layer == Layer.SETTINGS:
				return KEY_TAB
			return KEY_PAGEUP if button == JOY_BUTTON_LEFT_SHOULDER else KEY_PAGEDOWN
	return DIRECTIONS.get(button, KEY_NONE)

func translate(event: InputEvent, layer: Layer) -> InputEventKey:
	if device != -1 and device != event.device:
		return null
	var button: int
	var down := true
	var code: int
	if event is InputEventJoypadMotion:
		if not is_finite(event.axis_value) or event.axis < JOY_AXIS_LEFT_X or event.axis > JOY_AXIS_TRIGGER_RIGHT:
			return null
		if device == -1 and absf(event.axis_value) <= minf(move_dead, look_dead):
			return null
		device = event.device
		button = _motion(event, layer in [Layer.PLAY, Layer.FRIENDS_PLAY])
		if button == JOY_BUTTON_INVALID:
			return null
		code = _binding(button, layer)
	else:
		button = event.button_index
		down = event.pressed and not event.is_canceled()
		if down == _held.has(button):
			return null
		device = event.device
		if down:
			code = _binding(button, layer)
			_held[button] = code
		else:
			code = _held[button]
			_held.erase(button)
			if code not in [KEY_E, KEY_X, KEY_Z]:
				return null
	if code == KEY_NONE:
		return null
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = down
	key.shift_pressed = code == KEY_TAB and button in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_DPAD_UP]
	return key
