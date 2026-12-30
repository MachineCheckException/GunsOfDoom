extends "res://logic/arena_canvas.gd"
## Shared by settings and post-match details. All actions stay in the local
## profile, including when play continues behind the settings panel.
const Book = preload("res://logic/personal_log.gd")
const Front = preload("res://logic/front_menu.gd")
const PANEL := Vector2(464, 252)
const PREV := Rect2(304, 47, 42, 37)
const NEXT := Rect2(408, 47, 42, 37)
var book: Book
var index := 0
var _confirm := false
var _live := false
var _buttons := Front.Buttons.new()
var _boxes: Dictionary[String, Rect2] = {}
var _keys: Array[String] = []
var _zoom := 1.0
var _offset := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	hide()

func bind(logbook: Book) -> void:
	book = logbook
	book.changed.connect(_layout)

func open(live := false) -> void:
	if not book:
		return
	_live = live
	_confirm = false
	index = 0
	show()
	_layout()

func close() -> void:
	hide()
	_confirm = false
	_buttons.reset()

func back() -> bool:
	if not visible:
		return false
	if _confirm:
		_confirm = false
		_layout()
	else:
		close()
	return true

func _layout() -> void:
	if not visible or not book:
		return
	_zoom = clampf(minf(size.x / PANEL.x, size.y / PANEL.y), .01, 1)
	_offset = ((size - PANEL * _zoom) * .5).round()
	_boxes.clear()
	index = clampi(index,0,maxi(0,book.history.size()-1))
	if _confirm:
		_boxes.cancel = Rect2(44, 153, 182, 38)
		_boxes.erase_all = Rect2(238, 153, 182, 38)
	else:
		_boxes.back = Rect2(14,206,100,37)
		if book.history.size() > 1:
			_boxes.prev = PREV
			_boxes.next = NEXT
		if not book.history.is_empty() or not book.error.is_empty():
			_boxes.clear_log = Rect2(338,206,112,37)
	_keys.assign(_boxes.keys())
	_buttons.reset(0 if _confirm else Front.Buttons.NONE)
	queue_redraw()

func button(key: String) -> Rect2:
	if not _boxes.has(key):
		return Rect2()
	var area := _boxes[key]
	return get_global_transform() * Rect2(_offset + area.position * _zoom, area.size * _zoom)

func _target(pos: Vector2) -> int:
	for i in _keys.size():
		if button(_keys[i]).has_point(pos):
			return i
	return Front.Buttons.NONE

func _select(key: String) -> void:
	match key:
		"back", "cancel":
			back()
		"prev", "next":
			index = posmod(index + (1 if key == "next" else -1), book.history.size())
			queue_redraw()
		"clear_log":
			_confirm = true
			_layout()
		"erase_all":
			_confirm = false
			book.clear()

func handle(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code in [KEY_ESCAPE,KEY_F1]:
			back()
			return
		if _buttons._pointer != Front.Buttons.NONE:
			return
		if not _confirm and code in [KEY_PAGEUP, KEY_PAGEDOWN, KEY_LEFT, KEY_RIGHT] and _boxes.has("next"):
			_select("next" if code in [KEY_RIGHT,KEY_PAGEDOWN] else "prev")
			return
		if not _confirm and code == KEY_R and _boxes.has("clear_log"):
			_select("clear_log")
			return
		# Numeric shortcuts on the parent must not change or erase a profile.
		if code not in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_TAB,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
			return
		if code in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] and _buttons.focus < 0:
			_buttons.focus = 0
	var choice := _buttons.handle(event,self,_target,_keys.size())
	if choice >= 0:
		_select(_keys[choice])

func _button(key: String, text: String, primary := false) -> void:
	var box := _boxes[key]
	var item := _keys.find(key)
	panel_button(box,text,primary,_buttons.held == item,13)
	if _buttons.focus == item:
		draw_rect(box.grow(-1),CHALK if primary else ORANGE,false,1)

func _draw() -> void:
	if not book:
		return
	draw_rect(Rect2(Vector2.ZERO,size),Color("0d1116ef"))
	draw_set_transform(_offset,0,Vector2.ONE*_zoom)
	draw_rect(Rect2(Vector2.ZERO,PANEL),Color("15191c"))
	caption(14,21,"Коллекция",20,CHALK,LEFT,true)
	caption(450,21,"Бой продолжается" if _live else "На этом устройстве",11,ORANGE if _live else LIGHT,RIGHT)
	draw_line(Vector2(14,40),Vector2(450,40),DIVIDER)
	if _confirm:
		_warning()
		return
	_journal()
	_button("back","Назад")
	if _boxes.has("clear_log"):
		_button("clear_log","Очистить")
	if not book.error.is_empty():
		caption(224,224,book.error,10,DANGER,MID)
	else:
		caption(224,224,"14 вечеров  ·  новый день с 04:00",11,LIGHT,MID)

func _warning() -> void:
	caption(232,85,"Очистить личный журнал?",20,CHALK,MID,true)
	caption(232,115,"Итоги всех вечеров на этом устройстве будут удалены.",13,LIGHT,MID)
	_button("cancel","Отмена",true)
	_button("erase_all","Удалить итоги")

func _journal() -> void:
	if book.history.is_empty():
		caption(232,102,"Итоги вечера",19,CHALK,MID,true)
		caption(232,133,"Завершите матч в комнате друзей.",14,LIGHT,MID)
		caption(232,154,"Здесь появятся ваши результаты без тренировок.",12,LIGHT,MID)
		return
	var row := book.history[index]
	caption(14,64,Book.date(row.day),19,CHALK,LEFT,true)
	if row.bots:
		caption(126,65,"Матчей с ботами   %d" % row.bots,11,LIGHT)
	if _boxes.has("prev"):
		for key: String in ["prev","next"]:
			_button(key,"")
			var arm := 4 if key == "prev" else -4
			stroke(_boxes[key].get_center(),[Vector2(arm,-6),Vector2(-arm,0),Vector2(arm,6)],CHALK,2)
		caption(377,65,"%d / %d" % [index+1,book.history.size()],12,LIGHT,MID,true)
	_metrics(89,["Матчи","Победы","Ничьи","Поражения","Игрок матча"],
			[row.matches,row.wins,row.ties,row.matches-row.wins-row.ties,row.best],ORANGE)
	_metrics(133,["Убийства","Смерти","Помощь","Урон","Спасения"],
			[row.kills,row.deaths,row.assists,row.damage,row.revives],BLUE)
	var arena := Book.Rules.arena_title(row.arena)
	var title := Book.Rules.title(row.scenario)
	caption(17,188,"Последний матч",11,LIGHT)
	caption(111,188,title + ("   ·   " + arena if arena else ""),12,CHALK,LEFT,true)

func _metrics(y: int, names: Array, values: Array, ink: Color) -> void:
	draw_rect(Rect2(14,y,436,42),Color(CHALK,.045))
	for i in names.size():
		var x := 58 + i*87
		var text := str(values[i])
		caption(x,y+14,text,17 if text.length() <= 7 else 13,ink,MID,true)
		caption(x,y+31,names[i],10,LIGHT,MID)
