extends "res://logic/arena_canvas.gd"
## Local post-match details. Opening this panel never sends a room action.
const Honors = preload("res://logic/match_honors.gd")
const Front = preload("res://logic/front_menu.gd")
const PANEL := Vector2(464, 252)
var _buttons := Front.Buttons.new()
var _boxes: Dictionary[String, Rect2] = {"back": Rect2(12, 208, 104, 35)}
var _keys: Array[String] = ["back"]
var _result := {}
var _title := ""

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	size = PANEL
	hide()

func place(center: Vector2, factor: float) -> void:
	var start := (center - PANEL * factor * 0.5).round()
	if start != position or scale.x != factor:
		position = start
		scale = Vector2.ONE * factor
		_buttons.reset()
		queue_redraw()

func close() -> bool:
	if not visible:
		return false
	hide()
	_buttons.reset()
	_result = {}
	return true

func open(state: Dictionary, arena: String) -> void:
	_result = Honors.evaluate(state)
	if _result.is_empty():
		return
	_title = arena
	_buttons.reset()
	show()
	queue_redraw()

func button(key: String) -> Rect2:
	if not _boxes.has(key):
		return Rect2()
	var area := _boxes[key]
	return Rect2(position + area.position * scale, area.size * scale)

func _target(pos: Vector2) -> int:
	for i in _keys.size():
		if button(_keys[i]).has_point(pos):
			return i
	return Front.Buttons.NONE

func handle(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code not in [KEY_ESCAPE, KEY_TAB, KEY_LEFT, KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			return
		if code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and _buttons.focus < 0:
			_buttons.focus = 0
	var choice := _buttons.handle(event, self, _target, _keys.size())
	if choice == Front.Buttons.BACK or (choice >= 0 and _keys[choice] == "back"):
		close()

func _line(x: float, y: float, text: String, px: int, width: float, color: Color, bold := false) -> void:
	while px > 10 and measure(text, px, bold) > width:
		px -= 1
	if measure(text, px, bold) > width:
		while not text.is_empty() and measure(text + "…", px, bold) > width:
			text = text.left(-1)
		text += "…"
	caption(x, y, text, px, color, LEFT, bold)

func _leader(y: int, label: String, winners: Array, ink: Color) -> void:
	if winners.is_empty():
		return
	var names := PackedStringArray()
	for row: Dictionary in winners:
		names.append(row.name)
	var text := "  ·  ".join(names)
	if winners.size() > 2:
		text = "%s  ·  %s  и ещё %d" % [names[0], names[1], winners.size() - 2]
	caption(18, y, label, 12, ink, LEFT, true)
	_line(124, y, text, 16, 320, CHALK, true)
	_line(124, y + 20, Honors.detail(winners[0], _result.keys), 12, 322, LIGHT)

func _draw() -> void:
	if _result.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color("15191cfc"))
	caption(14, 19, "Итоги матча", 20, CHALK, LEFT, true)
	caption(450, 19, _title, 13, LIGHT, RIGHT)
	draw_line(Vector2(12, 37), Vector2(452, 37), DIVIDER)
	if _result.players.is_empty():
		caption(18, 61, "Пока нет результативных действий игроков", 14, LIGHT)
	else:
		var tie: bool = _result.players.size() > 1
		draw_rect(Rect2(12, 44, 440, 50), Color(ORANGE, 0.07))
		_leader(58, "Наравне" if tie else "Игрок матча", _result.players, ORANGE)
	_line(18, 108, _result.reason, 12, 432, LIGHT)
	if not _result.me.is_empty():
		caption(18, 133, "Ваш вклад", 12, BLUE, LEFT, true)
		_line(124, 133, Honors.detail(_result.me, _result.keys), 12, 322, CHALK)
	if not _result.bots.is_empty():
		draw_line(Vector2(12, 151), Vector2(452, 151), DIVIDER)
		_leader(166, "Среди ботов", _result.bots, LIGHT)
	panel_button(_boxes.back, "К таблице", false, _buttons.held == 0, 13)
	if _buttons.focus >= 0:
		draw_rect(_boxes[_keys[_buttons.focus]].grow(-1), ORANGE, false, 1)
