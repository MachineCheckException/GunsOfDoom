extends "res://logic/pixel_canvas.gd"
## A small numeric keypad avoids the Android keyboard covering a landscape game.
signal requested(address: String)
signal team_requested(address: String, team: int)
signal canceled
const Wire = preload("res://logic/net_wire.gd")
const TEAM_FORMAT := "%dV%d" % [Wire.TEAM_SIZE, Wire.TEAM_SIZE]
const KEYS := ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "<"]
const CARD := Rect2(-181, -106, 362, 212)
const JOIN := Rect2(-165, 15, 175, 37)
const RED := Rect2(-165, -16, 175, 32)
const YELLOW := Rect2(-165, 21, 175, 32)
const TEAM_COLORS := [Color("ff474b"), Color("ffdb39")]
const CLEAR := Rect2(-165, 58, 84, 31)
const BACK := Rect2(-75, 58, 85, 31)
var address := ""
var teams := false
var _replace := false
var _error := false

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func edit(host: String, select_team := false) -> void:
	address = host
	teams = select_team
	_replace = true
	_error = false
	queue_redraw()

func handle(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event is InputEventScreenTouch:
		if not event.canceled:
			_click(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_click(event.position)
	elif event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		match code:
			KEY_ESCAPE:
				canceled.emit()
			KEY_ENTER, KEY_KP_ENTER:
				_join()
			KEY_R, KEY_Y:
				if teams:
					_join(0 if code == KEY_R else 1)
			KEY_BACKSPACE:
				_type("<")
			KEY_DELETE:
				_type("")
			KEY_PERIOD, KEY_KP_PERIOD, KEY_COMMA:
				_type(".")
			_:
				if code >= KEY_0 and code <= KEY_9:
					_type(str(code - KEY_0))
				elif code >= KEY_KP_0 and code <= KEY_KP_9:
					_type(str(code - KEY_KP_0))

func _key_rect(i: int) -> Rect2:
	return Rect2(26 + (i % 3) * 48, -83 + floori(i / 3.0) * 44, 43, 40)

func team_button(team: int) -> Rect2:
	return RED if team == 0 else YELLOW

func _click(pos: Vector2) -> void:
	var local := pos - (size * 0.5).round()
	if teams:
		for team in 2:
			if team_button(team).has_point(local):
				_join(team)
				return
	if not teams and JOIN.has_point(local):
		_join()
	elif BACK.has_point(local):
		canceled.emit()
	elif CLEAR.has_point(local):
		_type("")
	else:
		for i in KEYS.size():
			if _key_rect(i).grow(2).has_point(local):
				_type(KEYS[i])
				return

func _type(ch: String) -> void:
	if ch.is_empty():
		address = ""
	elif ch == "<":
		address = address.left(-1)
	else:
		if _replace:
			address = ""
		if address.length() < 15:
			address += ch
	_replace = false
	_error = false
	queue_redraw()

func _join(team := -1) -> void:
	if address.count(".") != 3 or not address.is_valid_ip_address():
		_error = true
		queue_redraw()
		return
	if not teams:
		requested.emit(address)
	elif team in [0, 1]:
		team_requested.emit(address, team)

func _button(box: Rect2, title: String, bg: Color, fg: Color, scale_px := 1) -> void:
	draw_rect(box, bg)
	var center := box.get_center()
	centered(int(center.x), int(center.y) - floori(3.5 * scale_px), title, fg, scale_px)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("061422ad"))
	draw_set_transform((size * 0.5).round())
	draw_rect(CARD, DARK)
	bar(-181, -106, 362, 2, AQUA)
	if teams:
		label(-165, -92, "TEAMS " + TEAM_FORMAT, PAPER, 2)
		label(-30, -88, "DUST II", AQUA)
	else:
		label(-165, -86, "DEATHMATCH", PAPER, 2)
		label(-165, -61, "DUST II  /  1 V 1", AQUA)
	var y := -55 if teams else -25
	label(-165, y - 13, "ENTER A VALID IPV4" if _error else "SERVER IP", CORAL if _error else MUTED)
	var zoom := 2 if address.length() <= 13 else 1
	bar(-165, y, 175, 32, INK)
	bar(-165, y + 30, 175, 2, CORAL if _error else AQUA)
	label(-157, y + (9 if zoom == 2 else 13), address, PAPER, zoom)
	if not _replace:
		bar(-157 + address.length() * 6 * zoom, y + 9, 1, 14, AQUA)
	if teams:
		_button(RED, "RED     /   T", TEAM_COLORS[0], DARK, 2)
		_button(YELLOW, "YELLOW  /  CT", TEAM_COLORS[1], DARK, 2)
	else:
		_button(JOIN, "JOIN MATCH", AQUA, DARK, 2)
	_button(CLEAR, "CLEAR", Color("203440"), PAPER)
	_button(BACK, "BACK", Color("203440"), MUTED)
	for i in KEYS.size():
		var ink := GOLD if KEYS[i] == "<" else PAPER
		_button(_key_rect(i), KEYS[i], Color("203440"), ink, 2)
