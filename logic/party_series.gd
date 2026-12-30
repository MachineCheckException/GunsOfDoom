extends "res://logic/arena_canvas.gd"
## Shared by the lobby and post-match screen. Only server snapshots advance
## the series, resolve ties or mark a submitted vote as accepted.
signal action(what: String, args: Dictionary)
const Rules = preload("res://logic/party_rules.gd")
const Front = preload("res://logic/front_menu.gd")
const Duel = preload("res://logic/duel_panel.gd")
const PANEL := Vector2(464, 252)
const VOTES := ["vote0", "vote1", "vote2"]
const ROTATE := 4
var _buttons := Front.Buttons.new()
var _boxes: Dictionary[String, Rect2] = {}
var _keys: Array[String] = []
var _series := {}
var _poll := {}
var _state := {}
var _host := false
var _decision := false
var _personal := false
var _tally: Array[Dictionary] = []
var _message := ""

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
	_message = ""
	_buttons.reset()
	return true

func open() -> void:
	if active():
		_buttons.reset()
		_message = ""
		show()
		queue_redraw()

func active() -> bool:
	return not _poll.is_empty() or not _series.is_empty()

func pending() -> bool:
	return _series.get("changed", false) or not _poll.is_empty()

func _can_vote() -> bool:
	return not _poll.is_empty() and _poll.seconds > 0

static func can_poll(rules: Dictionary) -> bool:
	return Rules.poll_arenas(rules).size() >= 3

func sync(state: Dictionary) -> void:
	var poll: Dictionary = state.get("poll", {})
	var series: Dictionary = state.get("series", {})
	var host: bool = not state.is_empty() and state.you == state.host
	var decision: bool = host and series.get("changed", false)
	var changed: bool = poll.get("arenas") != _poll.get("arenas") or _decision != decision \
			or state.get("you") != _state.get("you") or state.get("round_id") != _state.get("round_id")
	_state = state
	_host = host
	_decision = decision
	_series = series
	_poll = poll
	if not active():
		close()
		return
	if changed:
		close()
		if _decision or not _poll.is_empty():
			open()
	_personal = _state.rules.mode == Rules.FFA or _state.rules.get("series") == ROTATE
	if _personal and not _series.is_empty():
		_rank()
	var boxes: Dictionary[String, Rect2] = {"back": Rect2(10, 209, 98, 34)}
	if not _poll.is_empty():
		for i in mini(_poll.arenas.size(), VOTES.size()):
			boxes[VOTES[i]] = Rect2(10, 42 + i * 54, 444, 48)
	elif _decision:
		boxes["reset"] = Rect2(202, 209, 110, 34)
		boxes["keep"] = Rect2(318, 209, 136, 34)
	if boxes != _boxes:
		_buttons.reset()
		_keys.assign(boxes.keys())
		_boxes = boxes
	queue_redraw()

func _rank() -> void:
	_tally.clear()
	var included := {}
	var wins: Dictionary = _series.get("wins", {})
	for player: Dictionary in _state.players:
		if player.id > 0:
			_tally.append({"name": player.name, "id": player.id, "score": wins.get(player.id, 0)})
			included[player.id] = true
	for id: int in wins:
		if id not in included:
			_tally.append({"name": "Ушедший игрок", "id": id, "score": wins[id]})
	_tally.sort_custom(func(a, b): return a.score > b.score if a.score != b.score else a.id < b.id)

func title() -> String:
	if not _poll.is_empty():
		return "Выбор карты  ·  %d с" % _poll.seconds
	if _series.get("changed", false):
		return "Состав изменился"
	if _series.is_empty():
		return ""
	if _personal:
		return "Серия  ·  Мои победы  %d" % _series.wins.get(_state.you, 0)
	return "Серия   %d  :  %d" % [_series.red, _series.yellow]

func notice(message: String) -> void:
	_message = message.strip_edges()
	queue_redraw()

func button(key: String) -> Rect2:
	if not _boxes.has(key):
		return Rect2()
	var box := _boxes[key]
	return Rect2(position + box.position * scale, box.size * scale)

func _target(pos: Vector2) -> int:
	for i in _keys.size():
		if button(_keys[i]).has_point(pos):
			return i
	return Front.Buttons.NONE

func _choose(key: String) -> void:
	if not visible:
		return
	if key == "back":
		close()
	elif key in VOTES and _can_vote():
		var arena: int = _poll.arenas[VOTES.find(key)]
		if _poll.ballots.get(_state.you, -1) != arena:
			action.emit("vote", {"arena": arena})
	elif key in ["keep", "reset"] and _decision:
		action.emit("series", {"keep": key == "keep"})

func handle(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code not in [KEY_ESCAPE, KEY_TAB, KEY_LEFT, KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			if _buttons._pointer == Front.Buttons.NONE and _can_vote():
				for base: int in [KEY_1, KEY_KP_1]:
					if code >= base and code - base < _poll.arenas.size():
						_choose(VOTES[code - base])
						return
			return
	var choice := _buttons.handle(event, self, _target, _keys.size())
	if choice == Front.Buttons.BACK:
		close()
	elif choice >= 0:
		_choose(_keys[choice])

func _focus(key: String) -> bool:
	return _buttons.focus == _keys.find(key)

func _fit(text: String, px: int, width: float, bold := false) -> String:
	if measure(text, px, bold) <= width:
		return text
	while text.length() > 0 and measure(text + "…", px, bold) > width:
		text = text.left(-1)
	return text + "…"

func _ballot() -> void:
	caption(12, 19, "Следующая карта", 20, CHALK, LEFT, true)
	caption(451, 19, "%d с" % _poll.seconds, 18, ORANGE, RIGHT, true)
	var current: int = _poll.ballots.get(_state.you, -1)
	for i in mini(_poll.arenas.size(), VOTES.size()):
		var key: String = VOTES[i]
		var rect := _boxes[key]
		var arena: int = _poll.arenas[i]
		var selected := arena == current
		var y := rect.get_center().y
		var ink := ORANGE if selected else CHALK
		draw_rect(rect, PRESSED if _focus(key) else PLATE)
		if selected:
			draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), ORANGE)
		var text := Rules.arena_title(arena)
		if arena == Rules.arena(_state.rules):
			text = "Оставить текущую  ·  " + text
		caption(22, y, _fit(text, 15, 245, true), 15, ink, LEFT, true)
		if selected:
			caption(356, y, "Ваш голос", 11, ORANGE, RIGHT, true)
		caption(442, y, "Голосов  %d" % _poll.votes[i], 13, LIGHT, RIGHT, true)
	if _message.is_empty():
		var hint := "Голос можно изменить до конца отсчёта" if current >= 0 else "Без голосов останется текущая карта"
		caption(451, 226, hint, 12, LIGHT, RIGHT)

func _standings() -> void:
	var finished: bool = _series.finished
	var rotation: bool = _state.rules.get("series") == ROTATE
	var text := "Итоги серии" if finished else ("Смена пар" if rotation else "Счёт серии")
	caption(13, 19, text, 20, CHALK, LEFT, true)
	var goal := "Матчей  %d из 3" % _series.played if rotation else "До %d побед   ·   Сыграно  %d" % [
		_state.rules.get("series", 0), _series.played]
	caption(451, 19, goal, 12, LIGHT, RIGHT, true)
	if _personal:
		_personal_scores(finished)
	else:
		var high := maxi(_series.red, _series.yellow)
		for side in 2:
			var score: int = _series.red if side == 0 else _series.yellow
			var rect := Rect2(10 + 226 * side, 43, 218, 111)
			var color: Color = Duel.TEAM_COLORS[side]
			draw_rect(rect, Color(color, 0.1))
			var x := rect.get_center().x
			caption(x, 65, "Красные" if side == 0 else "Жёлтые", 15, color, MID, true)
			caption(x, 104, str(score), 44, CHALK, MID, true)
			if finished and score == high:
				caption(x, 140, "Победа в серии", 12, ORANGE, MID, true)
	var detail := "Победы в матчах" if not rotation else "Личные победы за три матча со сменой пар"
	if _series.changed:
		detail = "Состав изменился. Продолжить серию?" if _host else "Состав изменился. Решение за ведущим."
	if not _message.is_empty():
		detail = _message
	caption(232, 188, _fit(detail, 14, 438, true), 14, ORANGE if _series.changed else LIGHT, MID, true)
	if _decision:
		panel_button(_boxes.reset, "Начать заново", false, _focus("reset"), 13)
		panel_button(_boxes.keep, "Продолжить", true, _focus("keep"), 14)

func _personal_scores(finished: bool) -> void:
	var columns := 2 if _tally.size() > 6 else 1
	var width := 217 if columns == 2 else 444
	var place := 0
	var last := -1
	for i in mini(12, _tally.size()):
		var player := _tally[i]
		if player.score != last:
			place = i + 1
			last = player.score
		var x := 10 + (i / 6) * 227
		var y := 49 + (i % 6) * 22
		var me: bool = player.id == _state.you
		var ink := ORANGE if finished and place == 1 else (BLUE if me else CHALK)
		draw_rect(Rect2(x, y - 10, width, 21), Color(BLUE, 0.1) if me else PLATE)
		caption(x + 21, y, str(place), 12, LIGHT, RIGHT)
		caption(x + 31, y, _fit(player.name, 13, width - 80, me), 13, ink, LEFT, me)
		caption(x + width - 10, y, str(player.score), 15, ink, RIGHT, true)

func _draw() -> void:
	if not active():
		return
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color("15191cfa"))
	if _poll.is_empty():
		_standings()
	else:
		_ballot()
		if not _message.is_empty():
			caption(451, 226, _fit(_message, 12, 332), 12, DANGER, RIGHT)
	panel_button(_boxes.back, "Назад", false, _focus("back"), 13)
