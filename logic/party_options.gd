extends "res://logic/arena_canvas.gd"
## Edit a private draft. The lobby is updated only by the next authoritative
## room snapshot, even after Apply. Guests can inspect the same pages.
signal applied(rules: Dictionary)
signal canceled
const Rules = preload("res://logic/party_rules.gd")
const Labels = preload("res://logic/party_labels.gd")
const Budget = preload("res://logic/charge_budget.gd")
const Catalog = preload("res://logic/device_catalog.gd")
const Guns = preload("res://logic/ballistics.gd")
const Menu = preload("res://logic/front_menu.gd")
const MATCH := "match"
const FREE := 3
const FIXED := 1
const GROUP := 2
const ROTATION := 4
const PAGES := {"match": "Матч", "bots_page": "Боты", "guns": "Оружие", "combat": "Бой", "rounds": "Серия"}
const FIELDS := {
	MATCH: ["arena", "mode", "size", "minutes", "limit"],
	"bots_page": ["bots", "skill", "bot_limit"],
	"guns": ["arsenal", "kit", "allowed_mask", "single_primary", "shields", "cash"],
	"combat": ["devices", "friendly_fire", "auto_fire", "headshots"],
	"rounds": ["series"]
}
const TITLES := {"arena": "Карта", "mode": "Формат", "size": "Места", "minutes": "Время",
	"limit": "Лимит убийств", "bots": "Свободные места", "skill": "Сложность", "bot_limit": "Максимум ботов",
	"arsenal": "Выдача", "kit": "Оружие на старте", "allowed_mask": "Доступно оружия",
	"single_primary": "Один основной ствол", "shields": "Щиты", "cash": "Очки на старте",
	"headshots": "Только в голову", "friendly_fire": "Огонь по своим", "auto_fire": "Автоогонь", "devices": "Снаряжение",
	"series": "Формат серии"}
const DEFAULTS := {"arena": 0, "skill": 1, "bot_limit": 0, "arsenal": 0, "kit": 1,
	"allowed_mask": Guns.GROUP_MASK, "single_primary": false, "shields": true, "headshots": false,
	"friendly_fire": false, "auto_fire": false, "series": 0, "devices": false}
const ARSENAL := ["Магазин", "Фиксированный", "Набор оружия", "Тренировка"]
const SERIES := {0: "Один матч", 2: "До двух побед", 3: "До трёх побед", ROTATION: "Смена пар"}
const GROUPS := {"Все": Guns.GROUP_MASK, "Винтовки": [1, 4, 9, 11, 12], "Пистолеты": [5, 8, 13],
	"Дробовики": [2, 10], "Пулемёты": [3, 6]}
const ROW := 34
const TABS := 111
var _buttons := Menu.Buttons.new()
var _rules := {}
var _draft := {}
var _count := 0
var _editing := false
var _page := MATCH
var _choosing := false
var _before_mask := Guns.GROUP_MASK
var _maps := false
var _keys: Array[String] = []
var _boxes: Dictionary[String, Rect2] = {}
var _fields: Array[String] = []
var _tabs: Array[String] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	size = Vector2(464, 252)
	hide()

func place(at: Vector2, factor: float) -> void:
	position = at
	scale = Vector2.ONE * factor
	_buttons.reset()
	queue_redraw()

func begin(r: Dictionary, host: bool, count: int) -> void:
	_rules = r.duplicate()
	_draft = r.duplicate()
	_count = count
	_editing = host and Rules.scenario(r) == Rules.CLASSIC
	_page = MATCH
	_choosing = false
	_maps = false
	show()
	_layout()

func sync(r: Dictionary, host: bool, count: int) -> void:
	if not visible:
		return
	if r != _rules or _editing != (host and Rules.scenario(r) == Rules.CLASSIC):
		begin(r, host, count)
	elif count != _count:
		_count = count
		_layout()

func back() -> void:
	if _maps:
		_maps = false
		_layout("arena")
	elif _choosing:
		_assign(_draft, "allowed_mask", _before_mask)
		_choosing = false
		_layout("allowed_mask")
	else:
		canceled.emit()

static func arsenal_label(r: Dictionary) -> String:
	var fixed := Labels.loadout(r)
	return fixed if not fixed.is_empty() else ARSENAL[r.get("arsenal", 0)]

static func _assign(r: Dictionary, key: String, value: Variant) -> void:
	if DEFAULTS.has(key) and DEFAULTS[key] == value:
		r.erase(key)
	else:
		r[key] = value

# Used both by the six quick controls and this draft. Remove dependent values
# when the setting that enabled them is turned off.
static func normalize(r: Dictionary) -> void:
	if r.mode == Rules.FFA and Rules.scenario(r) == Rules.CLASSIC:
		r.bots = false
		r.erase("friendly_fire")
	if not r.bots:
		r.erase("skill")
		r.erase("bot_limit")
	elif r.get("bot_limit", 0) > Rules.capacity(r):
		r.bot_limit = Rules.capacity(r)
	var arsenal: int = r.get("arsenal", 0)
	if arsenal != GROUP:
		r.erase("allowed_mask")
	if arsenal != FIXED:
		r.erase("kit")
	else:
		r.erase("single_primary")
		r.erase("shields")
	if arsenal in [FIXED, FREE] or r.get("headshots", false):
		r.erase("devices")
	if arsenal in [FIXED, FREE]:
		r.cash = 0
	if arsenal == FREE:
		r.erase("series")

func _include(key: String) -> bool:
	if DEFAULTS.has(key) and key not in Rules.OPTIONS:
		return false
	var arsenal: int = _draft.get("arsenal", 0)
	match key:
		"bots": return _draft.mode == Rules.TEAMS or Rules.scenario(_draft) != Rules.CLASSIC
		"bot_limit", "skill": return _draft.bots and not Rules.scenario(_draft)
		"friendly_fire": return _draft.mode == Rules.TEAMS
		"devices": return Rules.shop_enabled(_draft) and arsenal not in [FIXED, FREE] and not Rules.heads(_draft)
		"kit": return arsenal == FIXED
		"allowed_mask": return arsenal == GROUP
		"single_primary", "shields": return arsenal != FIXED and Rules.shop_enabled(_draft)
		"cash": return arsenal not in [FIXED, FREE] and Rules.shop_enabled(_draft)
		"series": return arsenal != FREE and Rules.scenario(_draft) == Rules.CLASSIC
		"arsenal": return true
	return true

func _choice(key: String) -> Array:
	match key:
		"mode": return [Rules.TEAMS, Rules.FFA]
		"size": return Rules.sizes(_draft.mode)
		"minutes": return Rules.MINUTES
		"limit": return Rules.LIMITS
		"cash": return Rules.CASH
		"arena": return range(Rules.Options.ARENAS.size()).filter(func(id): return Rules.arena_capacity(id) > 0)
		"skill": return [0, 1, 2]
		"bot_limit": return range(0, Rules.capacity(_draft) + 1)
		"arsenal":
			var modes := [0]
			if "kit" in Rules.OPTIONS:
				modes.append(FIXED)
			if "allowed_mask" in Rules.OPTIONS:
				modes.append(GROUP)
			modes.append(FREE)
			return modes
		"kit": return range(1, Guns.WEAPON_COUNT + 1)
		"series": return SERIES.keys()
	return [false, true]

func _get_value(key: String) -> Variant:
	if key == "single_primary":
		return Rules.single_primary(_draft)
	if key == "headshots":
		return Rules.heads(_draft)
	if key == "cash" and Rules.charge(_draft):
		return Budget.OPENING
	if key == "devices" and not _editing:
		return not Catalog.available(_draft).is_empty()
	return _draft.get(key, DEFAULTS.get(key))

func _value(key: String) -> String:
	var value: Variant = _get_value(key)
	match key:
		"arena": return Rules.arena_title(Rules.arena(_draft))
		"mode": return Labels.format_name(_draft)
		"size": return Labels.places(_draft)
		"minutes": return Labels.duration(_draft)
		"limit": return Labels.goal(_draft) if Rules.scenario(_draft) else (str(value) if value else "Без лимита")
		"bots": return "Противники" if Rules.co_op(_draft) else ("Заполнить" if value else "Без ботов")
		"skill": return ["Легко", "Обычно", "Сложно"][value]
		"bot_limit": return str(value) if value else "Без ограничений"
		"arsenal": return ARSENAL[value] if _editing or _draft.has("arsenal") else arsenal_label(_draft)
		"kit": return Guns.weapon_name(value)
		"allowed_mask":
			var count := 0
			for i in Guns.GROUP_COUNT:
				count += (value >> i) & 1
			return "%d из %d" % [count, Guns.GROUP_COUNT]
		"series": return SERIES[value]
		"auto_fire": return "Разрешён" if value else "Запрещён"
	if value is bool:
		return "Да" if value else "Нет"
	return str(value)

func _issue() -> String:
	if not _editing:
		return ""
	if _count > Rules.capacity(_draft):
		return "Не хватает мест для %d игроков" % _count
	var arena := Rules.arena(_draft)
	var max_size := Rules.arena_capacity(arena)
	if Rules.capacity(_draft) > max_size:
		return "%s вмещает до %d игроков" % [Rules.arena_title(arena), max_size]
	if _draft.get("series") == ROTATION and (_count != 4 or _draft.mode != Rules.TEAMS or _draft.size != 2 or _draft.bots):
		return "Для пар нужны четверо и 2×2 без ботов"
	if _draft.get("allowed_mask", 1) == 0:
		return "Выберите хотя бы один ствол"
	if _draft.minutes + _draft.limit == 0:
		return "Нужен таймер или лимит убийств"
	if _draft.get("headshots", false):
		var arsenal: int = _draft.get("arsenal", 0)
		if arsenal == FIXED and _draft.get("kit", 1) in [Guns.BLADE, Guns.HAMMER]:
			return "Для попаданий в голову смените оружие"
		if arsenal == GROUP and not (_draft.get("allowed_mask", Guns.GROUP_MASK) & Guns.SHOP_MASK):
			return "Добавьте оружие для попаданий в голову"
	if not Rules.valid(_draft):
		return "Эти правила несовместимы"
	return ""

func _hint() -> String:
	match _page:
		"match":
			if Rules.scenario(_draft):
				return Labels.note(_draft)
			var name := Rules.arena_title(Rules.arena(_draft))
			return "%s · до %d игроков" % [name, Rules.arena_capacity(Rules.arena(_draft))]
		"guns":
			match _draft.get("arsenal", 0):
				FREE: return "Покупки бесплатны. Матч вне серии."
				FIXED: return "Без магазина и щитов"
				GROUP: return "Нажмите на число стволов для выбора"
			if not Rules.shop_enabled(_draft):
				return "Выдачу определяет режим"
			return "Покупка за заработанные очки"
		"bots_page":
			if Rules.co_op(_draft):
				return "Все игроки в одном отряде"
			if not _draft.bots:
				return "Свободные места останутся пустыми"
			var bots: int = _draft.get("bot_limit", 0)
			return "Сейчас ботов  %d" % mini(bots if bots else 60, maxi(0, Rules.capacity(_draft) - _count))
		"combat": return "Одинаково для всех игроков"
		"rounds": return "Победы в серии считаются отдельно"
	return ""

func _change(key: String, direction: int) -> void:
	if not _editing:
		return
	var choices := _choice(key)
	var index := posmod(choices.find(_get_value(key)) + direction, choices.size())
	var seats := Rules.capacity(_draft)
	_assign(_draft, key, choices[index])
	if key == "mode":
		_draft.bots = false
		for option in Rules.sizes(_draft.mode):
			_draft.size = option
			if Rules.capacity(_draft) >= seats:
				break
	normalize(_draft)
	_layout(key)

func _add(key: String, box: Rect2, enabled := true) -> void:
	_boxes[key] = box
	if enabled:
		_keys.append(key)

func _layout(focus := "") -> void:
	_boxes.clear()
	_keys.clear()
	_fields.clear()
	_tabs.clear()
	if _maps:
		var arenas := _choice("arena")
		for i in arenas.size():
			_add("map%d" % arenas[i], Rect2(10 + (i % 2) * 225, 36 + (i / 2) * ROW, 219, ROW - 2))
	elif _choosing:
		var col := 0
		for title: String in GROUPS:
			_add(title, Rect2(10 + col * 90, 37, 84, ROW), _editing)
			col += 1
		for i in Guns.GROUP_COUNT:
			_add(str(i + 1), Rect2(10 + (i % 5) * 90, 76 + (i / 5) * 42, 84, 37), _editing)
	else:
		for tab: String in FIELDS:
			var available: Array = FIELDS[tab].filter(_include)
			if not available.is_empty():
				_add(tab, Rect2(10, 36 + _tabs.size() * ROW, TABS, ROW))
				_tabs.append(tab)
		if _page not in _tabs:
			_page = MATCH
		_fields.assign(FIELDS[_page].filter(_include))
		for key: String in _fields:
			var line := Rect2(130, 36 + _fields.find(key) * ROW, 324, ROW)
			_add(key, line, _editing or key == "allowed_mask")
	_add("back", Rect2(10, 210, 85, 34))
	if _editing and not _choosing and not _maps:
		if Rules.capacity(_draft) > Rules.arena_capacity(Rules.arena(_draft)):
			_add("full", Rect2(337, 210, 117, 34))
		else:
			_add("apply", Rect2(337, 210, 117, 34), _draft != _rules and _issue().is_empty())
	elif _choosing and _editing:
		_add("done", Rect2(337, 210, 117, 34), _get_value("allowed_mask") != 0)
	_buttons.reset(_keys.find(focus))
	queue_redraw()

func button(key: String) -> Rect2:
	if not _boxes.has(key):
		return Rect2()
	var box := _boxes[key]
	return Rect2(position + box.position * scale, box.size * scale)

func _target(pos: Vector2) -> int:
	for i in _keys.size():
		var key := _keys[i]
		var rect := button(key)
		if rect.has_point(pos):
			if key == "arena" and pos.x >= rect.end.x - 147 * scale.x and pos.x < rect.end.x - 32 * scale.x:
				return i + 2 * _keys.size()
			if key in _fields and key != "allowed_mask" and pos.x < rect.end.x - 147 * scale.x:
				return i + _keys.size()
			return i
	return Menu.Buttons.NONE

func _group(title: String) -> int:
	if title == "Все":
		return Guns.GROUP_MASK
	var mask := 0
	for which: int in GROUPS[title]:
		if Guns.valid_weapon(which):
			mask |= 1 << (which - 1)
	return mask

func _activate(key: String, direction := 1) -> void:
	if key not in _keys:
		return
	if key == "back":
		back()
	elif _maps:
		_assign(_draft, "arena", key.trim_prefix("map").to_int())
		_maps = false
		_layout("arena")
	elif key == "apply":
		if _editing and _draft != _rules and _issue().is_empty():
			applied.emit(_draft.duplicate())
	elif key == "full":
		_draft.erase("arena")
		_page = MATCH
		_layout("arena")
	elif key in _tabs:
		_page = key
		_layout(key)
	elif key == "arena" and direction == 0:
		_maps = true
		_layout("map%d" % Rules.arena(_draft))
	elif key == "allowed_mask":
		_before_mask = _get_value("allowed_mask")
		_choosing = true
		_layout()
	elif _choosing:
		if key == "done":
			_choosing = false
			_layout("allowed_mask")
			return
		var mask: int = _get_value("allowed_mask")
		mask = _group(key) if key in GROUPS else mask ^ (1 << (int(key) - 1))
		_assign(_draft, "allowed_mask", mask)
		_layout(key)
	else:
		_change(key, direction)

func _key(event: InputEventKey) -> void:
	if not event.pressed or event.echo:
		return
	var code := event.physical_keycode if event.physical_keycode else event.keycode
	if code == KEY_ESCAPE:
		back()
		return
	if _buttons._pointer != Menu.Buttons.NONE:
		return
	var index := _buttons.focus
	var key := _keys[index % _keys.size()] if index >= 0 else ""
	match code:
		KEY_TAB, KEY_DOWN, KEY_UP:
			var prev := code == KEY_UP or (code == KEY_TAB and event.shift_pressed)
			if index < 0:
				index = _keys.size() if prev else -1
			var step := 2 if _maps and code != KEY_TAB else 1
			_buttons.reset(posmod(index + (-step if prev else step), _keys.size()))
			queue_redraw()
		KEY_LEFT, KEY_RIGHT, KEY_PAGEUP, KEY_PAGEDOWN:
			var step := -1 if code in [KEY_LEFT, KEY_PAGEUP] else 1
			if _choosing or _maps:
				_buttons.reset(posmod(index + step, _keys.size()))
				queue_redraw()
			elif key in _fields and key != "allowed_mask" and code in [KEY_LEFT, KEY_RIGHT]:
				_activate(key, step)
			else:
				_activate(_tabs[posmod(_tabs.find(_page) + step, _tabs.size())])
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_activate(key, 0 if key == "arena" else 1)
		_:
			if _maps:
				var id := code - KEY_0 if code in range(KEY_0, KEY_9 + 1) else code - KEY_KP_0
				if id >= 0 and id < Rules.Options.ARENAS.size():
					_activate("map%d" % id)
				return
			for first: int in [KEY_1, KEY_KP_1]:
				var k := code - first
				if k in range(0, _tabs.size()):
					_activate(_tabs[k])
					return

func handle(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		_key(event)
		return
	var i := _buttons.handle(event, self, _target, _keys.size())
	if i >= 0:
		_activate(_keys[i % _keys.size()], 0 if i >= 2 * _keys.size() else (-1 if i >= _keys.size() else 1))

func _focused(key: String) -> bool:
	return _buttons.focus >= 0 and _keys[_buttons.focus % _keys.size()] == key

func _caption(at: Vector2, text: String, width: float, px: int, color: Color, bold := false) -> void:
	while px > 9 and measure(text, px, bold) > width:
		px -= 1
	caption(at.x, at.y, text, px, color, MID, bold)

func _map_list() -> void:
	var selected := Rules.arena(_draft)
	for id: int in _choice("arena"):
		var key := "map%d" % id
		var rect := _boxes[key]
		var available := Rules.arena_capacity(id)
		var enough := available >= Rules.capacity(_draft)
		var y := rect.get_center().y
		draw_rect(rect, PRESSED if _focused(key) else PLATE)
		if selected == id:
			draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), ORANGE)
		caption(rect.position.x + 10, y, Rules.arena_title(id), 13, ORANGE if selected == id else CHALK, LEFT, true)
		caption(rect.end.x - 10, y, "до %d" % available, 12, LIGHT if enough else DANGER, RIGHT)

func _pick() -> void:
	var mask: int = _get_value("allowed_mask")
	for title: String in GROUPS:
		var group := _group(title)
		var r := _boxes[title]
		draw_rect(r, PRESSED if _focused(title) else PLATE)
		_caption(r.get_center(), title, r.size.x - 10, 13, ORANGE if mask == group else CHALK, true)
	for which in range(1, Guns.GROUP_COUNT + 1):
		var r := _boxes[str(which)]
		var allowed := bool(mask & (1 << (which - 1)))
		draw_rect(r, Color(ORANGE, 0.18) if allowed else PLATE)
		if allowed:
			draw_rect(Rect2(r.position, Vector2(3, r.size.y)), ORANGE)
		if _focused(str(which)):
			draw_rect(r.grow(-1), CHALK, false)
		_caption(r.get_center(), Guns.weapon_name(which), r.size.x - 10, 13, ORANGE if allowed else LIGHT, true)

func _field_title(key: String) -> String:
	if key == "limit" and Rules.scenario(_draft):
		return "Цель"
	if key == "minutes":
		return Labels.time_label(_draft)
	if key == "bots" and Rules.co_op(_draft):
		return "Боты"
	return TITLES[key]

func _settings() -> void:
	for key: String in _tabs:
		var rect := _boxes[key]
		var selected := _page == key
		if _focused(key) or selected:
			draw_rect(rect, PRESSED if _focused(key) else PLATE)
		if selected:
			draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), ORANGE)
		caption(22, rect.get_center().y, PAGES[key], 14, ORANGE if selected else CHALK, LEFT, selected)
	for key: String in _fields:
		var rect := _boxes[key]
		var y := rect.get_center().y
		var active := key in _keys
		if _focused(key):
			draw_rect(rect, PLATE)
		draw_line(Vector2(136, rect.end.y), Vector2(448, rect.end.y), DIVIDER, 0.5)
		caption(137, y, _field_title(key), 13, LIGHT)
		if active and key != "allowed_mask":
			stroke(Vector2(290, y), [Vector2(2, -4), Vector2(-2, 0), Vector2(2, 4)], LIGHT, 1.5)
		if active:
			stroke(Vector2(438, y), [Vector2(-2, -4), Vector2(2, 0), Vector2(-2, 4)], LIGHT, 1.5)
		if key == "arena" and active:
			_caption(Vector2(358, y), _value(key), 101, 14, CHALK, true)
			stroke(Vector2(416, y), [Vector2(-3, -1), Vector2(0, 2), Vector2(3, -1)], LIGHT, 1.3)
		else:
			_caption(Vector2(364, y), _value(key), 112 if active else 155, 14, CHALK, true)
	var note := ""
	if _page == "combat" and _draft.get("friendly_fire", false):
		note = "За убийство союзника награды нет"
	elif _page == "rounds":
		match _draft.get("series", 0):
			0: note = "Засчитывается только результат матча"
			ROTATION: note = "Три матча. Каждый сыграет с каждым в паре."
			_: note = "Побеждает команда или игрок, набравшие нужное число побед."
	elif _page == "bots_page":
		if Rules.co_op(_draft):
			note = "Боты играют против отряда. Места в отряде остаются за друзьями."
		else:
			note = "Боты занимают места, которые не заняли игроки." if _draft.bots else "В матче будут только игроки."
	if not note.is_empty():
		draw_multiline_string(_medium, Vector2(137, 59 + ROW * _fields.size()), note, LEFT, 295, 13, 2, LIGHT)

func _draw() -> void:
	var title := "Карты" if _maps else ("Набор оружия" if _choosing else "Правила комнаты")
	caption(13, 18, title, 19, CHALK, LEFT, true)
	var status := "Ведущий" if _editing else "Только просмотр"
	if Rules.scenario(_draft):
		status = Rules.title(Rules.scenario(_draft))
	caption(450, 18, status, 13, ORANGE, RIGHT, true)
	if _maps:
		_map_list()
	elif _choosing:
		_pick()
	else:
		_settings()
	panel_button(_boxes.back, "Назад", false, _focused("back"), 13)
	var issue := _issue()
	var hint := _value("allowed_mask") + " выбрано" if _choosing else _hint()
	if not issue.is_empty():
		hint = issue
	if _maps:
		hint = "Ваш состав  %d    ·    Красным отмечены карты, где не хватит мест" % Rules.capacity(_draft)
		issue = ""
	var width := 228 if _editing and not _maps else 345
	_caption(Vector2(102 + width * 0.5, 227), hint, width, 12, LIGHT if issue.is_empty() else DANGER)
	for key: String in ["apply", "full", "done"]:
		if key not in _boxes:
			continue
		var label: String = {"apply": "Применить", "full": "Взять Full", "done": "Готово"}[key]
		if key in _keys:
			panel_button(_boxes[key], label, true, _focused(key), 14)
		else:
			draw_rect(_boxes[key], PLATE)
			_caption(_boxes[key].get_center(), label, 105, 14, LIGHT, true)
