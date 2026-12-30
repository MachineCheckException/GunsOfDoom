extends "res://logic/arena_canvas.gd"
## Shared by settings and post-match details. All actions stay in the local
## profile, including when play continues behind the settings panel.
const Book = preload("res://logic/personal_log.gd")
const Patches = Book.Patches
const Finishes = Book.Finishes
const PROFILE := preload("res://art/ui/weapons/pulse.png")
const PREVIEW := preload("res://shaders/finish_preview.gdshader")
const Front = preload("res://logic/front_menu.gd")
const PANEL := Vector2(464, 252)
const PREV := Rect2(304, 47, 42, 37)
const NEXT := Rect2(408, 47, 42, 37)
var book: Book
var index := 0
var tab := "journal"
var _confirm := false
var _live := false
var _buttons := Front.Buttons.new()
var _boxes: Dictionary[String, Rect2] = {}
var _keys: Array[String] = []
var _zoom := 1.0
var _offset := Vector2.ZERO
var _examples: Node2D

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
	tab = "journal"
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
		_boxes.journal = Rect2(119,1,69,37)
		_boxes.patches = Rect2(192,1,76,37)
		_boxes.finishes = Rect2(272,1,62,37)
		if tab == "patches":
			for id in range(1, Patches.TITLES.size()+1):
				if Patches.available(book.unlocked, id):
					_boxes["patch_%d" % id] = _card(id-1)
		elif tab == "finishes":
			for i in Finishes.TITLES.size():
				_boxes["finish_%d" % i] = _card(i)
		elif book.history.size() > 1:
			_boxes.prev = PREV
			_boxes.next = NEXT
		if not book.history.is_empty() or book.patch or book.finish or not book.error.is_empty():
			_boxes.clear_log = Rect2(338,206,112,37)
	_keys.assign(_boxes.keys())
	_buttons.reset(0 if _confirm else Front.Buttons.NONE)
	_examples_layout()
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

static func _card(i: int) -> Rect2:
	return Rect2(14 + i%3*147, 46 + int(i/3)*78, 142, 73)

func _select(key: String) -> void:
	match key:
		"back", "cancel":
			back()
		"journal", "patches", "finishes":
			tab = key
			_layout()
		"prev", "next":
			index = posmod(index + (1 if key == "next" else -1), book.history.size())
			queue_redraw()
		"clear_log":
			_confirm = true
			_layout()
		"erase_all":
			_confirm = false
			book.clear()
		_:
			var focus := _buttons.focus
			if key.begins_with("patch_"):
				var id := key.trim_prefix("patch_").to_int()
				book.select_patch(0 if book.patch == id else id)
			elif key.begins_with("finish_"):
				book.select_finish(key.trim_prefix("finish_").to_int())
			if focus >= 0:
				_buttons.focus = _keys.find(key)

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
		if not _confirm and code in [KEY_1, KEY_2, KEY_3]:
			_select(["journal", "patches", "finishes"][code - KEY_1])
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
	_button("journal","Вечера",tab == "journal")
	_button("patches","Нашивки",tab == "patches")
	_button("finishes","Цвета",tab == "finishes")
	if tab == "journal":
		_journal()
	elif tab == "finishes":
		_finishes()
	else:
		_patches()
	_button("back","Назад")
	if _boxes.has("clear_log"):
		_button("clear_log","Очистить")
	if not book.error.is_empty():
		caption(224,224,book.error,10,DANGER,MID)
	elif tab == "patches":
		caption(224,224,"Нажмите ещё раз, чтобы снять" if book.patch else "Выберите нашивку для итогов матча",11,LIGHT,MID)
	elif tab == "finishes":
		caption(224,224,"Цвет оружия виден только вам",11,LIGHT,MID)
	else:
		caption(224,224,"14 вечеров  ·  новый день с 04:00",11,LIGHT,MID)

func _warning() -> void:
	caption(232,73,"Очистить коллекцию?",20,CHALK,MID,true)
	caption(232,103,"Все итоги и заработанные нашивки будут удалены с устройства.",13,LIGHT,MID)
	caption(232,124,"Оружие вернётся к заводской расцветке.",13,LIGHT,MID)
	_button("cancel","Отмена",true)
	_button("erase_all","Удалить всё")

func _examples_layout() -> void:
	if tab != "finishes" or _confirm:
		if _examples:
			_examples.hide()
		return
	if not _examples:
		_examples = Node2D.new()
		var paint := ShaderMaterial.new()
		paint.shader = PREVIEW
		_examples.material = paint
		_examples.draw.connect(_preview)
		add_child(_examples)
	_examples.position = _offset
	_examples.scale = Vector2.ONE * _zoom
	_examples.show()

func _preview() -> void:
	for i in Finishes.TITLES.size():
		var image := Rect2(_card(i).position + Vector2(12,6), Vector2(118,38))
		_examples.draw_texture_rect(PROFILE,image,false,Finishes.COLORS[i])

func _finishes() -> void:
	for i in Finishes.TITLES.size():
		var item := _keys.find("finish_%d" % i)
		var box := _card(i)
		var at := box.position
		var active := book.finish == i
		var swatch: Color = Finishes.COLORS[i]
		draw_rect(box, PRESSED if _buttons.held == item else PLATE)
		if active:
			draw_rect(box.grow(-1),ORANGE,false,1.5)
			stroke(at+Vector2(122,57),[Vector2(-6,0),Vector2(-2,4),Vector2(6,-5)],ORANGE,2)
		if _buttons.focus == item:
			draw_rect(box.grow(-3),CHALK,false,1)
		if i:
			draw_rect(Rect2(at+Vector2(13,51),Vector2(12,12)),swatch)
		caption(at.x+(32 if i else 13),at.y+57,Finishes.TITLES[i],13,CHALK,LEFT,true)

func _patches() -> void:
	for i in Patches.TITLES.size():
		var id := i + 1
		var key := "patch_%d" % id
		var item := _keys.find(key)
		var locked := item < 0
		var active := book.patch == id
		var box := _card(i)
		var x := box.position.x + 50
		var y := box.get_center().y
		draw_rect(box, Color(CHALK,.045) if locked else (PRESSED if _buttons.held == item else PLATE))
		if active:
			draw_rect(box.grow(-1),ORANGE,false,1.5)
		if not locked and _buttons.focus == item:
			draw_rect(box.grow(-3),CHALK,false,1)
		Patches.draw(self,Vector2(box.position.x + 25,y),19,id,locked)
		caption(x,y-15,Patches.TITLES[i],14,LIGHT if locked else CHALK,LEFT,true)
		caption(x,y+1,Patches.GOALS[i],10,LIGHT)
		var label := "Закрыта" if locked else ("Выбрана" if active else "Надеть")
		caption(x,y+17,label,11,LIGHT if locked else (ORANGE if active else BLUE),LEFT,true)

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
