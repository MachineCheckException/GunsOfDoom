extends "res://logic/arena_canvas.gd"
## Wi-Fi discovery and a private internet room share a nickname. Only an
## explicit press of Create may emit an internet request without a code.
signal requested(nick: String)
signal internet(nickname: String, code: String)
signal canceled
const Rules = preload("res://logic/party_rules.gd")
const Front = preload("res://logic/front_menu.gd")
const Access = preload("res://logic/room_access.gd")
const PROFILE := "user://friends.cfg"
const BOX := Rect2(-154, -100, 308, 200)
const CANCEL := Rect2(-67, 43, 134, 35)
const ENTRY := Rect2(-186, -117, 372, 234)
const FIELD_BOX := Rect2(-170, -41, 340, 36)
const NICK := Rect2(-170, -41, 172, 36)
const CODE := Rect2(10, -41, 160, 36)
const ACTIONS := {
	"nearby": Rect2(-14, -105, 84, 34),
	"internet": Rect2(74, -105, 96, 34),
	"server": Rect2(-170, 1, 340, 32),
	"back": Rect2(-170, 65, 82, 36),
	"create": Rect2(-82, 65, 122, 36),
	"join": Rect2(46, 65, 124, 36),
	"save": Rect2(14, 65, 156, 36),
}
const JOIN := Rect2(-82, 65, 252, 36)
const LAN_KEYS := ["join", "nickname", "back", "nearby", "internet"]
const INTERNET_KEYS := ["join", "nickname", "code", "server", "create", "back", "nearby", "internet"]
const SERVER_KEYS := ["save", "address", "back"]
var input := LineEdit.new()
var code_input := LineEdit.new()
var server_input := LineEdit.new()
var _buttons := Front.Buttons.new()
var _path := ""
var _message := ""
var _room := {}
var _waiting := false
var _remote := false
var _editing_server := false
var _endpoint := ""
var _fields := {"nickname": input, "code": code_input, "address": server_input}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_field(input, "Nickname", "Введите ник", Rules.MAX_NAME, 17)
	_field(code_input, "RoomCode", "6 символов", 24, 17)
	_field(server_input, "RoomServer", "https://rooms.example.com", 280, 14)
	server_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	input.text_submitted.connect(_nickname_submitted)
	code_input.text_submitted.connect(func(_value: String): _join())
	server_input.text_submitted.connect(func(_value: String): _save_server())
	resized.connect(_layout)
	visibility_changed.connect(_visibility)
	_layout()

func _field(field: LineEdit, title: String, placeholder: String, length: int, px: int) -> void:
	field.name = title
	field.max_length = length
	field.placeholder_text = placeholder
	field.select_all_on_focus = true
	field.virtual_keyboard_enabled = true
	field.add_theme_font_override("font", _bold)
	field.add_theme_font_size_override("font_size", px)
	field.add_theme_color_override("font_color", CHALK)
	field.add_theme_color_override("caret_color", ORANGE)
	field.add_theme_color_override("selection_color", Color("3b6386"))
	var box := StyleBoxFlat.new()
	box.bg_color = PLATE
	box.content_margin_left = 10
	box.content_margin_right = 10
	field.add_theme_stylebox_override("normal", box)
	var active := StyleBoxFlat.new()
	active.draw_center = false
	active.border_color = ORANGE
	active.border_width_bottom = 2
	field.add_theme_stylebox_override("focus", active)
	field.text_changed.connect(_editing)
	field.focus_entered.connect(queue_redraw)
	field.focus_exited.connect(queue_redraw)
	add_child(field)

func _default_endpoint() -> String:
	return Access.endpoint(str(ProjectSettings.get_setting("dusk/rooms/endpoint", "")))

func endpoint() -> String:
	return _endpoint

func begin(persist: bool) -> void:
	_path = PROFILE if persist else ""
	_endpoint = _default_endpoint()
	if not _path.is_empty():
		var cfg := ConfigFile.new()
		if cfg.load(_path) == OK:
			if input.text.is_empty():
				input.text = Rules.clean(str(cfg.get_value("player", "nick", "")))
			var custom := Access.endpoint(str(cfg.get_value("rooms", "endpoint", "")))
			if not custom.is_empty():
				_endpoint = custom
	if input.text.is_empty():
		input.text = "Игрок%d" % randi_range(10, 99)
	entry()

func entry(message := "") -> void:
	_form(false, message)

func internet_error(message: String) -> void:
	_form(true, Access.message(message) if Access.ERRORS.has(message) else message)

func _form(remote: bool, message := "") -> void:
	_blur()
	_waiting = false
	_remote = remote
	_editing_server = false
	_room = {}
	_message = message
	_layout()

func wait_for(message: String, state: Dictionary = {}) -> void:
	_blur()
	_waiting = true
	_editing_server = false
	_message = message
	_room = state
	_layout()

func _layout() -> void:
	var center := (size * 0.5).round()
	input.visible = not _waiting and not _editing_server
	code_input.visible = input.visible and _remote
	server_input.visible = _editing_server
	var nick_box := NICK if _remote else FIELD_BOX
	input.position = center + nick_box.position
	input.size = nick_box.size
	code_input.position = center + CODE.position
	code_input.size = CODE.size
	server_input.position = center + FIELD_BOX.position
	server_input.size = FIELD_BOX.size
	_buttons.reset(0)
	queue_redraw()

func _visibility() -> void:
	if not visible:
		_blur()
	_buttons.reset(0)

func _blur() -> void:
	for field: LineEdit in _fields.values():
		if field.is_editing():
			field.unedit()
		if field.has_focus():
			field.release_focus()

func _editing(_value: String) -> void:
	_message = ""
	queue_redraw()

func _edit_server(message := "") -> void:
	_blur()
	_editing_server = true
	_message = message
	server_input.text = _endpoint
	_layout()
	_focus("address")

func _save_server() -> void:
	if not _editing_server or not visible:
		return
	var raw := server_input.text.strip_edges()
	var valid := Access.endpoint(raw)
	if not raw.is_empty() and valid.is_empty():
		_message = "Укажите адрес HTTPS без пути, например https://rooms.example.com"
		queue_redraw()
		return
	_endpoint = valid if not valid.is_empty() else _default_endpoint()
	if not _path.is_empty():
		var cfg := ConfigFile.new()
		cfg.load(_path)
		if not valid.is_empty():
			cfg.set_value("rooms", "endpoint", valid)
		elif cfg.has_section_key("rooms", "endpoint"):
			cfg.erase_section_key("rooms", "endpoint")
		cfg.save(_path)
	_form(true)

func _nickname_submitted(_value: String) -> void:
	if _remote:
		_focus("code")
	else:
		_join()

func _join(create := false) -> void:
	if _waiting or _editing_server or not visible:
		return
	var nick := Rules.clean(input.text)
	if nick.is_empty():
		_message = "Введите ник из букв или цифр"
		queue_redraw()
		return
	var code := ""
	if _remote:
		if not create:
			code = Access.code(code_input.text)
			if code.is_empty():
				_message = Access.message("invalid_code")
				queue_redraw()
				return
		if _endpoint.is_empty():
			_edit_server("Укажите адрес сервера, чтобы играть через интернет")
			return
	_blur()
	input.text = nick
	if not _path.is_empty():
		var cfg := ConfigFile.new()
		cfg.load(_path)
		cfg.set_value("player", "nick", nick)
		cfg.save(_path)
	if _remote:
		if internet.get_connections().is_empty():
			internet_error("unavailable")
			return
		internet.emit(nick, code)
	else:
		requested.emit(nick)

func back() -> void:
	if _focused_field() != "":
		_blur()
	elif _editing_server:
		_form(true)
	else:
		canceled.emit()

func _keys() -> Array:
	if _waiting:
		return ["back"]
	if _editing_server:
		return SERVER_KEYS
	return INTERNET_KEYS if _remote else LAN_KEYS

func button(what: String) -> Rect2:
	if what not in _keys():
		return Rect2()
	if what in _fields:
		return _fields[what].get_rect()
	var rect: Rect2 = CANCEL if _waiting else ACTIONS[what]
	if what == "join" and not _remote:
		rect = JOIN
	return Rect2((size * 0.5).round() + rect.position, rect.size)

func _target(pos: Vector2) -> int:
	var keys := _keys()
	for i in keys.size():
		if keys[i] not in _fields and button(keys[i]).has_point(pos):
			return i
	return Front.Buttons.NONE

func _focused_field() -> String:
	for key: String in _fields:
		if _fields[key].has_focus():
			return key
	return ""

func _focus(key: String) -> void:
	_blur()
	_buttons.reset(_keys().find(key))
	if key in _fields:
		var field: LineEdit = _fields[key]
		field.grab_focus()
		field.edit()
	queue_redraw()

func _activate(key: String) -> void:
	match key:
		"nearby", "internet": _form(key == "internet")
		"join", "create": _join(key == "create")
		"server": _edit_server()
		"save": _save_server()
		"back":
			_blur()
			back()
		_: _focus(key)

func _key(event: InputEventKey) -> void:
	if not event.pressed or event.echo:
		return
	var code := event.physical_keycode if event.physical_keycode else event.keycode
	var field := _focused_field()
	var keys := _keys()
	if code == KEY_ESCAPE:
		back()
	elif _buttons._pointer != Front.Buttons.NONE:
		return
	elif _waiting:
		return
	elif code == KEY_TAB or (field.is_empty() and code in [KEY_UP, KEY_DOWN]):
		var index := keys.find(field) if not field.is_empty() else maxi(_buttons.focus, 0)
		var prev := code == KEY_UP or (code == KEY_TAB and event.shift_pressed)
		_focus(keys[posmod(index + (-1 if prev else 1), keys.size())])
	elif not field.is_empty():
		# Let LineEdit process text, clipboard shortcuts, cursor movement and Enter.
		return
	elif not _editing_server and code in [KEY_LEFT, KEY_RIGHT]:
		_form(code == KEY_RIGHT)
	elif code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_activate(keys[maxi(0, _buttons.focus)])
	else:
		return
	get_viewport().set_input_as_handled()

func handle(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		_key(event)
		return
	if event is InputEventScreenTouch and event.pressed and not event.canceled \
			and _buttons._pointer == Front.Buttons.NONE:
		# Mouse emulation is disabled for multi-touch. Explicitly enter editing
		# so the native keyboard also opens on a second tap.
		for key: String in _fields:
			if button(key).has_point(event.position):
				_focus(key)
				return
	var keys := _keys()
	var hit := _buttons.handle(event, self, _target, keys.size())
	if hit >= 0:
		_activate(keys[hit])

func _button(key: String, title: String, primary := false) -> void:
	var index := _keys().find(key)
	var rect := button(key)
	rect.position -= (size * 0.5).round()
	var active: bool = _buttons.held == index or (_buttons.focus == index and _focused_field().is_empty())
	if key in ["nearby", "internet"]:
		draw_rect(rect, PRESSED if active else PLATE)
		if primary:
			draw_rect(Rect2(rect.position.x, rect.end.y - 2, rect.size.x, 2), ORANGE)
		caption(rect.get_center().x, rect.get_center().y - 1, title, 14, ORANGE if primary else CHALK, MID, true)
		return
	panel_button(rect, title, primary, active)

func _short_address() -> String:
	if _endpoint.is_empty():
		return "Указать адрес"
	if measure(_endpoint, 12) <= 246:
		return _endpoint
	# Keep the domain and port visible even for a long subdomain.
	var tail := _endpoint.right(34)
	while measure("…" + tail, 12) > 246:
		tail = tail.substr(1)
	return "…" + tail

func _hint(default_text: String) -> void:
	var text := _message if not _message.is_empty() else default_text
	var ink := LIGHT if _message.is_empty() else DANGER
	var y := 48 if _remote and not _editing_server else 29
	if measure(text, 12) <= 340:
		caption(-170, y, text, 12, ink)
	else:
		draw_multiline_string(_medium, Vector2(-170, y - 3), text, LEFT, 340, 11, 2, ink,
				TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)

func _draw_form() -> void:
	draw_rect(ENTRY, Color("15191cfa"))
	_button("back", "Назад")
	if _editing_server:
		caption(-170, -87, "Сервер комнат", 21, CHALK, LEFT, true)
		caption(-170, -55, "Адрес сервера", 13, LIGHT)
		_hint("Оставьте поле пустым, чтобы вернуть адрес по умолчанию")
		_button("save", "Сохранить", true)
		return
	caption(-170, -87, "С друзьями", 21, CHALK, LEFT, true)
	_button("nearby", "Рядом", not _remote)
	_button("internet", "Интернет", _remote)
	caption(-170, -55, "Ваш ник", 13, LIGHT)
	caption(-7 if _remote else 170, -55, "%d/%d" % [input.text.length(), Rules.MAX_NAME], 11, LIGHT, RIGHT)
	if not _remote:
		_hint("Подключитесь к одной сети Wi-Fi")
		_button("join", "Войти в лобби", true)
		return
	caption(10, -55, "Код комнаты", 13, LIGHT)
	_button("server", "")
	caption(-160, 17, "Сервер", 12, LIGHT)
	caption(141, 17, _short_address(), 12, CHALK, RIGHT)
	stroke(Vector2(155, 17), [Vector2(-2, -4), Vector2(2, 0), Vector2(-2, 4)], LIGHT, 1.6)
	_hint("Создайте комнату или введите код от ведущего")
	_button("create", "Создать")
	_button("join", "Войти", true)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform((size * 0.5).round())
	if not _waiting:
		_draw_form()
		return
	draw_rect(BOX, Color("15191cfa"))
	var counting: bool = _room.get("phase", -1) == Rules.COUNTDOWN
	if counting or _room.get("phase", -1) == Rules.LIVE:
		var me := Rules.player(_room, _room.you)
		var solo: bool = _room.rules.mode == Rules.FFA
		var red: bool = me.slot < Front.Wire.TEAM_SIZE
		var title := "Каждый за себя" if solo else ("Красные" if red else "Жёлтые")
		if Rules.co_op(_room.rules) or Rules.infection(_room.rules) or Rules.jugger(_room.rules) \
				or Rules.scenario(_room.rules) == Rules.ROYALE:
			title = Rules.title(Rules.scenario(_room.rules))
		caption(0, -72, title, 19, ORANGE if solo else (Color("ff7975") if red else Color("ffdb39")), MID, true)
		caption(0, -24, str(_room.seconds) if counting else "В бой", 46, CHALK, MID, true)
		var target := "До %d убийств" % _room.rules.limit if _room.rules.limit else "По времени"
		if Rules.scenario(_room.rules) == Rules.ROYALE:
			target = "Подберите оружие. Останьтесь последним"
		elif Rules.scenario(_room.rules) == Rules.MISSION:
			target = "Найдите предохранитель и включите два пульта"
		elif Rules.co_op(_room.rules):
			target = "Пять волн   ·   поднимайте союзников"
		elif Rules.infection(_room.rules):
			target = "Разбегайтесь за 8 секунд"
		elif Rules.jugger(_room.rules) or Rules.scenario(_room.rules) == Rules.HUNT:
			target = "До %d очков" % _room.rules.limit
		elif Rules.scenario(_room.rules) == Rules.RELAY:
			target = "Два круга   ·   стреляйте по очереди"
		elif Rules.chamber(_room.rules):
			target = "Три жизни"
		if _room.rules.minutes:
			target += "      %d мин" % _room.rules.minutes
		caption(0, 17, target, 13, LIGHT, MID)
	else:
		caption(0, -34, "С друзьями", 23, CHALK, MID, true)
		caption(0, 0, _message, 15, LIGHT, MID)
	var exit_match := not _room.is_empty() or _message.begins_with("Восстанавливаем")
	panel_button(CANCEL, "Выйти" if exit_match else "Отменить", false, _buttons.held == 0)
