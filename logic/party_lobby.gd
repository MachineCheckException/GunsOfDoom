extends "res://logic/arena_canvas.gd"
## The lobby only sends intents. Member IDs survive a seat change or a host
## leaving, so team, readiness and permissions always come from the snapshot.
signal action(what: String, args: Dictionary)
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const Duel = preload("res://logic/duel_panel.gd")
const Menu = preload("res://logic/front_menu.gd")
const PANEL := Vector2(464, 252)
const FIELDS := ["mode", "size", "bots", "minutes", "limit", "cash"]
const SOLO_FIELDS := ["mode", "size", "minutes", "limit", "cash"]
const LABELS := {"mode": "Режим", "size": "Формат", "bots": "Боты", "minutes": "Время",
	"limit": "Лимит убийств", "cash": "Очки на старте"}
const KEYS := ["primary", "red", "yellow", "prev", "next", "mode", "size", "bots", "minutes", "limit", "cash", "leave"]
const TEAM_KEYS := ["red", "yellow"]
const SIDE := ["Красные", "Жёлтые"]
const LEFT_EDGE := 10
const RIGHT_EDGE := 454
const COLUMN := 218
var _buttons := Menu.Buttons.new()
var _origin := Vector2.ZERO
var _scale := 1.0
var _state := {}
var _me := {}
var _others: Array[Dictionary] = []
var _counts := Vector2i.ZERO
var _page := 0
var _notice := ""
var _lifetime := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	visibility_changed.connect(_layout)
	set_process(false)
	_layout()

func _layout() -> void:
	var safe := Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var usable := Rect2(DisplayServer.get_display_safe_area())
		var screen := Vector2(DisplayServer.window_get_size())
		if usable.has_area() and screen.x > 0 and screen.y > 0:
			var ratio := size / screen
			var clipped := safe.intersection(Rect2(usable.position * ratio, usable.size * ratio))
			if clipped.size.x >= size.x * 0.75 and clipped.size.y >= size.y * 0.75:
				safe = clipped
	_scale = clampf(minf(safe.size.x / 480.0, safe.size.y / 270.0), 0.01, 1.0)
	_origin = (safe.get_center() - PANEL * _scale * 0.5).round()
	_buttons.reset()
	if not visible:
		_page = 0
		notice("")
	queue_redraw()

func update_state(state: Dictionary) -> void:
	# Leave tick and other server-only fields out of the redraw key. A
	# heartbeat must not cancel a finger holding a button or reset the page.
	var view := {}
	if state.get("phase", -1) == Rules.LOBBY and not Rules.player(state, state.get("you", 0)).is_empty():
		for key in ["rules", "players", "host", "you", "can_start", "hint"]:
			view[key] = state[key]
	if _state == view:
		return
	var reset_page: bool = view.is_empty() or _state.is_empty() or view.you != _state.you or view.rules.mode != _state.rules.mode
	_state = view.duplicate(true)
	_me = Rules.player(_state, _state.get("you", 0))
	_others.clear()
	_counts = Vector2i.ZERO
	for row: Dictionary in _state.get("players", []):
		if row.id <= 0:
			continue
		_counts[Wire.side(row.slot)] += 1
		if row.id != _state.you:
			_others.append(row)
	_others.sort_custom(func(a, b): return a.slot < b.slot)
	_page = 0 if reset_page else mini(_page, _pages() - 1)
	# A release must never turn a guest's ready press into a host's start.
	var focus := _buttons.focus
	_buttons.reset(focus if focus >= 0 and _enabled(KEYS[focus % KEYS.size()]) else Menu.Buttons.NONE)
	notice("")
	queue_redraw()

func notice(message: String) -> void:
	_notice = message.strip_edges()
	_lifetime = 3.0
	set_process(not _notice.is_empty())
	queue_redraw()

func _process(delta: float) -> void:
	_lifetime -= delta
	if _lifetime <= 0:
		notice("")

func _host() -> bool:
	return not _state.is_empty() and _state.host == _state.you

func _teams() -> bool:
	return not _state.is_empty() and _state.rules.mode == Rules.TEAMS

func _per_page() -> int:
	# Keep the local player's row visible on every page.
	return 5 if _teams() else 7

func _pages() -> int:
	return maxi(1, ceili(float(_others.size()) / _per_page()))

func _rect(key: String) -> Rect2:
	match key:
		"leave": return Rect2(LEFT_EDGE, 209, 86, 34)
		"primary": return Rect2(320, 209, 134, 34)
		"prev", "next":
			if _pages() > 1:
				return Rect2(124 if key == "prev" else 196, 4, 32, 32)
		"red", "yellow":
			if _teams():
				return Rect2(LEFT_EDGE + 111 * TEAM_KEYS.find(key), 39, 107, 34)
		_:
			var fields := FIELDS if _teams() else SOLO_FIELDS
			var row := fields.find(key)
			if row >= 0:
				var step := 192.0 / fields.size()
				var start := roundf(row * step)
				return Rect2(RIGHT_EDGE - COLUMN, 8 + start, COLUMN, roundf((row + 1) * step) - start)
	return Rect2()

func button(key: String) -> Rect2:
	var box := _rect(key)
	return Rect2(_origin + box.position * _scale, box.size * _scale) if box.has_area() else Rect2()

func _enabled(key: String) -> bool:
	return not _state.is_empty() and _rect(key).has_area() and (_host() or key not in FIELDS)

func _target(pos: Vector2) -> int:
	var local := (pos - _origin) / _scale
	for i in KEYS.size():
		var key: String = KEYS[i]
		var rect := _rect(key)
		if rect.has_point(local) and _enabled(key):
			# Treat the two arrows as distinct press/release targets.
			if key in FIELDS and key != "bots" and absf(local.x - (rect.end.x - 128)) < 16:
				return i + KEYS.size()
			return i
	return Menu.Buttons.NONE

func _cycle(key: String, step: int) -> void:
	var rules: Dictionary = _state.rules.duplicate()
	var count := _others.size() + 1
	if key == "mode":
		var capacity := Rules.capacity(rules)
		rules.mode = Rules.FFA if _teams() else Rules.TEAMS
		if count > Rules.FFA_SIZES.back() and rules.mode == Rules.FFA:
			notice("В этом режиме до %d игроков" % Rules.FFA_SIZES.back())
			return
		rules.bots = false
		# Preserve the number of seats as closely as the new mode permits.
		for option in Rules.sizes(rules.mode):
			rules.size = option
			if Rules.capacity(rules) >= capacity:
				break
	elif key == "bots":
		rules.bots = not rules.bots
	else:
		var options: Array
		match key:
			"size": options = Rules.sizes(rules.mode)
			"minutes": options = Rules.MINUTES
			"limit": options = Rules.LIMITS
			"cash": options = Rules.CASH
		var index := options.find(rules[key])
		for i in options.size():
			index = posmod(index + step, options.size())
			rules[key] = options[index]
			if Rules.capacity(rules) >= count and Rules.valid(rules):
				break
	if rules == _state.rules:
		notice("Нет места для всех игроков")
	elif Rules.valid(rules):
		action.emit("config", rules)

func _activate(key: String, step := 1) -> void:
	if not _enabled(key):
		return
	match key:
		"leave": action.emit("leave", {})
		"primary":
			if not _host():
				action.emit("ready", {"ready": not _me.ready})
			elif _state.can_start:
				action.emit("start", {})
		"red", "yellow":
			var side := TEAM_KEYS.find(key)
			if Wire.side(_me.slot) != side:
				if _counts[side] >= _state.rules.size:
					notice("В этой команде нет мест")
				else:
					action.emit("team", {"team": side})
		"prev", "next":
			_page = posmod(_page + (1 if key == "next" else -1), _pages())
			queue_redraw()
		_: _cycle(key, step)

func _key(event: InputEventKey) -> void:
	if not event.pressed or event.echo:
		return
	var code := event.physical_keycode if event.physical_keycode else event.keycode
	if code == KEY_ESCAPE:
		_buttons.reset()
		_activate("leave")
		return
	if _buttons._pointer != Menu.Buttons.NONE:
		return
	var index := maxi(0, _buttons.focus) % KEYS.size()
	var key: String = KEYS[index]
	match code:
		KEY_1, KEY_KP_1, KEY_R: _activate("red")
		KEY_2, KEY_KP_2, KEY_Y: _activate("yellow")
		KEY_PAGEUP: _activate("prev")
		KEY_PAGEDOWN: _activate("next")
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER: _activate(key, -1 if _buttons.focus >= KEYS.size() else 1)
		KEY_UP, KEY_DOWN, KEY_TAB:
			var back := code == KEY_UP or (code == KEY_TAB and event.shift_pressed)
			for i in KEYS.size():
				index = posmod(index + (-1 if back else 1), KEYS.size())
				if _enabled(KEYS[index]):
					break
			_buttons.reset(index)
			queue_redraw()
		KEY_LEFT, KEY_RIGHT:
			var step := -1 if code == KEY_LEFT else 1
			if key in FIELDS:
				_activate(key, step)
			elif key in TEAM_KEYS:
				_activate("red" if step < 0 else "yellow")
			else:
				_activate("prev" if step < 0 else "next")

func handle(event: InputEvent) -> void:
	if not visible or _state.is_empty():
		return
	if event is InputEventKey:
		_key(event)
		return
	if event is InputEventMouseButton and event.pressed and _buttons._pointer == Menu.Buttons.NONE:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_activate("prev" if event.button_index == MOUSE_BUTTON_WHEEL_UP else "next")
			return
	var index := _buttons.handle(event, self, _target, KEYS.size())
	if index >= 0:
		_activate(KEYS[index % KEYS.size()], -1 if index >= KEYS.size() else 1)

func _focused(key: String) -> bool:
	return _buttons.focus >= 0 and KEYS[_buttons.focus % KEYS.size()] == key

func _held(key: String) -> bool:
	return _buttons.held >= 0 and KEYS[_buttons.held % KEYS.size()] == key

func _arrow(at: Vector2, step: int, ink: Color) -> void:
	stroke(at, [Vector2(-2.2 * step, -4.4), Vector2(2.2 * step, 0), Vector2(-2.2 * step, 4.4)], ink, 1.6)

func _value(key: String) -> String:
	var r: Dictionary = _state.rules
	match key:
		"mode": return "Команды" if _teams() else "Каждый за себя"
		"size": return "%d на %d" % [r.size, r.size] if _teams() else str(r.size)
		"bots": return "Да" if r.bots else "Нет"
		"minutes": return "%d мин" % r.minutes if r.minutes else "Без лимита"
		"limit": return str(r.limit) if r.limit else "Без лимита"
		"cash": return str(r.cash)
	return ""

func _settings() -> void:
	for key: String in (FIELDS if _teams() else SOLO_FIELDS):
		var rect := _rect(key)
		var y := rect.get_center().y
		if _held(key) or _focused(key):
			draw_rect(rect, PRESSED if _held(key) else PLATE)
		if key != "cash":
			draw_line(Vector2(rect.position.x + 7, rect.end.y), Vector2(RIGHT_EDGE - 6, rect.end.y), DIVIDER, 0.5)
		var title: String = "Мест" if key == "size" and not _teams() else LABELS[key]
		caption(rect.position.x + 7, y, title, 12, LIGHT)
		if not _host():
			caption(RIGHT_EDGE - 8, y, _value(key), 13, CHALK, RIGHT, true)
		elif key == "bots":
			toggle_switch(Vector2(RIGHT_EDGE - 25, y), _state.rules.bots)
		else:
			_arrow(Vector2(RIGHT_EDGE - 128, y), -1, LIGHT)
			_arrow(Vector2(RIGHT_EDGE - 16, y), 1, LIGHT)
			caption(RIGHT_EDGE - 72, y, _value(key), 12, CHALK, MID, true)

func _header() -> void:
	caption(14, 19, "Лобби", 21, CHALK, LEFT, true)
	var count := "%d / %d" % [_others.size() + 1, Rules.capacity(_state.rules)]
	if _pages() == 1:
		caption(224, 20, "Игроки  " + count, 12, LIGHT, RIGHT)
		return
	caption(94, 20, count, 11, LIGHT, MID)
	for key: String in ["prev", "next"]:
		var rect := _rect(key)
		draw_rect(rect, PRESSED if _focused(key) else PLATE)
		_arrow(rect.get_center(), -1 if key == "prev" else 1, CHALK)
	caption(176, 20, "%d/%d" % [_page + 1, _pages()], 11, CHALK, MID, true)

func _sides() -> void:
	for side in 2:
		var key: String = TEAM_KEYS[side]
		var rect := _rect(key)
		var x := rect.position.x
		var y := rect.get_center().y
		var mine := Wire.side(_me.slot) == side
		var color: Color = Duel.TEAM_COLORS[side]
		var ink := COAL if mine else CHALK
		var fill := color if mine else (PRESSED if _focused(key) else PLATE)
		draw_rect(rect, fill.lightened(0.15) if _held(key) or (mine and _focused(key)) else fill)
		team_mark(Vector2(x + 13, y), side, COAL if mine else color, 0.85)
		caption(x + 26, y, SIDE[side], 12, ink, LEFT, true)
		caption(rect.end.x - 6, y, "%d/%d" % [_counts[side], _state.rules.size], 10, ink, RIGHT, true)

func _row(row: Dictionary, y: float) -> void:
	var mine: bool = row.id == _state.you
	var host: bool = row.id == _state.host
	var side := Wire.side(row.slot)
	if mine:
		draw_rect(Rect2(LEFT_EDGE, y - 10, COLUMN, 20), Color(CHALK, 0.075))
	if _teams():
		team_mark(Vector2(23, y), side, Duel.TEAM_COLORS[side], 0.68)
	var title: String = row.name + (" (вы)" if mine else "")
	var x := 36 if _teams() else 16
	var px := 12
	while px > 9 and measure(title, px, mine) > 168 - x:
		px -= 1
	caption(x, y, title, px, CHALK, LEFT, mine)
	var status := "Ведущий" if host else ("Готов" if row.ready else "Не готов")
	var ink := ORANGE if host else (BLUE if row.ready else LIGHT)
	caption(222, y, status, 11, ink, RIGHT, host or row.ready)

func _footer() -> void:
	panel_button(_rect("leave"), "Выйти", false, _focused("leave"), 13)
	var start := _rect("primary")
	var ready: bool = not _host() and _me.ready
	var title := "Начать матч" if _host() else ("Снять готовность" if ready else "Я готов")
	if _host() and not _state.can_start:
		draw_rect(start, PLATE)
		caption(start.get_center().x, start.get_center().y, title, 14, Color(LIGHT, 0.60), MID, true)
	else:
		panel_button(start, title, not ready, _held("primary") or _focused("primary"), 14)
	var status: String = _notice if not _notice.is_empty() else _state.hint
	if status.is_empty() and not _host() and ready:
		status = "Ждём ведущего"
	elif status.is_empty() and _state.rules.bots:
		var bots := Rules.capacity(_state.rules) - _others.size() - 1
		if bots > 0:
			status = "Ботов в матче  %d" % bots
	if not status.is_empty():
		var color := DANGER if not _notice.is_empty() else LIGHT
		if measure(status, 12) <= 210:
			caption(208, 226, status, 12, color, MID)
		else:
			draw_multiline_string(_medium, Vector2(103, 223), status, MID, 210, 11, 2, color,
					TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)

func _draw() -> void:
	if _state.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform(_origin, 0, Vector2.ONE * _scale)
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color("15191cfa"))
	_header()
	if _teams():
		_sides()
	var y := 87 if _teams() else 47
	_row(_me, y)
	var first := _page * _per_page()
	for i in mini(_per_page(), _others.size() - first):
		_row(_others[first + i], y + (i + 1) * 20)
	_settings()
	_footer()
