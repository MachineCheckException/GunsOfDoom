extends "res://logic/pixel_canvas.gd"
## Four short pages fit the same 480 x 270 canvas as the rest of the game.
## Presses commit on release, so a drag across a row cannot change a choice.
signal closed
signal edit_hud
const Options = preload("res://logic/arena_options.gd")
const TABS := ["УПРАВЛЕНИЕ", "ИНТЕРФЕЙС", "ЭКРАН", "ЗВУК"]
const LABELS := {
	"restore": ["ВЕРНУТЬ ПРИЦЕЛ", "ПОСЛЕ ПЕРЕЗАРЯДКИ ПРИ СТРЕЛЬБЕ В ПРИЦЕЛ"],
	"touch": ["ЧУВСТВИТЕЛЬНОСТЬ", "СКОРОСТЬ ПОВОРОТА ПРИ КАСАНИИ"],
	"mouse": ["ЧУВСТВИТЕЛЬНОСТЬ", "СКОРОСТЬ МЫШИ БЕЗ ПРИЦЕЛА"],
	"ads": ["ПРИЦЕЛИВАНИЕ", "ЧУВСТВИТЕЛЬНОСТЬ В ПРИЦЕЛЕ"],
	"invert": ["ИНВЕРСИЯ ПО Y", "ИЗМЕНИТЬ НАПРАВЛЕНИЕ ПО ВЕРТИКАЛИ"],
	"damage": ["ЦИФРЫ УРОНА", "УРОН И ЧАСТЬ ТЕЛА ПРИ ПОПАДАНИИ"],
	"threat": ["УКАЗАТЕЛЬ УРОНА", "ОТКУДА ПО ВАМ СТРЕЛЯЮТ"],
	"dot": ["ЦВЕТ ПРИЦЕЛА", "ЦЕНТРАЛЬНАЯ ТОЧКА И ОПТИКА"],
	"stats": ["СТАТИСТИКА", "ЧАСТОТА КАДРОВ И КАЧЕСТВО СВЯЗИ"],
	"fps": ["ЛИМИТ FPS", "МАКСИМУМ КАДРОВ В СЕКУНДУ"],
	"scale": ["КАЧЕСТВО 3D", "МАСШТАБ 3D БЕЗ ПОТЕРИ ЧЁТКОСТИ HUD"],
	"palette": ["РЕТРО-ПАЛИТРА", "ОГРАНИЧИТЬ ПАЛИТРУ ДО 256 ЦВЕТОВ"],
	"opacity": ["ЯРКОСТЬ КНОПОК", "НЕПРОЗРАЧНОСТЬ КНОПОК В БОЮ"],
	"fullscreen": ["ПОЛНЫЙ ЭКРАН", "ПЕРЕКЛЮЧИТЬ РЕЖИМ ОКНА"],
	"sound": ["ЗВУК В ИГРЕ", "ВКЛЮЧИТЬ ВСЕ ЗВУКИ"],
	"gun": ["ВЫСТРЕЛЫ", "ГРОМКОСТЬ СВОЕГО И ЧУЖОГО ОРУЖИЯ"],
	"step": ["ШАГИ", "ХОДЬБА И ПРИЗЕМЛЕНИЯ"],
	"effects": ["ЭФФЕКТЫ", "ПЕРЕЗАРЯДКИ И ЗВУКИ ПОПАДАНИЙ"]
}
const NONE := -1
const POINTER := -2
const DONE := 8
const RESET := 9
const EDIT := 10
const ROW := 12
const PANEL := Vector2(448, 250)
const FILL := Color("172632")
const SOFT := Color("28414c")
var page := 0
var _focus := 0
var _id := NONE
var _pressed := NONE
var _start := Vector2.ZERO
var _confirm := false
var _save_failed := false
var _game
var _prefs: Options

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_cancel_touch)
	visibility_changed.connect(_cancel_touch)

func begin(game) -> void:
	_game = game
	_prefs = game.options
	_focus = 0
	_confirm = false
	_cancel_touch()

func _cancel_touch() -> void:
	_id = NONE
	_pressed = NONE
	queue_redraw()

func _origin() -> Vector2:
	return ((size - PANEL) * 0.5).round()

func rect(action: int) -> Rect2:
	if action == DONE:
		return Rect2(329, 210, 108, 32)
	if action == RESET:
		return Rect2(200, 210, 123, 32)
	if action == EDIT:
		return Rect2(11, 210, 183, 32)
	if action < TABS.size():
		return Rect2(11 + action * 107, 34, 105, 30)
	return Rect2(11, 69 + (action - ROW) * 35, 426, 33)

func _key(row: int) -> String:
	return _prefs.rows(page)[row]

func _target(pos: Vector2) -> int:
	for tab in TABS.size():
		if rect(tab).has_point(pos):
			return tab
	for row in 4:
		if rect(ROW + row).has_point(pos):
			return ROW + row
	for action: int in [DONE, RESET, EDIT]:
		if rect(action).has_point(pos):
			return action
	return NONE

func _adjust(row: int, step: int) -> void:
	_focus = row
	_confirm = false
	var key := _key(row)
	var index := wrapi(_prefs.values[key] + step, 0, Options.CHOICES[key].size())
	_save_failed = not _prefs.change(_game, key, index)
	queue_redraw()

func _activate(id: int, x := 400.0) -> void:
	if id == NONE:
		return
	if id != RESET:
		_confirm = false
	if id < TABS.size():
		page = id
		_focus = 0
	elif id == DONE:
		closed.emit()
	elif id == EDIT:
		edit_hud.emit()
	elif id == RESET:
		if _confirm:
			_save_failed = not _prefs.reset_page(_game, page)
		_confirm = not _confirm
	elif id >= ROW:
		_adjust(id - ROW, -1 if x >= 264 and x < 320 else 1)
	queue_redraw()

func _point(id: int, pos: Vector2, down: bool) -> void:
	var local := pos - _origin()
	if down and _id == NONE:
		_id = id
		_start = local
		_pressed = _target(local)
		queue_redraw()
	elif not down and _id == id:
		var action := _pressed
		_cancel_touch()
		if action == _target(local) and _start.distance_to(local) <= 24.0:
			_activate(action, local.x)

func handle(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.canceled:
			if event.index == _id:
				_cancel_touch()
		else:
			_point(event.index, event.position, event.pressed)
	elif event is InputEventScreenDrag and event.index == _id:
		if _start.distance_to(event.position - _origin()) > 24.0:
			_cancel_touch()
	elif event is InputEventMouseMotion and _id == POINTER:
		if _start.distance_to(event.position - _origin()) > 24.0:
			_cancel_touch()
	elif event is InputEventMouseButton and not _game.mobile and event.button_index == MOUSE_BUTTON_LEFT:
		_point(POINTER, event.position, event.pressed)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		_cancel_touch()
		match key:
			KEY_ESCAPE, KEY_F1: closed.emit()
			KEY_TAB: _activate(wrapi(page + (-1 if event.shift_pressed else 1), 0, 4))
			KEY_1, KEY_2, KEY_3, KEY_4: _activate(key - KEY_1)
			KEY_UP, KEY_W: _focus = wrapi(_focus - 1, 0, 4)
			KEY_DOWN, KEY_S: _focus = wrapi(_focus + 1, 0, 4)
			KEY_LEFT, KEY_A: _adjust(_focus, -1)
			KEY_RIGHT, KEY_D, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _adjust(_focus, 1)
			KEY_H: _activate(EDIT)
			KEY_R: _activate(RESET)
		queue_redraw()

func _chevron(x: int, y: int, side: int) -> void:
	for i in 5:
		bar(x + side * i, y - 4 + i, 2, 2, PAPER)
		bar(x + side * i, y + 4 - i, 2, 2, PAPER)

func _choice(index: int) -> void:
	var key := _key(index)
	var box := rect(ROW + index)
	var y := int(box.position.y)
	var active: bool = _pressed == ROW + index or (not _game.mobile and _focus == index)
	draw_rect(box, SOFT if active else FILL)
	if active:
		bar(11, y, 3, 33, AQUA)
	label(23, y + 4, LABELS[key][0], PAPER, 2)
	label(23, y + 21, LABELS[key][1], MUTED)
	var value: int = _prefs.values[key]
	if Options.CHOICES[key] == Options.TOGGLE:
		var ink := AQUA if value else MUTED
		label(342, y + 10, "ВКЛ" if value else "ВЫКЛ", ink, 2)
		bar(398, y + 9, 29, 15, Color(ink, 0.38))
		bar(414 if value else 400, y + 11, 11, 11, ink)
	else:
		bar(272, y + 2, 34, 29, Color(DARK, 0.64))
		bar(400, y + 2, 34, 29, Color(DARK, 0.64))
		_chevron(290, y + 16, -1)
		_chevron(414, y + 16, 1)
		var ink: Color = Options.TINT[value] if key == "dot" else GOLD
		centered(353, y + 10, _prefs.display(key), ink, 2)

func _draw() -> void:
	if not _prefs:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("050b12b8"))
	draw_set_transform(_origin())
	draw_rect(Rect2(Vector2.ZERO, PANEL), DARK)
	bar(0, 0, 448, 2, AQUA)
	for i in 3:
		bar(13, 10 + i * 6, 18, 2, AQUA)
		bar(16 if i != 1 else 24, 9 + i * 6, 4, 4, AQUA)
	label(41, 10, "НАСТРОЙКИ", PAPER, 2)
	var live: bool = _game.online and not _game.bot_mode
	var status := "БОЙ ПРОДОЛЖАЕТСЯ" if live else ("ПАУЗА" if _game.mobile else "TAB   /   СТРЕЛКИ   /   ESC")
	if _game._settings_from == _game.Mode.TITLE:
		status = "DUSK RELAY"
	if _save_failed:
		status = "НЕ УДАЛОСЬ СОХРАНИТЬ"
	label(435 - status.length() * 6, 14, status, CORAL if _save_failed else (GOLD if live else MUTED))
	for tab in TABS.size():
		var box := rect(tab)
		var selected := page == tab
		draw_rect(box, AQUA if selected else (SOFT if _pressed == tab else FILL))
		centered(int(box.get_center().x), 46, TABS[tab], DARK if selected else PAPER)
	for row in 4:
		_choice(row)
	for action: int in [EDIT, RESET, DONE]:
		var box := rect(action)
		var fill := AQUA if action == DONE else (SOFT if action == EDIT else FILL)
		draw_rect(box, fill.lightened(0.18) if _pressed == action else fill)
		var title := "НАСТРОИТЬ HUD" if action == EDIT else ("ГОТОВО" if action == DONE else ("ПОДТВЕРДИТЬ" if _confirm else "СБРОС ВКЛАДКИ"))
		var ink := DARK if action == DONE else (CORAL if _confirm and action == RESET else PAPER)
		centered(int(box.get_center().x), 220 if action != RESET else 223, title, ink, 1 if action == RESET else 2)
