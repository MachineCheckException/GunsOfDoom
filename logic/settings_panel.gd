extends "res://logic/arena_canvas.gd"
## Short pages fit the same 480 x 270 canvas as the rest of the game.
## Presses commit on release, so a drag across a row cannot change a choice.
signal closed
signal edit_hud
const Options = preload("res://logic/arena_options.gd")
const Gyro = preload("res://logic/gyro_aim.gd")
const TABS := ["Управление", "Интерфейс", "Графика", "Звук"]
const MOBILE_TABS := TABS + ["Касания", "Гироскоп"]
const MOBILE_EDGES := [11, 94, 172, 240, 294, 358, 439]
const LABELS := {
	"assist": "Автоогонь при удержании цели",
	"peek": "Наклоны у края укрытия",
	"shake": "Качание камеры", "flash": "Яркие вспышки",
	"awards": "Уведомления о сериях", "replay": "Запись повтора на время матча",
	"restore": "Вернуть прицел после перезарядки",
	"touch": "Чувствительность касаний", "mouse": "Чувствительность мыши",
	"ads": "Чувствительность в прицеле", "invert": "Инверсия по вертикали",
	"move_stick": "Стик движения", "fire_swipe": "Обзор при огне",
	"pad_look": "Скорость обзора", "pad_move_dead": "Мёртвая зона слева", "pad_look_dead": "Мёртвая зона справа",
	"swipe_invert_x": "По горизонтали", "swipe_invert_y": "По вертикали",
	"gyro_invert_x": "По горизонтали", "gyro_invert_y": "По вертикали",
	"damage": "Показывать урон и место попадания", "threat": "Направление входящего урона",
	"dot": "Цвет прицела", "stats": "Частота кадров и сеть",
	"fps": "Лимит FPS", "quality": "Качество 3D",
	"palette": "Ретро-палитра из 256 цветов", "opacity": "Непрозрачность кнопок",
	"fullscreen": "Полный экран", "sound": "Звук в игре", "gun": "Выстрелы",
	"step": "Шаги и приземления", "effects": "Перезарядка и попадания"
}
const NONE := -1
const POINTER := -2
const SCALE_DOWN := 6
const SCALE_UP := 7
const SLIDER := 8
const QUALITY_ROW := 1
const DONE := 9
const RESET := 10
const EDIT := 11
const ROW := 12
const STICK_DOWN := ROW + 4
const STICK_UP := STICK_DOWN + 3
const GYRO_MODE := STICK_UP + 3
const CALIBRATE := GYRO_MODE + 3
const COMFORT := CALIBRATE + 1
const HELP := COMFORT + 1
const PERSONAL := HELP + 1
const PAD := PERSONAL + 1
const STICK_INSET := 10.0
const PANEL := Vector2(448, 250)
var page := 0
var _tabs := TABS
var _focus := 0
var _id := NONE
var _pressed := NONE
var _start := Vector2.ZERO
var _thumb := 0.0
var _confirm := false
var _save_failed := false
var _game
var _prefs: Options
var collection := preload("res://logic/personal_panel.gd").new()

func _ready() -> void:
	add_child(collection)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_cancel_touch)
	visibility_changed.connect(_visibility)
	set_process(false)

func begin(game) -> void:
	_game = game
	_prefs = game.options
	_tabs = MOBILE_TABS if game.mobile else TABS
	if page >= _tabs.size():
		page = 0
	_focus = 0
	_confirm = false
	_cancel_touch()

func _cancel_touch() -> void:
	_id = NONE
	_pressed = NONE
	queue_redraw()

func _visibility() -> void:
	_cancel_touch()
	if not visible and _game:
		collection.close()
		_stop_calibration()

func _stop_calibration() -> void:
	set_process(false)
	_game.touch.gyro.cancel_calibration()

func _process(delta: float) -> void:
	if not is_visible_in_tree() or page != Options.GYRO_TAB:
		_stop_calibration()
		return
	if _game.touch.measure_gyro(delta):
		_save_failed = not _prefs.save_calibration(_game.touch.gyro)
	if _game.touch.gyro.calibration != Gyro.Calibration.SAMPLING:
		set_process(false)
	queue_redraw()

func _origin() -> Vector2:
	return ((size - PANEL) * 0.5).round()

func rect(action: int) -> Rect2:
	if action == PAD:
		return Rect2(109, 210, 85, 32)
	if action == PERSONAL:
		return Rect2(275, 2, 85, 29)
	if action == HELP:
		return Rect2(212, 2, 60, 29)
	if action == COMFORT:
		return Rect2(131, 2, 78, 29)
	if page == Options.PAD_TAB and action >= ROW:
		if action >= STICK_DOWN and action < GYRO_MODE:
			var y := 69 + (action - STICK_DOWN) % 3 * 35
			return Rect2(145 if action < STICK_UP else 405, y, 32, 32)
		if action < ROW + 3:
			return Rect2(181, 69 + (action - ROW) * 35, 220, 32)
		return Rect2()
	if page == Options.GYRO_TAB and action >= ROW:
		if action >= GYRO_MODE and action < CALIBRATE:
			return Rect2(145 + (action - GYRO_MODE) * 98, 69, 96, 32)
		match action:
			ROW + 1: return Rect2(181, 104, 220, 32)
			STICK_DOWN + 1: return Rect2(145, 104, 32, 32)
			STICK_UP + 1: return Rect2(405, 104, 32, 32)
			ROW + 2, ROW + 3: return Rect2(145 + (action - ROW - 2) * 148, 139, 144, 32)
			CALIBRATE: return Rect2(11, 174, 128, 32)
		return Rect2()
	if page == Options.STICKS_TAB and action >= ROW:
		if action == ROW + 2 or action == ROW + 3:
			return Rect2(145 + (action - ROW - 2) * 148, 173, 144, 32)
		var y := 85 + (action - ROW) % 2 * 52
		if action == ROW or action == ROW + 1:
			return Rect2(51, y, 346, 32)
		if action in [STICK_DOWN, STICK_DOWN + 1, STICK_UP, STICK_UP + 1]:
			y = 85 + (action - STICK_DOWN) % 3 * 52
			return Rect2(11 if action < STICK_UP else 401, y, 36, 32)
		return Rect2()
	if action in [SCALE_DOWN, SCALE_UP, SLIDER]:
		var row := rect(ROW + QUALITY_ROW)
		if action == SLIDER:
			return Rect2(row.end.x - 172, row.position.y, 172, row.size.y)
		return Rect2(row.end.x - (305 if action == SCALE_DOWN else 214), row.position.y, 33, row.size.y)
	if action == DONE:
		return Rect2(329, 210, 108, 32)
	if action == RESET:
		return Rect2(200, 210, 123, 32)
	if action == EDIT:
		return Rect2(11, 210, 93, 32)
	if action >= 0 and action < _tabs.size():
		if _tabs.size() == MOBILE_TABS.size():
			return Rect2(MOBILE_EDGES[action], 33, MOBILE_EDGES[action + 1] - MOBILE_EDGES[action] - 2, 32)
		return Rect2(11 + action * 107, 34, 105, 30)
	if action < ROW or action >= STICK_DOWN:
		return Rect2()
	return Rect2(11, 69 + (action - ROW) * 35, 426, 33)

func _key(row: int) -> String:
	return _prefs.rows(page)[row]

func _target(pos: Vector2) -> int:
	if rect(PAD).has_point(pos):
		return PAD
	if rect(PERSONAL).has_point(pos):
		return PERSONAL
	if rect(HELP).has_point(pos):
		return HELP
	if rect(COMFORT).has_point(pos):
		return COMFORT
	for tab in _tabs.size():
		if rect(tab).has_point(pos):
			return tab
	if page == Options.GYRO_TAB:
		if _game.touch.gyro.available:
			for action in range(ROW + 1, CALIBRATE + 1):
				if rect(action).has_point(pos):
					return action
		for action: int in [DONE, RESET, EDIT]:
			if rect(action).has_point(pos) and (action != RESET or _game.touch.gyro.available):
				return action
		return NONE
	for row in _prefs.rows(page).size():
		if page == Options.PAD_TAB or (page == Options.STICKS_TAB and row < 2):
			for part: int in [STICK_DOWN, STICK_UP]:
				if rect(part + row).has_point(pos):
					return part + row
		if rect(ROW + row).has_point(pos):
			if _key(row) == "quality":
				for part: int in [SCALE_DOWN, SCALE_UP, SLIDER]:
					if rect(part).has_point(pos):
						return part
				return NONE
			return ROW + row
	for action: int in [DONE, RESET, EDIT]:
		if rect(action).has_point(pos):
			return action
	return NONE

func _adjust(row: int, step: int) -> void:
	if page == Options.GYRO_TAB and not _game.touch.gyro.available:
		return
	_focus = row
	_confirm = false
	var key := _key(row)
	var count: int = Options.CHOICES[key].size()
	var next: int = _prefs.values[key] + step
	var bounded := key in ["quality", "gyro_mode"] or _slider(ROW + row)
	var index := clampi(next, 0, count - 1) if bounded else wrapi(next, 0, count)
	if index == _prefs.values[key]:
		return
	_save_failed = not _prefs.change(_game, key, index)
	queue_redraw()

func _slider(id: int) -> bool:
	return id == SLIDER or (page == Options.STICKS_TAB and id in [ROW, ROW + 1]) \
			or (page == Options.PAD_TAB and id >= ROW and id < ROW + 3) \
			or (page == Options.GYRO_TAB and id == ROW + 1)

func _slider_at(id: int, x: float) -> float:
	var track := rect(id)
	var inset := 28.0 if id == SLIDER else STICK_INSET
	var key := "quality" if id == SLIDER else _key(id - ROW)
	var fraction := clampf((x - track.position.x - inset) / (track.size.x - inset * 2.0), 0.0, 1.0)
	return fraction * (Options.CHOICES[key].size() - 1)

func _drag_area(id: int) -> Rect2:
	# A thumb can overshoot an end stop without pressing the adjacent button.
	return rect(id) if id == SLIDER else rect(id).grow_individual(40, 5, 40, 5)

func _scale_step(step: int) -> void:
	_focus = QUALITY_ROW
	_confirm = false
	var next: int = _prefs.values.scale + step
	if next >= 0 and next < Options.SCALE.size():
		_save_failed = not _prefs.change(_game, "scale", next)

func _activate(id: int, x := 400.0) -> void:
	if id == NONE:
		return
	if id != RESET:
		_confirm = false
	if id == PERSONAL:
		_stop_calibration()
		collection.open(_game.online and not _game.bot_mode)
	elif id == PAD:
		_stop_calibration()
		page = 0 if page == Options.PAD_TAB else Options.PAD_TAB
		_focus = 0
	elif id in [COMFORT, HELP]:
		_stop_calibration()
		page = Options.COMFORT_TAB if id == COMFORT else Options.HELP_TAB
		_focus = 0
	elif id < _tabs.size():
		if page == Options.GYRO_TAB and id != page:
			_stop_calibration()
		page = id
		_focus = 0
	elif page == Options.GYRO_TAB and not _game.touch.gyro.available and id not in [EDIT, DONE]:
		return
	elif page == Options.GYRO_TAB and id == CALIBRATE:
		if is_processing():
			_stop_calibration()
		else:
			_game.touch.gyro.begin_calibration()
			set_process(true)
	elif page == Options.GYRO_TAB and id >= GYRO_MODE and id < CALIBRATE:
		_focus = 0
		_save_failed = not _prefs.change(_game, "gyro_mode", id - GYRO_MODE)
	elif _slider(id):
		_focus = QUALITY_ROW if id == SLIDER else id - ROW
		_save_failed = not _prefs.change(_game, _key(_focus), roundi(_slider_at(id, x)))
	elif id >= STICK_UP:
		_adjust(id - STICK_UP, 1)
	elif id >= STICK_DOWN:
		_adjust(id - STICK_DOWN, -1)
	elif id == SCALE_DOWN or id == SCALE_UP:
		_scale_step(-1 if id == SCALE_DOWN else 1)
	elif id == DONE:
		closed.emit()
	elif id == EDIT:
		edit_hud.emit()
	elif id == RESET:
		if _confirm:
			if page == Options.GYRO_TAB:
				_stop_calibration()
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
		if _slider(_pressed):
			_thumb = _slider_at(_pressed, local.x)
		queue_redraw()
	elif not down and _id == id:
		var action := _pressed
		_cancel_touch()
		if _slider(action):
			if _drag_area(action).has_point(local):
				_activate(action, local.x)
		elif action == _target(local) and _start.distance_to(local) <= 24.0:
			_activate(action, local.x)

func _drag(local: Vector2) -> void:
	if _slider(_pressed) and _drag_area(_pressed).has_point(local):
		# Preview only. Rebuilding distant actors while dragging would stall
		# the input loop, and a canceled gesture must leave the file alone.
		_thumb = _slider_at(_pressed, local.x)
		queue_redraw()
	elif _slider(_pressed) or _start.distance_to(local) > 24.0:
		_cancel_touch()

func handle(event: InputEvent) -> void:
	if collection.visible:
		collection.handle(event)
		return
	if event is InputEventScreenTouch:
		if event.canceled:
			if event.index == _id:
				_cancel_touch()
		else:
			_point(event.index, event.position, event.pressed)
	elif event is InputEventScreenDrag and event.index == _id:
		_drag(event.position - _origin())
	elif event is InputEventMouseMotion and _id == POINTER:
		_drag(event.position - _origin())
	elif event is InputEventMouseButton and not _game.mobile and event.button_index == MOUSE_BUTTON_LEFT:
		if event.canceled:
			if _id == POINTER:
				_cancel_touch()
		else:
			_point(POINTER, event.position, event.pressed)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		_cancel_touch()
		match key:
			KEY_ESCAPE, KEY_F1: closed.emit()
			KEY_TAB:
				var current := 0 if page == Options.PAD_TAB else page
				_activate(wrapi(current + (-1 if event.shift_pressed else 1), 0, _tabs.size()))
			KEY_G: _activate(PAD)
			KEY_7: _activate(COMFORT)
			KEY_8: _activate(HELP)
			KEY_9: _activate(PERSONAL)
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
				if key - KEY_1 < _tabs.size():
					_activate(key - KEY_1)
			KEY_UP, KEY_W: _focus = wrapi(_focus - 1, 0, _prefs.rows(page).size())
			KEY_DOWN, KEY_S: _focus = wrapi(_focus + 1, 0, _prefs.rows(page).size())
			KEY_LEFT, KEY_A: _adjust(_focus, -1)
			KEY_RIGHT, KEY_D, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _adjust(_focus, 1)
			KEY_MINUS, KEY_KP_SUBTRACT:
				if _key(_focus) == "quality":
					_scale_step(-1)
				elif page in [Options.STICKS_TAB, Options.GYRO_TAB, Options.PAD_TAB]:
					_adjust(_focus, -1)
			KEY_PLUS, KEY_EQUAL, KEY_KP_ADD:
				if _key(_focus) == "quality":
					_scale_step(1)
				elif page in [Options.STICKS_TAB, Options.GYRO_TAB, Options.PAD_TAB]:
					_adjust(_focus, 1)
			KEY_K:
				if page == Options.GYRO_TAB:
					_activate(CALIBRATE)
			KEY_H: _activate(EDIT)
			KEY_R: _activate(RESET)
		queue_redraw()

func _step_button(id: int, increase: bool, enabled: bool, inset: int) -> void:
	var button := rect(id)
	var c := button.get_center()
	var ink := CHALK if enabled else Color(LIGHT, 0.32)
	draw_rect(button.grow(-inset), PRESSED if _pressed == id and enabled else PLATE)
	draw_rect(Rect2(c - Vector2(4.5, 0.8), Vector2(9, 1.6)), ink)
	if increase:
		draw_rect(Rect2(c - Vector2(0.8, 4.5), Vector2(1.6, 9)), ink)

func _stick_slider(index: int) -> void:
	var id := ROW + index
	var key := _key(index)
	var track := rect(id)
	var moving := _pressed == id
	var value: int = roundi(_thumb) if moving else _prefs.values[key]
	var last: int = Options.CHOICES[key].size() - 1
	var percent := roundi(Options.CHOICES[key][value] * 100.0)
	var y := track.get_center().y
	var hint := "Переход от ходьбы к бегу" if index == 0 else "100% — обычный обзор"
	caption(18, y - 25, LABELS[key], 14, CHALK, LEFT, true)
	caption(139, y - 25, hint, 12, LIGHT)
	caption(430, y - 25, "%d%%" % percent, 15, ORANGE, RIGHT, true)
	_step_button(STICK_DOWN + index, false, value > 0, 0)
	_step_button(STICK_UP + index, true, value < last, 0)
	_rail(track, value, last, moving)

func _rail(track: Rect2, value: int, last: int, moving: bool) -> void:
	var y := track.get_center().y
	var start := Vector2(track.position.x + STICK_INSET, y)
	var step := Vector2((track.size.x - STICK_INSET * 2.0) / last, 0)
	var thumb := start + step * value
	draw_line(start, start + step * last, PRESSED, 2.5, true)
	if value > 0:
		draw_line(start, thumb, ORANGE, 2.5, true)
	for i in last + 1:
		draw_circle(start + step * i, 2.1, ORANGE if i <= value else LIGHT, true, -1, true)
	draw_circle(thumb, 8, COAL, true, -1, true)
	draw_circle(thumb, 6.5, CHALK if moving else ORANGE, true, -1, true)

func _axis_toggle(index: int) -> void:
	var key := _key(index)
	var box := rect(ROW + index)
	var y := box.get_center().y
	if index == 2:
		caption(18, y, "Инверсия" if page == Options.GYRO_TAB else "Инверсия огня", 13, CHALK, LEFT, true)
	draw_rect(box, PRESSED if _pressed == ROW + index else PLATE)
	caption(box.position.x + 8, y, LABELS[key], 12, CHALK)
	toggle_switch(Vector2(box.end.x - 22, y), bool(_prefs.values[key]))

func _pad_page() -> void:
	for index in _prefs.rows(page).size():
		var id := ROW + index
		var track := rect(id)
		var y := track.get_center().y
		var key := _key(index)
		var moving := _pressed == id
		var value: int = roundi(_thumb) if moving else _prefs.values[key]
		var last: int = Options.CHOICES[key].size() - 1
		if _focus == index:
			draw_rect(Rect2(11, y - 16, 130, 32), PLATE)
			draw_rect(Rect2(11, y - 16, 2, 32), ORANGE)
		caption(18, y - 7, LABELS[key], 12, CHALK, LEFT, true)
		caption(18, y + 7, "%d%%" % roundi(Options.CHOICES[key][value] * 100), 12, ORANGE, LEFT, true)
		_step_button(STICK_DOWN + index, false, value > 0, 0)
		_step_button(STICK_UP + index, true, value < last, 0)
		_rail(track, value, last, moving)
	var hint := "Правый стик поворачивает камеру. L2 — прицел, R2 — огонь."
	if _focus == 1:
		hint = "Если боец сам идёт вперёд или вбок, увеличь зону левого стика."
	elif _focus == 2:
		hint = "Если камера поворачивается сама, увеличь зону правого стика."
	caption(18, 182, hint, 12, LIGHT)
	caption(18, 198, "R3 — нож      L1 — действие      R1 — снаряжение      Вниз — магазин", 12, LIGHT)

func _gyro_page() -> void:
	var gyro: Gyro = _game.touch.gyro
	if not gyro.available:
		caption(224, 110, "Гироскоп недоступен", 18, CHALK, MID, true)
		caption(224, 137, "На устройстве не обнаружен датчик вращения", 13, LIGHT, MID)
		caption(224, 159, "Для прицеливания ведите пальцем по экрану", 12, LIGHT, MID)
		return
	caption(18, 85, "Режим", 13, CHALK, LEFT, true)
	for i in Options.GYRO_MODE.size():
		panel_button(rect(GYRO_MODE + i), Options.GYRO_MODE[i], gyro.mode == i, _pressed == GYRO_MODE + i, 13)
	var moving := _pressed == ROW + 1
	var value: int = roundi(_thumb) if moving else _prefs.values.gyro_speed
	var last := Options.GYRO_SPEED.size() - 1
	caption(18, 113, "Чувствительность", 12, CHALK, LEFT, true)
	caption(18, 127, "%d%%" % roundi(Options.GYRO_SPEED[value] * 100), 12, ORANGE, LEFT, true)
	_step_button(STICK_DOWN + 1, false, value > 0, 0)
	_step_button(STICK_UP + 1, true, value < last, 0)
	_rail(rect(ROW + 1), value, last, moving)
	_axis_toggle(2)
	_axis_toggle(3)
	var measuring := gyro.calibration == Gyro.Calibration.SAMPLING
	panel_button(rect(CALIBRATE), "Отменить" if measuring else "Калибровать", false, _pressed == CALIBRATE, 13)
	var hint := "Положите телефон на ровную поверхность"
	var color := LIGHT
	match gyro.calibration:
		Gyro.Calibration.SAMPLING:
			hint = "Не двигайте телефон   %d%%" % roundi(gyro.progress() * 100)
			draw_rect(Rect2(153, 202, 278, 2), PLATE)
			draw_rect(Rect2(153, 202, 278 * gyro.progress(), 2), ORANGE)
		Gyro.Calibration.DONE:
			hint = "Калибровка завершена"
			color = BLUE
		Gyro.Calibration.MOVED:
			hint = "Телефон двигался. Попробуйте ещё раз"
			color = DANGER
		Gyro.Calibration.INTERRUPTED:
			hint = "Замер прерван. Повторите калибровку"
			color = DANGER
	caption(153, 190, hint, 12, color)

func _quality_slider(box: Rect2) -> void:
	var moving := _pressed == SLIDER
	var value: float = _thumb if moving else float(_prefs.values.quality)
	var preset := roundi(value)
	var scale_index: int = Options.PRESET_SCALE[preset] if moving else _prefs.values.scale
	var mid := box.get_center().y
	_step_button(SCALE_DOWN, false, scale_index > 0, 3)
	_step_button(SCALE_UP, true, scale_index < Options.SCALE.size() - 1, 3)
	var percent := roundi(Options.SCALE[scale_index] * 100.0)
	caption(box.end.x - 243, mid - 5, "Масштаб", 9, LIGHT, MID)
	caption(box.end.x - 243, mid + 6, "%d%%" % percent, 12, CHALK, MID, true)
	var track := rect(SLIDER)
	var first := Vector2(track.position.x + 28, mid + 6)
	var step := Vector2((track.size.x - 56) * 0.5, 0)
	draw_line(first, first + step * 2, PRESSED, 2.2, true)
	if value > 0:
		draw_line(first, first + step * value, ORANGE, 2.2, true)
	for i in Options.QUALITY.size():
		var point := first + step * i
		draw_circle(point, 2.6, ORANGE if i <= value else LIGHT, true, -1.0, true)
		caption(point.x, mid - 7.0, Options.QUALITY[i].capitalize(), 11, ORANGE if preset == i else LIGHT, MID, true)
	var handle := first + step * value
	draw_circle(handle, 6, COAL, true, -1, true)
	draw_circle(handle, 5, CHALK if moving else ORANGE, true, -1, true)

func _choice(index: int) -> void:
	var key := _key(index)
	var box := rect(ROW + index)
	var y := box.get_center().y
	if _pressed == ROW + index or ((_game.gamepad.device >= 0 or not _game.mobile) and _focus == index):
		draw_rect(box, Color(CHALK, 0.08))
	if index != 3:
		draw_line(box.end - Vector2(box.size.x, -1), box.end + Vector2(0, 1), DIVIDER, 0.5)
	caption(18, y - 0.5, LABELS[key], 13)
	var value: int = _prefs.values[key]
	if key == "quality":
		_quality_slider(box)
	elif Options.CHOICES[key] == Options.TOGGLE:
		toggle_switch(Vector2(415, y), bool(value))
	else:
		for side: int in [-1, 1]:
			var a := Vector2(353 + side * 62, y)
			stroke(a, [Vector2(-2.2 * side, -4.4), Vector2(2.2 * side, 0), Vector2(-2.2 * side, 4.4)], LIGHT, 1.6)
		var ink: Color = Options.TINT[value] if key == "dot" else CHALK
		var choice := _prefs.display(key)
		if key in ["mouse", "touch", "dot"]:
			choice = choice.capitalize()
		caption(353, y, choice, 13, ink, MID, true)

func _draw() -> void:
	if not _prefs:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform(_origin())
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color("15191cfa"))
	caption(16, 17, "Настройки", 20, CHALK, LEFT, true)
	panel_button(rect(COMFORT), "Эффекты", page == Options.COMFORT_TAB, _pressed == COMFORT, 12)
	panel_button(rect(HELP), "Бой", page == Options.HELP_TAB, _pressed == HELP, 12)
	panel_button(rect(PERSONAL), "Коллекция" if _game.mobile else "9   Коллекция", false, _pressed == PERSONAL, 12)
	var live: bool = _game.online and not _game.bot_mode
	if _save_failed:
		caption(436, 17, "Не сохранено", 10, DANGER, RIGHT)
	elif live:
		caption(431, 17, "Идёт бой", 11, ORANGE, RIGHT)
	elif not _game.mobile:
		caption(431, 17, "Esc   Назад", 10, LIGHT, RIGHT)
	for tab in _tabs.size():
		var box := rect(tab)
		var selected := page == tab
		draw_rect(box, PRESSED if _pressed == tab else PLATE)
		var ink := ORANGE if selected else LIGHT
		caption(box.get_center().x, box.get_center().y - 0.5, _tabs[tab], 13, ink, MID, true)
		if selected:
			draw_rect(Rect2(box.position.x, box.end.y - 2, box.size.x, 2), ORANGE)
	if page == Options.GYRO_TAB:
		_gyro_page()
	elif page == Options.PAD_TAB:
		_pad_page()
	else:
		for row in _prefs.rows(page).size():
			if page != Options.STICKS_TAB:
				_choice(row)
			elif row < 2:
				_stick_slider(row)
			else:
				_axis_toggle(row)
	if page == Options.HELP_TAB:
		caption(18, 151, "Автоогонь доступен в тире, против бота и с разрешения ведущего.", 11, LIGHT)
		caption(18, 169, "Удерживай цель на мушке. Наводить оружие нужно вручную.", 11, LIGHT)
		var tip := "В прицеле слегка отклони стик вбок у угла." if _game.mobile else "В прицеле удерживай Alt и A или D у угла."
		caption(18, 193, tip, 11, ORANGE)
	panel_button(rect(EDIT), "Раскладка HUD", false, _pressed == EDIT, 12)
	panel_button(rect(PAD), "Геймпад", page == Options.PAD_TAB, _pressed == PAD, 13)
	if page != Options.GYRO_TAB or _game.touch.gyro.available:
		panel_button(rect(RESET), "Подтвердить" if _confirm else "Сбросить вкладку", false, _pressed == RESET, 12)
	panel_button(rect(DONE), "Готово", true, _pressed == DONE)
