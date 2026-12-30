extends "res://logic/arena_canvas.gd"
## The touch panel draws a live draft using the same icons and geometry as
## gameplay. This overlay only draws guides and owns input until Save/Cancel.
signal closed
const TouchLayout = preload("res://logic/touch_layout.gd")
const GearIcons = preload("res://logic/gear_icons.gd")
const Signals = preload("res://logic/signal_picker.gd")
var _rows := (TouchLayout.BUTTONS.size() + 1) / 2
const NONE := -1
const MOUSE := -2
var _pad: Control
var _layout: TouchLayout
var _selected := ""
var _list := false
var _hint := ""
var _owner := NONE
var _pressed := ""
var _drag := ""
var _from := Vector2.ZERO
var _start := Vector2.ZERO
var _moved := false
var _blocked := false

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_forget_press)
	visibility_changed.connect(_visibility)

func begin(touch: Control) -> void:
	if _layout:
		return
	_pad = touch
	_pad.begin_layout_edit()
	_layout = _pad.touch_layout
	_selected = ""
	_list = false
	_hint = ""
	_forget_press()

func cancel() -> void:
	_finish(false)

func _visibility() -> void:
	# A disconnect or focus loss may bypass the editor's own buttons.
	if not visible and _layout:
		_finish(false, false)

func _finish(save: bool, notify := true) -> void:
	if not _layout:
		return
	if not _pad.end_layout_edit(save):
		_hint = "Не удалось сохранить"
		queue_redraw()
		return
	_layout = null
	_pad = null
	_forget_press()
	if notify:
		closed.emit()

func _forget_press() -> void:
	_owner = NONE
	_pressed = ""
	_drag = ""
	_moved = false
	_blocked = false
	queue_redraw()

func _row_step() -> int:
	return mini(36, floori((_layout.safe.size.y - 56.0) / _rows))

func _card() -> Rect2:
	var span := Vector2(334, 56 + _row_step() * _rows)
	return Rect2((_layout.safe.get_center() - span * 0.5).round(), span)

func button(key: String) -> Rect2:
	var at := _layout.toolbar.position
	var center := _layout.tools.position
	if _list:
		var frame := _card()
		if key == "done" or key == "reset":
			return Rect2(frame.position + Vector2(254 if key == "done" else 178, 7), Vector2(70, 32))
		var i := TouchLayout.BUTTONS.find(key)
		var offset := Vector2(10 + (i % 2) * 160, 45 + (i >> 1) * _row_step())
		return Rect2(frame.position + offset, Vector2(154, _row_step() - 4))
	if key == "save" or key == "cancel":
		return Rect2(at + Vector2(76 if key == "save" else 0, 0), Vector2(70, 32))
	return Rect2(center + Vector2(4 if key == "buttons" else 68, 51), Vector2(60, 40))

func _action_at(pos: Vector2) -> String:
	if _list:
		for key: String in TouchLayout.BUTTONS:
			if button(key).has_point(pos):
				return key
		for action in ["reset", "done"]:
			if button(action).has_point(pos):
				return action
	else:
		for action in ["save", "cancel", "buttons", "reset" if _selected.is_empty() else "hide"]:
			if button(action).has_point(pos):
				return action
	return ""

func _apply(action: String) -> void:
	match action:
		"save":
			_finish(true)
		"cancel":
			cancel()
		"buttons":
			_list = true
		"done":
			_list = false
		"reset":
			_layout.reset()
			_selected = ""
			_list = false
			_hint = "Раскладка сброшена"
			_pad.sync_controls()
		_:
			var key := _selected if action == "hide" else action
			if _layout.toggle(key):
				_selected = key if _layout.enabled(key) else ""
				_pad.sync_controls()
				if not _list:
					_hint = "Вернуть через «Кнопки»"
			else:
				_hint = "Нет места"

func _begin(id: int, pos: Vector2) -> void:
	if _owner != NONE:
		return
	_owner = id
	_hint = ""
	_pressed = _action_at(pos)
	if _pressed.is_empty() and not _list:
		_selected = ""
		if _layout.hit("pause", pos):
			_hint = "Пауза закреплена"
		for key: String in TouchLayout.BUTTONS:
			if _layout.hit(key, pos):
				_selected = key
				_drag = key
				_start = pos
				_from = _layout.points[key]
				break
	queue_redraw()

func _move(id: int, pos: Vector2) -> void:
	if id != _owner or _drag.is_empty():
		return
	if not _moved and pos.distance_squared_to(_start) < 9:
		return
	_moved = true
	var next := _layout.clamp_center(_drag, _from + pos - _start)
	if next == _layout.points[_drag]:
		return
	_blocked = not _layout.fits(_drag, next, true)
	_layout.points[_drag] = next
	_pad.sync_controls()
	queue_redraw()

func _release(id: int, pos: Vector2, canceled := false) -> void:
	if id != _owner:
		return
	var action := ""
	if not _drag.is_empty():
		if not canceled:
			_move(id, pos)
		if _blocked or canceled:
			_layout.points[_drag] = _from
			_pad.sync_controls()
			_hint = "Место занято" if _blocked else ""
		elif _moved:
			_layout.move(_drag, _layout.points[_drag])
			_pad.sync_controls()
			_hint = "Нажмите «Сохранить»"
	elif not canceled and _pressed == _action_at(pos):
		action = _pressed
	_forget_press()
	if not action.is_empty():
		_apply(action)

func handle(event: InputEvent) -> void:
	if not _layout:
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_begin(event.index, event.position)
		else:
			_release(event.index, event.position, event.canceled)
	elif event is InputEventScreenDrag:
		_move(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin(MOUSE, event.position)
		else:
			_release(MOUSE, event.position, event.canceled)
	elif event is InputEventMouseMotion:
		_move(MOUSE, event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code == KEY_ESCAPE:
			cancel()
		elif _owner == NONE and code in [KEY_ENTER, KEY_KP_ENTER]:
			_apply("done" if _list else "save")
			queue_redraw()

const LABELS := {
	"buttons": "Кнопки", "reset": "Сброс", "save": "Сохранить", "cancel": "Отмена",
	"hide": "Скрыть", "done": "Готово", "fire": "Огонь", "move": "Движение",
	"jump": "Прыжок", "crouch": "Присесть", "aim": "Прицел", "reload": "Перезарядка",
	"armory": "Магазин", "map": "Карта", "health": "Здоровье", "weapon": "Оружие", "gear": "Снаряжение",
	"ping": "Метка"
}

func _button(key: String) -> void:
	panel_button(button(key), LABELS[key], key in ["save", "done"], key == _pressed, 11)

func _draw_list() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101316bc"))
	var box := _card()
	draw_rect(box, COAL)
	caption(box.position.x + 12, box.position.y + 22, "Кнопки на экране", 16, CHALK, LEFT, true)
	_button("reset")
	_button("done")
	for key: String in TouchLayout.BUTTONS:
		var item := button(key)
		var y := item.get_center().y
		var on := _layout.enabled(key)
		draw_rect(item, PRESSED if _pressed == key else PLATE)
		caption(item.position.x + 10, y, LABELS[key], 12, CHALK if on else LIGHT)
		toggle_switch(Vector2(item.end.x - 23, y), on)
	if not _hint.is_empty():
		caption(box.get_center().x, box.end.y - 9, _hint, 10, ORANGE, MID)

func _draw() -> void:
	if not _layout:
		return
	if _list:
		_draw_list()
		return
	if _layout.enabled("gear"):
		GearIcons.button(self,GearIcons.Gear.FRAG,_layout.points.gear)
	if _layout.enabled("ping"):
		Signals.icon(self, _layout.points.ping)
	var selected := not _selected.is_empty()
	if selected:
		var point := _layout.points[_selected]
		var ink := DANGER if _blocked else ORANGE
		if TouchLayout.RADIUS.has(_selected):
			draw_arc(point, TouchLayout.RADIUS[_selected], 0, TAU, 56, ink, 1.6, true)
		else:
			draw_rect(_layout.rect(_selected), ink, false, 1.6)
	var tools := _layout.tools
	var cx := tools.get_center().x
	var y := tools.position.y
	draw_rect(tools, Color("14181cf9"))
	caption(cx, y + 15, LABELS[_selected] if selected else "Раскладка HUD", 15, CHALK, MID, true)
	var help := "Перетащите кнопку" if selected else "Выберите кнопку"
	if _moved:
		help = "Место занято" if _blocked else "Отпустите кнопку"
	elif not _hint.is_empty():
		help = _hint
	caption(cx, y + 34, help, 10, ORANGE if _blocked or not _hint.is_empty() else LIGHT, MID)
	_button("cancel")
	_button("save")
	_button("buttons")
	_button("hide" if selected else "reset")
