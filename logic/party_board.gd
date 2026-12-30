extends "res://logic/arena_canvas.gd"
## Match standings are a view of the server's round, including departed winners.
signal action(what: String, args: Dictionary)

const Rules = preload("res://logic/party_rules.gd")
const Labels = preload("res://logic/party_labels.gd")
const Wire = preload("res://logic/net_wire.gd")
const Teams = preload("res://logic/duel_panel.gd")
const FrontMenu = preload("res://logic/front_menu.gd")
const Series = preload("res://logic/party_series.gd")
const ROWS := 6
const TEAM_NAMES := ["Красные", "Жёлтые"]
const TERMS := ["К", "С", "П", "Урон"]
const FULL_TERMS := ["Убийства", "Смерти", "Помощь", "Урон"]
const STATS := ["kills", "deaths", "assists", "damage"]

var page := 0
var pages := 1
var _state := {}
var _teams := true
var _results := false
var _host := false
var _groups := [[], []]
var _mine := {}
var _my_index := -1
var _ready_count := 0
var _humans := 0
var _buttons := FrontMenu.Buttons.new()
var series := Series.new()
var bracket := preload("res://logic/tournament_view.gd").new()
var moments := preload("res://logic/party_moments.gd").new()
var _played_arena := ""
var _items: Array[String] = []
var _boxes := {}
var _origin := Vector2.ZERO
var _scale := 1.0
var _width := 464.0
var _height := 252.0
var _row_height := 20.0
var _message := ""
var _next_arena := ""
var _lifetime := 0.0

func _ready() -> void:
	add_child(bracket)
	bracket.visibility_changed.connect(_overlay_changed)
	add_child(moments)
	moments.visibility_changed.connect(_overlay_changed)
	add_child(series)
	series.action.connect(action.emit)
	series.visibility_changed.connect(_overlay_changed)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	visibility_changed.connect(_reset)
	set_process(false)
	_layout()

func notice(message: String) -> void:
	if series.visible:
		series.notice(message)
	_message = message.strip_edges()
	if _message == _message.to_upper():
		_message = _message.left(1) + _message.substr(1).to_lower()
	_lifetime = 3.0
	set_process(not _message.is_empty())
	queue_redraw()

func _process(delta: float) -> void:
	_lifetime -= delta
	if _lifetime <= 0:
		notice("")

func _reset() -> void:
	moments.close()
	if not visible:
		series.close()
	if not is_visible_in_tree():
		bracket.close()
	page = 0
	notice("")
	_buttons.reset()
	_layout()

func _overlay_changed() -> void:
	_buttons.reset()
	queue_redraw()

static func _points(p: Dictionary) -> int:
	return p.get("progress", p.get("objective", p.kills))

static func _before(a: Dictionary, b: Dictionary) -> bool:
	if _points(a) != _points(b):
		return _points(a) > _points(b)
	if a.kills != b.kills:
		return a.kills > b.kills
	if a.damage != b.damage:
		return a.damage > b.damage
	if a.deaths != b.deaths:
		return a.deaths < b.deaths
	return a.slot < b.slot

# FFA has no damage tiebreaker. Rows are ordered consistently, but players
# with the same kills share their place, even across a page boundary.
func _place(index: int) -> int:
	if not _teams:
		var rows: Array = _groups[0]
		if Rules.scenario(_state.rules) == Rules.ROYALE and rows[index].has("objective"):
			# Survivor ranks are authoritative even after a departure, and
			# simultaneous storm victims have the same place.
			return clampi(_state.rules.size + 1 - rows[index].objective, 1, _state.rules.size)
		while index > 0 and _points(rows[index - 1]) == _points(rows[index]):
			index -= 1
	return index + 1

func update_state(state: Dictionary) -> void:
	# Snapshot only visible data. A server heartbeat need not trigger a sort,
	# redraw or a layout pass, even when the table has sixty entries.
	var view := {}
	if state.get("phase", -1) in [Rules.LIVE, Rules.RESULTS]:
		for key in ["phase", "round_id", "you", "host", "rules", "players", "seconds",
					"red", "yellow", "winner", "reason", "can_start", "hint"]:
			view[key] = state[key]
		view.objective = state.get("objective", {})
		if state.has("bracket"):
			view.bracket = state.bracket
		if state.phase == Rules.RESULTS:
			view.series = state.get("series", {})
			view.poll = state.get("poll", {})
	if view == _state:
		return
	var reset: bool = view.get("phase") != _state.get("phase") or view.get("round_id") != _state.get("round_id")
	if reset or not view.get("poll", {}).is_empty():
		_next_arena = ""
	elif not _state.get("poll", {}).is_empty():
		_next_arena = Rules.arena_title(Rules.arena(view.rules))
	_state = view.duplicate(true)
	if reset:
		bracket.close()
	bracket.sync(_state)
	series.sync(_state)
	if series.visible:
		moments.close()
	if _state.is_empty():
		_results = false
		_host = false
		_reset()
		return
	_teams = (_state.rules.mode == Rules.TEAMS and not Rules.co_op(_state.rules)) or Rules.infection(_state.rules)
	_results = _state.phase == Rules.RESULTS
	if reset and _results:
		_played_arena = Rules.arena_title(Rules.arena(_state.rules))
	_host = _state.you == _state.host
	_groups = [[], []]
	_ready_count = 0
	_humans = 0
	for row: Dictionary in _state.players:
		_groups[row.get("team", Wire.side(row.slot)) if _teams else 0].append(row)
		if row.id != 0 and not row.get("left", false):
			_humans += 1
			if row.ready or row.id == _state.host:
				_ready_count += 1
	_mine = Rules.player(_state, _state.you)
	for group: Array in _groups:
		group.sort_custom(_before)
	var side: int = _mine.get("team", Wire.side(_mine.slot)) if _teams and not _mine.is_empty() else 0
	_my_index = _groups[side].find(_mine)
	var count := maxi(_groups[0].size(), _groups[1].size())
	pages = maxi(1, ceili(float(count) / ROWS))
	page = mini(page, pages - 1)
	if reset:
		_reset()
		if _results and _state.has("bracket"):
			bracket.open()
	else:
		_layout()

func _layout() -> void:
	var safe := Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var screen := Vector2(DisplayServer.window_get_size())
		if screen.x > 0 and screen.y > 0:
			var usable := Rect2(DisplayServer.get_display_safe_area())
			var ratio := size / screen
			var area := safe.intersection(Rect2(usable.position * ratio, usable.size * ratio))
			if area.size.x >= size.x * 0.75 and area.size.y >= size.y * 0.75:
				safe = area
	_scale = clampf(minf(safe.size.x / 480.0, safe.size.y / 270.0), 0.01, 1.0)
	series.place(safe.get_center(), _scale)
	moments.place(safe.get_center(), _scale)
	bracket.place(safe.get_center(), _scale)
	_width = minf(552, floorf(safe.size.x / _scale) - 16)
	var rows := clampi(maxi(_groups[0].size(), _groups[1].size()), 1, ROWS)
	_row_height = 20 if rows == ROWS else 24
	_height = 132 + rows * _row_height
	var origin := (safe.get_center() - Vector2(_width, _height) * _scale * 0.5).round()
	var boxes := {}
	var h := minf(40, maxf(34, 32 / _scale))
	var y := _height - 26 - h * 0.5
	if _results:
		boxes.leave = Rect2(10, y, 80, h)
		boxes.moments = Rect2(_width - (253 if series.active() else 94), 0, 84, h)
		if series.active():
			boxes.series = Rect2(_width - 164, 0, 154, h)
	if _state.has("bracket"):
		boxes.bracket = Rect2(_width - (182 if _results else 94), 0, 84, h)
	var vote := _results and _host and not series.pending() and Series.can_poll(_state.rules)
	if pages > 1:
		var x := 150.0 if _results and _host else _width * 0.5
		boxes.prev = Rect2(x - 56, y, 38, h)
		boxes.next = Rect2(x + 18, y, 38, h)
	if _results:
		if _host:
			if vote:
				boxes.poll = Rect2(_width - 253, y, 61, h)
			boxes.lobby = Rect2(_width - 186, y, 98, h)
			boxes.again = Rect2(_width - 82, y, 72, h)
		else:
			boxes.again = Rect2(_width - 126, y, 116, h)
	else:
		boxes.close = Rect2(_width - 109, y, 99, h)
	if _state.get("phase", -1) not in [Rules.LIVE, Rules.RESULTS]:
		boxes.clear()
	# Heartbeats and score changes must not cancel an in-progress touch.
	if boxes != _boxes or origin != _origin:
		_buttons.reset()
		_items.assign(boxes.keys())
		_boxes = boxes
		_origin = origin
	queue_redraw()

func button(what: String) -> Rect2:
	if not _boxes.has(what):
		return Rect2()
	var box: Rect2 = _boxes[what]
	return Rect2(_origin + box.position * _scale, box.size * _scale)

func available(what: String) -> bool:
	if not _boxes.has(what):
		return false
	match what:
		"prev": return page > 0
		"next": return page + 1 < pages
		"again": return not series.pending() and (_state.can_start if _host else not _mine.get("ready", false))
		"lobby": return not series.pending()
	return true

func _target(pos: Vector2) -> int:
	for i in _items.size():
		if available(_items[i]) and button(_items[i]).has_point(pos):
			return i
	return FrontMenu.Buttons.NONE

func _choose(what: String) -> void:
	if not available(what):
		return
	if what in ["prev", "next"]:
		page += 1 if what == "next" else -1
		queue_redraw()
	elif what == "series":
		series.open()
	elif what == "moments":
		moments.open(_state, _played_arena)
	elif what == "bracket":
		bracket.open()
	else:
		action.emit(what, {})

func _move_focus(step: int) -> void:
	var index := _buttons.focus
	if index < 0:
		index = _items.size() - 1 - step
	for i in _items.size():
		index = posmod(index + step, _items.size())
		if available(_items[index]):
			_buttons.reset(index)
			queue_redraw()
			return

func handle(event: InputEvent) -> void:
	if not visible or _items.is_empty():
		return
	if bracket.visible:
		bracket.handle(event)
		return
	if moments.visible:
		moments.handle(event)
		return
	if series.visible:
		series.handle(event)
		return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if _buttons._pointer == FrontMenu.Buttons.NONE:
			_choose("prev" if event.button_index == MOUSE_BUTTON_WHEEL_UP else "next")
		return
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code != KEY_ESCAPE and _buttons._pointer != FrontMenu.Buttons.NONE:
			return
		if code == KEY_H:
			_choose("moments")
			return
		if code == KEY_T:
			_choose("bracket")
			return
		if code in [KEY_V, KEY_M]:
			_choose("series" if code == KEY_V else "poll")
			return
		if code in [KEY_PAGEUP, KEY_PAGEDOWN] or (pages > 1 and code in [KEY_LEFT, KEY_RIGHT]):
			_choose("prev" if code in [KEY_PAGEUP, KEY_LEFT] else "next")
			return
		if code in [KEY_TAB, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			_move_focus(-1 if code in [KEY_LEFT, KEY_UP] or (code == KEY_TAB and event.shift_pressed) else 1)
			return
		# Number keys used to switch weapons must never disconnect a player.
		if code not in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			return
		if code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and _buttons.focus < 0:
			_buttons.focus = _items.find("again" if _results else "close")
	var choice := _buttons.handle(event, self, _target, _items.size())
	if choice == FrontMenu.Buttons.BACK:
		_choose("close")
	elif choice >= 0:
		_choose(_items[choice])

func _title() -> String:
	if not _results:
		if Rules.scenario(_state.rules):
			return Rules.title(Rules.scenario(_state.rules))
		return "Командный бой" if _teams else "Каждый за себя"
	if Rules.scenario(_state.rules) == Rules.MISSION:
		if _state.winner < 0:
			return "Задание отменено"
		return "Отряд вышел" if _state.winner == 0 else "Отряд потерян"
	if _state.winner == -1:
		return "Ничья"
	if Rules.co_op(_state.rules):
		return "Все волны пройдены" if _state.winner == 0 else "Отряд пал · волна %d" % _state.objective.stage
	if Rules.infection(_state.rules):
		return "Люди выжили" if _state.winner == 0 else "Победили заражённые"
	if _teams:
		return "Победили красные" if _state.winner == 0 else "Победили жёлтые"
	var winner := Rules.by_slot(_state, _state.winner)
	return "Победитель   " + winner.name if not winner.is_empty() else "Итоги матча"

func _reason() -> String:
	var why: String = _state.get("objective", {}).get("reason", "")
	if not why.is_empty():
		return why
	match _state.reason:
		Rules.TIME: return "Время вышло"
		Rules.LIMIT:
			if Rules.chamber(_state.rules):
				return "Остался последний боец"
			if Rules.race_step(_state.rules):
				return "Гонка завершена"
			return "Цель достигнута" if Rules.scenario(_state.rules) else "Достигнут лимит убийств"
		Rules.LEFT: return "Соперник вышел"
	return ""

func _fit(text: String, px: int, width: float, bold := false) -> String:
	if measure(text, px, bold) <= width:
		return text
	while text.length() > 0 and measure(text + "…", px, bold) > width:
		text = text.left(-1)
	return text + "…"

func _font_size(text: String, width: float, px: int, bold := false, minimum := 10) -> int:
	while px > minimum and measure(text, px, bold) > width:
		px -= 1
	return px

func _header() -> void:
	var right := _width - 13
	if _results:
		var box: Rect2 = _boxes.moments
		var index := _items.find("moments")
		panel_button(box, "Моменты", false, _buttons.held == index, 13)
		if _buttons.focus == index:
			draw_rect(box.grow(-1), ORANGE, false, 1)
		right = box.position.x - 8
	if _boxes.has("bracket"):
		var box: Rect2 = _boxes.bracket
		var index := _items.find("bracket")
		panel_button(box,"Сетка",false,_buttons.held == index,13)
		if _buttons.focus == index:
			draw_rect(box.grow(-1),ORANGE,false,1)
		right = box.position.x - 8
	elif series.active():
		var rect: Rect2 = _boxes.series
		draw_rect(rect, PRESSED if _buttons.focus == _items.find("series") else PLATE)
		var label := series.title() + "  ›"
		caption(rect.get_center().x, 18, label, _font_size(label, 144, 13, true), ORANGE, MID, true)
	elif _results:
		var reason := _reason()
		caption(right, 19, reason, 13, LIGHT, RIGHT)
		right -= measure(reason, 13) + 12
	else:
		if _state.rules.minutes > 0 or _state.seconds > 0:
			caption(right, 19, Rules.clock(_state.seconds), 20, ORANGE, RIGHT, true)
			right -= 60
		if _state.rules.limit > 0 or Rules.scenario(_state.rules):
			var goal := Labels.goal(_state.rules)
			caption(right, 19, goal, 13, LIGHT, RIGHT)
			right -= measure(goal, 13) + 12
	var title := _title()
	var px := _font_size(title, right - 12, 21, true, 15)
	caption(12, 18, _fit(title, px, right - 12, true), px, CHALK, LEFT, true)

func _table(side: int, x: float, width: float) -> void:
	var rows: Array = _groups[side]
	var royale := Rules.scenario(_state.rules) == Rules.ROYALE
	var cols := [width - 99, width - 75, width - 51, width - 19] if _teams else [width - 227, width - 160, width - 94, width - 31]
	var names: float = cols[0] - (13 if _teams else 38)
	if _teams:
		var color: Color = Teams.TEAM_COLORS[side]
		draw_rect(Rect2(x, 36, width, 24), Color(color, 0.11))
		team_mark(Vector2(x + 12, 48), side, color, 0.9)
		var score := str(_state.red if side == 0 else _state.yellow)
		var score_px := _font_size(score, names - 72, 18, true)
		var team_label: String = ["Люди", "Заражённые"][side] if Rules.infection(_state.rules) else TEAM_NAMES[side]
		var label_px := _font_size(team_label, names - 31 - measure(score, score_px, true), 13, true)
		caption(x + 25, 48, team_label, label_px, color, LEFT, true)
		caption(x + names - 2, 48, score, score_px, CHALK, RIGHT, true)
	else:
		draw_rect(Rect2(x, 36, width, 24), PLATE)
		caption(x + 23, 48, "Игрок", 12, LIGHT, LEFT, true)
		if Rules.scenario(_state.rules) == Rules.SURVIVAL:
			caption(x + names, 48, "Поднято", 11, LIGHT, RIGHT)
		elif royale:
			caption(x + names, 48, "Статус", 11, LIGHT, RIGHT)
		elif not _state.objective.get("points", {}).is_empty():
			caption(x + names, 48, "Очки", 11, LIGHT, RIGHT)
		elif Rules.race_step(_state.rules):
			caption(x + names, 48, "Прогресс", 11, LIGHT, RIGHT)
	# For a team objective the fourth column is personal contribution.
	var scored: bool = _teams and not _state.objective.get("points", {}).is_empty()
	for i in STATS.size():
		var label: String = TERMS[i] if _teams else FULL_TERMS[i]
		if scored and i == 3:
			label = "Сек" if Rules.scenario(_state.rules) in [Rules.POINT, Rules.MOVING, Rules.PAYLOAD] else "Цель"
		caption(x + cols[i], 48, label, 11, ORANGE if scored and i == 3 else LIGHT, MID, true)
	for n in range(page * ROWS, mini(rows.size(), (page + 1) * ROWS)):
		var row: Dictionary = rows[n]
		var y := 60 + (n % ROWS + 0.5) * _row_height
		var me: bool = row.id == _state.you
		var left: bool = row.get("left", false)
		var ink := BLUE if me else (LIGHT if left or row.id == 0 else CHALK)
		if me or n % 2 == 1:
			draw_rect(Rect2(x, y - _row_height * 0.5, width, _row_height), Color(BLUE, 0.15) if me else Color(1, 1, 1, 0.034))
		var out: bool = royale and bool(_state.objective.get("out", 0) & (1 << row.slot))
		var rank := "·" if royale and not _results and not out else str(_place(n))
		caption(x + 16, y, rank, 11, ink if me else LIGHT, RIGHT)
		var end := x + names
		if Rules.scenario(_state.rules) == Rules.SURVIVAL:
			caption(end, y, str(row.get("revives", 0)), 12, ORANGE, RIGHT, true)
			end -= 42
		elif royale:
			caption(end, y, "Выбыл" if out else "Жив", 11, LIGHT if out else ORANGE, RIGHT, true)
			end -= 38
		elif row.has("objective") and not _teams:
			caption(end, y, str(row.objective), 12, ORANGE, RIGHT, true)
			end -= 38
		elif row.has("progress"):
			caption(end, y, "%d/%d" % [row.progress, _state.rules.limit], 12, ORANGE, RIGHT, true)
			end -= 48
		if left or row.get("away", false):
			end -= 40
			caption(end + 40, y, "Вышел" if left else "Нет сети", 10, LIGHT, RIGHT)
		elif _results and row.id != 0 and (row.ready or row.id == _state.host):
			end -= 13
			stroke(Vector2(end + 6, y), PackedVector2Array([Vector2(-4, 0), Vector2(-1, 3), Vector2(4, -3)]), BLUE, 1.5)
		var suffix := " (вы)" if me else ""
		var space := end - x - 23
		var name_px := _font_size(row.name + suffix, space, 13, me)
		var title := _fit(row.name, name_px, space - measure(suffix, name_px, me), me) + suffix
		caption(x + 23, y, title, name_px, ink, LEFT, me)
		for i in STATS.size():
			var value := str(row.get("objective", 0)) if scored and i == 3 else str(row[STATS[i]])
			var px := 13
			if _teams and value.length() > 3:
				px = _font_size(value, 34 if i == 3 else 22, 13, i == 0, 8)
			caption(x + cols[i], y, value, px, ink, MID, i == 0)

func _summary() -> void:
	var y := _height - 58
	if not _message.is_empty():
		caption(12, y, _fit(_message, 12, _width - 24), 12, DANGER)
		return
	var status := ""
	if _results:
		status = "Готовы %d из %d" % [_ready_count, _humans]
		if not _state.can_start and _ready_count == _humans and not _state.hint.is_empty():
			status = _state.hint.left(1) + _state.hint.substr(1).to_lower()
	var status_px := _font_size(status, 164, 12, true)
	status = _fit(status, status_px, 164, true)
	if Rules.scenario(_state.rules) == Rules.ROYALE and _my_index >= 0:
		var alive := not bool(_state.objective.get("out", 0) & (1 << _mine.slot))
		var text := "В бою   %d из %d" % [_state.red, _state.rules.size] if alive and not _results \
				else "Ваше место   %d из %d" % [_place(_my_index), _state.rules.size]
		caption(12, y, text, 12, BLUE, LEFT, true)
	elif _my_index >= 0 and _my_index / ROWS != page:
		var personal := "Вы    %d-е место     %d К     %d С     %d П     %d урона" % [
			_place(_my_index), _mine.kills, _mine.deaths, _mine.assists, _mine.damage]
		var px := _font_size(personal, _width - 32 - measure(status, status_px, true), 12, true, 9)
		caption(12, y, personal, px, BLUE, LEFT, true)
	elif not _next_arena.is_empty():
		caption(12, y, "Следующая карта  ·  " + _next_arena, 12, BLUE, LEFT, true)
	elif _results and Rules.swap_sides(_state.rules):
		caption(12, y, "В реванше меняемся сторонами", 11, LIGHT)
	elif series.active():
		caption(12, y, _reason(), 11, LIGHT)
	elif _teams and not _results and not Labels.role(_state, 0).is_empty():
		caption(12, y, "Красные — %s     Жёлтые — %s" % [Labels.role(_state, 0).to_lower(), Labels.role(_state, 1).to_lower()], 12, LIGHT)
	elif _teams:
		caption(12, y, "К   убийства       С   смерти       П   помощь", 11, LIGHT)
	if _results:
		caption(_width - 12, y, status, status_px, ORANGE if _state.can_start else LIGHT, RIGHT, true)

func _footer() -> void:
	var labels := {"close": "Закрыть", "leave": "Закончить", "lobby": "Сменить режим", "poll": "Карта",
			"again": "Ещё раз" if _host else "Хочу реванш"}
	if not _host and _mine.get("ready", false):
		labels.again = "Вы готовы"
	for i in _items.size():
		var key := _items[i]
		if key in ["series", "moments", "bracket"]:
			continue
		var box: Rect2 = _boxes[key]
		var enabled := available(key)
		var point := box.get_center()
		var primary := key in ["close", "again"]
		var text: String = labels.get(key, "")
		var px := _font_size(text, box.size.x - 10, 14, true)
		if enabled:
			panel_button(box, text, primary, _buttons.held == i, px)
			if _buttons.focus == i:
				draw_rect(box.grow(-1), COAL if primary else ORANGE, false, 1.0)
		else:
			draw_rect(box, Color(PLATE, 0.65))
			caption(point.x, point.y, text, px, LIGHT, MID, true)
		if key in ["prev", "next"]:
			var d := -3 if key == "prev" else 3
			stroke(point, PackedVector2Array([Vector2(-d,-6), Vector2(d,0), Vector2(-d,6)]), CHALK if enabled else PRESSED, 2.0)
			if key == "prev":
				caption(point.x + 37, point.y, "%d / %d" % [page + 1, pages], 12, LIGHT, MID, true)

func _draw() -> void:
	if _items.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	if series.visible or moments.visible or bracket.visible:
		return
	draw_set_transform(_origin, 0, Vector2.ONE * _scale)
	draw_rect(Rect2(0, 0, _width, _height), Color("15191cfa"))
	_header()
	if _teams:
		var width := (_width - 32) * 0.5
		_table(0, 10, width)
		_table(1, _width - width - 10, width)
	else:
		_table(0, 10, _width - 20)
	_summary()
	_footer()
