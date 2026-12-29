extends "res://logic/arena_canvas.gd"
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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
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
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform((size * 0.5).round())
	draw_rect(CARD, Color("15191cfa"))
	caption(0, -89, "Выберите сторону", 20, CHALK, MID, true)
	caption(0, -67, "Dust II      %d на %d" % [Wire.TEAM_SIZE, Wire.TEAM_SIZE], 12, LIGHT, MID)
	var mobile := OS.has_feature("android") or "--touch" in OS.get_cmdline_user_args()
	for team in 2:
		var box := team_button(team)
		var x := box.get_center().x
		var color: Color = TEAM_COLORS[team]
		cut(box, color.lightened(0.25) if _buttons.held == team else color, 9.0)
		if not mobile:
			caption(x - 58, -41, "1   R" if team == 0 else "2   Y", 10, COAL, LEFT, true)
		team_mark(Vector2(x, -18), team, COAL, 2.95)
		caption(x, 21, "Красные" if team == 0 else "Жёлтые", 18, COAL, MID, true)
		if _buttons.focus == team:
			draw_rect(Rect2(x - 32, 34, 64, 2), COAL)
	if not message.is_empty():
		var pending := message == SEARCHING or message == CONNECTING
		var title := message.left(1) + message.substr(1).to_lower()
		caption(0, 54, title, 11, ORANGE if pending else DANGER, MID)
	panel_button(BACK, "Назад", _buttons.focus == 2, _buttons.held == 2)
