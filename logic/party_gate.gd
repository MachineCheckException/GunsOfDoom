extends "res://logic/arena_canvas.gd"
## The first player opens the room. All other phones use the same entry.
signal requested(nick: String)
signal canceled
const Rules = preload("res://logic/party_rules.gd")
const Front = preload("res://logic/front_menu.gd")
const PROFILE := "user://friends.cfg"
const BOX := Rect2(-154, -100, 308, 200)
const FIELD_BOX := Rect2(-132, -34, 264, 36)
const JOIN := Rect2(-25, 40, 157, 36)
const BACK := Rect2(-132, 40, 101, 36)
const CANCEL := Rect2(-67, 43, 134, 35)
var input := LineEdit.new()
var _buttons := Front.Buttons.new()
var _path := ""
var _message := ""
var _room := {}
var _waiting := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	input.name = "Nickname"
	input.max_length = Rules.MAX_NAME
	input.placeholder_text = "Введите ник"
	input.select_all_on_focus = true
	input.virtual_keyboard_enabled = true
	input.add_theme_font_override("font", _bold)
	input.add_theme_font_size_override("font_size", 17)
	input.add_theme_color_override("font_color", CHALK)
	input.add_theme_color_override("caret_color", ORANGE)
	input.add_theme_color_override("selection_color", Color("3b6386"))
	var box := StyleBoxFlat.new()
	box.bg_color = PLATE
	box.content_margin_left = 10
	box.content_margin_right = 10
	input.add_theme_stylebox_override("normal", box)
	var active := StyleBoxFlat.new()
	active.draw_center = false
	active.border_color = ORANGE
	active.border_width_bottom = 2
	input.add_theme_stylebox_override("focus", active)
	input.text_submitted.connect(func(_value: String): _join())
	input.text_changed.connect(_editing)
	input.focus_entered.connect(queue_redraw)
	input.focus_exited.connect(queue_redraw)
	add_child(input)
	resized.connect(_layout)
	visibility_changed.connect(_visibility)
	_layout()

func begin(persist: bool) -> void:
	_path = PROFILE if persist else ""
	if input.text.is_empty() and not _path.is_empty():
		var cfg := ConfigFile.new()
		if cfg.load(_path) == OK:
			input.text = Rules.clean(str(cfg.get_value("player", "nick", "")))
	if input.text.is_empty():
		input.text = "Игрок%d" % randi_range(10, 99)
	entry()

func entry(message := "") -> void:
	_waiting = false
	_room = {}
	_message = message
	input.show()
	_buttons.reset(0)
	queue_redraw()

func wait_for(message: String, state: Dictionary = {}) -> void:
	_blur()
	input.hide()
	_waiting = true
	_message = message
	_room = state
	_buttons.reset()
	queue_redraw()

func _layout() -> void:
	input.position = (size * 0.5).round() + FIELD_BOX.position
	input.size = FIELD_BOX.size
	_buttons.reset(0)
	queue_redraw()

func _visibility() -> void:
	if not visible:
		_blur()
	_buttons.reset(0)

func _blur() -> void:
	if input.is_editing():
		input.unedit()
	if input.has_focus():
		input.release_focus()

func _editing(_value: String) -> void:
	_message = ""
	queue_redraw()

func _join() -> void:
	if _waiting or not visible:
		return
	var nick := Rules.clean(input.text)
	if nick.is_empty():
		_message = "Введите ник из букв или цифр"
		queue_redraw()
		return
	_blur()
	input.text = nick
	if not _path.is_empty():
		var cfg := ConfigFile.new()
		cfg.set_value("player", "nick", nick)
		cfg.save(_path)
	requested.emit(nick)

func back() -> void:
	if input.has_focus():
		_blur()
	else:
		canceled.emit()

func button(what: String) -> Rect2:
	var rect := JOIN if what == "join" else (CANCEL if _waiting else BACK)
	return Rect2((size * 0.5).round() + rect.position, rect.size)

func _target(pos: Vector2) -> int:
	if button("back").has_point(pos):
		return 1
	if not _waiting and button("join").has_point(pos):
		return 0
	return Front.Buttons.NONE

func handle(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
			back()
			return
		if input.has_focus():
			return
		if not _waiting and (event.keycode == KEY_TAB or event.physical_keycode == KEY_TAB):
			input.grab_focus()
			input.edit()
			get_viewport().set_input_as_handled()
			return
		if _waiting:
			return
	if not _waiting and event is InputEventScreenTouch and event.pressed and not event.canceled \
			and input.get_rect().has_point(event.position):
		# Mouse emulation is disabled for multi-touch. Explicitly enter editing
		# so the native keyboard also opens on a second tap.
		input.grab_focus()
		input.edit()
		return
	var hit := _buttons.handle(event, self, _target, 2)
	if hit == 1:
		_blur()
		canceled.emit()
	elif hit == 0:
		_join()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform((size * 0.5).round())
	draw_rect(BOX, Color("15191cfa"))
	if _waiting:
		var counting: bool = _room.get("phase", -1) == Rules.COUNTDOWN
		if counting or _room.get("phase", -1) == Rules.LIVE:
			var me := Rules.player(_room, _room.you)
			var solo: bool = _room.rules.mode == Rules.FFA
			var red: bool = me.slot < Front.Wire.TEAM_SIZE
			var title := "Каждый за себя" if solo else ("Красные" if red else "Жёлтые")
			caption(0, -72, title, 19, ORANGE if solo else (Color("ff7975") if red else Color("ffdb39")), MID, true)
			caption(0, -24, str(_room.seconds) if counting else "В бой", 46, CHALK, MID, true)
			var target := "До %d убийств" % _room.rules.limit if _room.rules.limit else "По времени"
			if _room.rules.minutes:
				target += "      %d мин" % _room.rules.minutes
			caption(0, 17, target, 13, LIGHT, MID)
		else:
			caption(0, -34, "С друзьями", 23, CHALK, MID, true)
			caption(0, 0, _message, 15, LIGHT, MID)
		panel_button(CANCEL, "Выйти" if not _room.is_empty() else "Отменить", false, _buttons.held == 1)
		return
	caption(-132, -76, "С друзьями", 21, CHALK, LEFT, true)
	caption(-132, -48, "Ваш ник", 13, LIGHT)
	caption(132, -48, "%d/%d" % [input.text.length(), Rules.MAX_NAME], 11, LIGHT, RIGHT)
	var msg := _message if not _message.is_empty() else "Подключитесь к одной сети Wi-Fi"
	caption(-132, 19, msg, 11 if measure(msg, 12) > 262 else 12, DANGER if not _message.is_empty() else LIGHT)
	panel_button(BACK, "Назад", not input.has_focus() and _buttons.focus == 1, _buttons.held == 1)
	panel_button(JOIN, "Войти в лобби", _buttons.focus != 1, _buttons.held == 0)
