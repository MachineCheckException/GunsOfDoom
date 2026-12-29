extends "res://logic/pixel_canvas.gd"
## Team choice is explicit. Connecting to the configured host is DustRun's job.
signal team_requested(team: int)
signal canceled
const Wire = preload("res://logic/net_wire.gd")
const FrontMenu = preload("res://logic/front_menu.gd")
const TEAM_FORMAT := "%dV%d" % [Wire.TEAM_SIZE, Wire.TEAM_SIZE]
const TEAM_COLORS := [Color("ff474b"), Color("ffdb39")]
const CARD := Rect2(-172, -109, 344, 218)
const RED := Rect2(-160, -52, 156, 95)
const YELLOW := Rect2(4, -52, 156, 95)
const BACK := Rect2(-70, 65, 140, 34)
const TEAM_KEYS := [KEY_R, KEY_Y]
const SEARCHING := "ПОИСК СЕРВЕРА"
const CONNECTING := "ПОДКЛЮЧЕНИЕ"
var message := ""
var _buttons := FrontMenu.Buttons.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_reset)
	visibility_changed.connect(_reset)

func edit(status := "") -> void:
	message = status.strip_edges().to_upper().left(32)
	_reset()

func _reset() -> void:
	_buttons.reset()
	queue_redraw()

func team_button(team: int) -> Rect2:
	return RED if team == 0 else YELLOW

func _target(pos: Vector2) -> int:
	var local := pos - (size * 0.5).round()
	if BACK.has_point(local):
		return 2
	for i in 2:
		if team_button(i).has_point(local):
			return i
	return FrontMenu.Buttons.NONE

func handle(event: InputEvent) -> void:
	if not visible:
		return
	var choice := _buttons.handle(event, self, _target, 3, TEAM_KEYS)
	if choice in [0, 1]:
		team_requested.emit(choice)
	elif choice == 2 or choice == FrontMenu.Buttons.BACK:
		canceled.emit()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("061422ac"))
	draw_set_transform((size * 0.5).round())
	draw_rect(CARD, Color("0b121af7"))
	bar(-172, -109, 344, 2, AQUA)
	centered(0, -94, "ВЫБЕРИТЕ СТОРОНУ", PAPER, 2)
	centered(0, -71, "DUST II   /   %d НА %d" % [Wire.TEAM_SIZE, Wire.TEAM_SIZE], AQUA)
	for team in 2:
		_team(team)
	if not message.is_empty():
		var pending := message == SEARCHING or message == CONNECTING
		centered(0, 51, message, AQUA if pending else Color("ff896b"))
	var back := _buttons.focus == 2
	draw_rect(BACK, AQUA if back else FrontMenu.STEEL)
	centered(0, 75, "НАЗАД", DARK if back else PAPER, 2)

func _team(team: int) -> void:
	var box := team_button(team)
	var x := int(box.get_center().x)
	var color: Color = TEAM_COLORS[team]
	if _buttons.held == team:
		color = color.lightened(0.35)
	draw_rect(box, color)
	slant(x+48, x+77, -52, x-6, x+77, 42, Color(DARK, 0.075))
	slant(x+39, x+42, -52, x-15, x-12, 42, Color(DARK, 0.075))
	bar(x-78, 40, 156, 3, Color(DARK, 0.25))
	label(x-69, -44, "1 / R" if team == 0 else "2 / Y", DARK)
	if team == 0:
		_wings(x, -19)
	else:
		_bolt(x, -19, color)
	centered(x, 15, "КРАСНЫЕ" if team == 0 else "ЖЁЛТЫЕ", DARK, 2)
	if _buttons.focus == team:
		draw_rect(box.grow(-1), PAPER, false, 2)

func _wings(x: int, y: int) -> void:
	for i in 3:
		var w := 29 - i * 5
		slant(x-w, x-9, y-13+i*8, x-w+5, x-6, y-8+i*8, DARK)
		slant(x+9, x+w, y-13+i*8, x+6, x+w-5, y-8+i*8, DARK)
	slant(x-7, x+7, y-17, x-3, x+3, y+12, DARK)
	slant(x-8, x+8, y+10, x, x, y+18, DARK)

func _bolt(x: int, y: int, color: Color) -> void:
	for i in 4:
		diamond(x, y, 22-i, DARK)
	slant(x, x+14, y-21, x-15, x-1, y+2, color)
	slant(x-14, x+14, y-2, x-14, x+14, y+2, color)
	slant(x+1, x+15, y-2, x-14, x, y+21, color)
	slant(x+2, x+12, y-19, x-11, x, y+2, DARK)
	slant(x-10, x+10, y-2, x-10, x+10, y+2, DARK)
	slant(x, x+11, y-2, x-12, x-2, y+19, DARK)
