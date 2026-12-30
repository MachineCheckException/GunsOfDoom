extends Control
## Standalone editor scene. No lobby, address loading, server, or menu state.
const Grid = preload("res://tools/forge/grid.gd")
const Walk = preload("res://tools/forge/walk.gd")
const Reticle = preload("res://tools/forge/reticle.gd")
const Doc = Grid.Doc
const Routes = Grid.Routes
const Yard = Walk.Yard
const DARK := Color("111d26")
const PANEL := Color("1d2c37")
const BORDER := Color("455968")
const VIEW := Vector2(1280,720)
const TOOL_NAMES := ["Ластик", "Стена", "Ящик", "Укрытие", "Мишень", "Красные", "Жёлтые"]
const TOOL_INFO := ["Пол", "3,8 м", "1,88 м", "0,91 м", "2,1 м", "Старт К", "Старт Ж"]
const SELECTION := [Doc.WALL, Doc.CRATE, Doc.COVER, Doc.TARGET, Doc.RED, Doc.YELLOW, Doc.FLOOR]
const PREVIEW := Rect2(1032,111,225,171)
const HELP := "ЛКМ   Рисовать      ПКМ   Стереть      1–7   Инструмент      Ctrl + Z   Отменить      Ctrl + S   Сохранить      F5   Играть"
var doc := Doc.new()
var routes := Routes.new()
var grid := Grid.new()
var yard := Yard.new()
var play: Walk
var chrome := Control.new()
var screen := SubViewportContainer.new()
var world := SubViewport.new()
var hud := Reticle.new()
var overlay := ColorRect.new()
var large := false
var rotation_index := 0
var active := false
var notice := Label.new()
var footer := Label.new()
var name_box := LineEdit.new()
var play_button: Button
var route_toggle: Button
var palette: Array[Button] = []
var status := Label.new()
var starts := Label.new()
var distance := Label.new()
var readout := Label.new()
var position_label := Label.new()
var large_bar := Control.new()
var _pending := Walk.Command.new()
var _interactive := false
var _ready_for_input := false

func _ready() -> void:
	_interactive = DisplayServer.get_name() != "headless" and "--forge-test" not in OS.get_cmdline_user_args()
	get_window().title = "Dusk Relay  /  Мастерская арен"
	get_window().content_scale_size = Vector2i(VIEW)
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_window().min_size = Vector2i(960, 540)
	get_tree().auto_accept_quit = false
	world.own_world_3d = true
	world.render_target_update_mode = SubViewport.UPDATE_ONCE
	world.msaa_3d = Viewport.MSAA_2X
	world.gui_disable_input = true
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.stretch = true
	add_child(screen)
	screen.add_child(world)
	world.add_child(yard)
	chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chrome.size = VIEW
	add_child(chrome)
	chrome.draw.connect(_backdrop)
	doc.example(Doc.SAMPLES.keys()[0])
	grid.model = doc
	grid.paths = routes
	grid.position = Vector2(210,108)
	chrome.add_child(grid)
	grid.edited.connect(_refresh)
	grid.hovered.connect(_hover)
	_build_top()
	_build_tools()
	_build_report()
	_label(chrome, footer, Rect2(24,672,1020,36), HELP, 17, Grid.MUTED)
	_label(chrome, position_label, Rect2(1088,672,170,36), "50 × 34 м", 17, Grid.PAPER)
	position_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	large_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	large_bar.size = VIEW
	add_child(large_bar)
	_button(large_bar, Rect2(24,21,181,42), "К чертежу     Esc", _toggle_view)
	_button(large_bar, Rect2(1072,21,184,42), "Повернуть   R", _rotate)
	large_bar.hide()
	hud.size = VIEW
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.hide()
	add_child(hud)
	overlay.size = VIEW
	overlay.color = Color(.025, .04, .055, .8)
	overlay.hide()
	add_child(overlay)
	_frame()
	_refresh()
	_ready_for_input = true

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW), DARK)

func _backdrop() -> void:
	chrome.draw_rect(Rect2(0,0,1280,69), PANEL)
	chrome.draw_rect(Rect2(0,68,1280,1), BORDER)
	chrome.draw_rect(Rect2(0,665,1280,1), BORDER)
	for i in 3:
		chrome.draw_line(Vector2(24+i*8,46),Vector2(34+i*8,22), Grid.TURQUOISE, 5, true)
	for x in [0,4,9,14,19,24]:
		chrome.draw_string(Grid.LETTERS, Vector2(210+x*Grid.PITCH,99), "%02d" % (x+1),
				HORIZONTAL_ALIGNMENT_CENTER, Grid.PITCH, 14, Grid.MUTED)
	for y in [0,4,8,12,16]:
		chrome.draw_string(Grid.LETTERS, Vector2(183,129+y*Grid.PITCH), "%02d" % (y+1),
				HORIZONTAL_ALIGNMENT_CENTER, 22, 14, Grid.MUTED)
	chrome.draw_rect(PREVIEW.grow(1), BORDER, false, 1)
	chrome.draw_line(Vector2(1032, 346), Vector2(1257, 346), BORDER, 1)
	chrome.draw_line(Vector2(1032, 525), Vector2(1257, 525), BORDER, 1)

func _style(bg: Color, line: Color) -> StyleBoxFlat:
	var panel := StyleBoxFlat.new()
	panel.bg_color = bg
	panel.border_color = line
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(4)
	panel.content_margin_left = 9
	panel.content_margin_right = 9
	return panel

func _label(parent: Control, tag: Label, rect: Rect2, text: String, pixels := 17, color := Grid.PAPER) -> Label:
	tag.text = text
	tag.position = rect.position
	tag.size = rect.size
	tag.add_theme_font_override("font", Grid.LETTERS)
	tag.add_theme_font_size_override("font_size", pixels)
	tag.add_theme_color_override("font_color", color)
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tag)
	return tag

func _button(parent: Control, rect: Rect2, text: String, action: Callable, accent := false) -> Button:
	var button := Button.new()
	button.text = text
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", Grid.LETTERS)
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_stylebox_override("normal", _style(Grid.TURQUOISE if accent else PANEL, Grid.TURQUOISE if accent else BORDER))
	button.add_theme_stylebox_override("hover", _style(Color("a3f4db") if accent else Color("304956"), Grid.TURQUOISE))
	button.add_theme_stylebox_override("pressed", _style(Color("2b544f"), Grid.TURQUOISE))
	button.add_theme_stylebox_override("hover_pressed", _style(Color("376861"), Grid.TURQUOISE))
	button.add_theme_stylebox_override("disabled", _style(PANEL, BORDER))
	button.add_theme_color_override("font_color", DARK if accent else Grid.PAPER)
	button.add_theme_color_override("font_hover_color", DARK if accent else Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Grid.MUTED)
	parent.add_child(button)
	button.pressed.connect(action)
	return button

func _build_top() -> void:
	_label(chrome, Label.new(), Rect2(66,12,145,44), "МАСТЕРСКАЯ", 21)
	name_box.text = doc.title
	name_box.max_length = Doc.TITLE_LIMIT
	name_box.placeholder_text = "Имя арены"
	name_box.position = Vector2(210,13)
	name_box.size = Vector2(300,42)
	name_box.add_theme_font_override("font",Grid.LETTERS)
	name_box.add_theme_font_size_override("font_size",22)
	name_box.add_theme_color_override("font_color", Grid.PAPER)
	name_box.add_theme_stylebox_override("normal",_style(DARK,BORDER))
	name_box.add_theme_stylebox_override("focus",_style(DARK,Grid.TURQUOISE))
	name_box.text_changed.connect(_rename)
	name_box.text_submitted.connect(func(_value): name_box.release_focus())
	chrome.add_child(name_box)
	_label(chrome, notice, Rect2(525,11,214,44), "", 17, Grid.MUTED)
	_button(chrome,Rect2(755,13,121,42), "Планы", _library)
	_button(chrome,Rect2(886,13,136,42), "Сохранить", _save)
	play_button = _button(chrome,Rect2(1032,13,225,42), "Играть      F5", _play, true)

func _build_tools() -> void:
	_label(chrome,Label.new(),Rect2(23,78,152,24),"БЛОКИ И ТОЧКИ",15,Grid.MUTED)
	for i in SELECTION.size():
		var tile: String = SELECTION[i]
		var y := 108 + i * 58
		var b := _button(chrome, Rect2(22,y,155,50), "", _choose.bind(tile))
		b.toggle_mode = true
		var idx := Doc.TILES.find(tile)
		_label(b, Label.new(),Rect2(46,4,90,23),TOOL_NAMES[idx],18)
		_label(b,Label.new(),Rect2(46,26,90,18),TOOL_INFO[idx],14,Grid.MUTED)
		_label(b,Label.new(),Rect2(132,12,19,25),str(i+1),15,Grid.MUTED)
		b.draw.connect(Grid.icon.bind(b, Vector2(24,25), tile))
		palette.append(b)
	_choose(Doc.WALL)
	_button(chrome,Rect2(22,543,155,42),"Отменить",_undo)
	_button(chrome,Rect2(22,596,155,42),"Повторить",_redo)

func _build_report() -> void:
	_label(chrome,Label.new(),Rect2(1032,78,222,25),"ОБЗОР АРЕНЫ",15,Grid.MUTED)
	_button(chrome,Rect2(1032,292,109,40),"Увеличить",_toggle_view)
	_button(chrome,Rect2(1148,292,109,40),"Повернуть",_rotate)
	_label(chrome,Label.new(),Rect2(1032,354,222,25),"ПРОХОДИМОСТЬ",15,Grid.MUTED)
	_label(chrome,status,Rect2(1032,381,225,26),"",19)
	_label(chrome,distance,Rect2(1032,415,225,34),"",25)
	_label(chrome,readout,Rect2(1032,449,225,30),"",16,Grid.MUTED)
	route_toggle = _button(chrome,Rect2(1032,479,225,35),"Скрыть маршрут",_toggle_paths)
	_label(chrome,Label.new(),Rect2(1032,531,222,24),"ТОЧКА ВХОДА",15,Grid.MUTED)
	_label(chrome,starts,Rect2(1032,556,225,37),"",21)
	_button(chrome,Rect2(1032,603,109,41),"Назад",_cycle.bind(-1))
	_button(chrome,Rect2(1148,603,109,41),"Дальше",_cycle.bind(1))

func _frame() -> void:
	var box := Rect2(Vector2.ZERO, VIEW) if large or active else PREVIEW
	screen.position = box.position
	screen.size = box.size
	chrome.visible = not (large or active)
	large_bar.visible = large and not active
	hud.visible = active
	if not active:
		yard.overview(box.size.aspect(), rotation_index)
		yard.guide.visible = grid.show_paths
	world.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_ONCE

func _toggle_view() -> void:
	large = not large
	_frame()

func _rotate() -> void:
	rotation_index = posmod(rotation_index + 1, 4)
	_frame()

func _toggle_paths() -> void:
	grid.show_paths = not grid.show_paths
	route_toggle.text = "Скрыть маршрут" if grid.show_paths else "Показать маршрут"
	grid.queue_redraw()
	_frame()

func _choose(kind: String) -> void:
	grid.tool = kind
	for i in palette.size():
		palette[i].set_pressed_no_signal(SELECTION[i] == kind)

func _cycle(dir: int) -> void:
	var all := routes.red + routes.yellow
	if not all.is_empty():
		routes.assess(doc, all[posmod(all.find(routes.source) + dir, all.size())])
		_update_report()

func _rename(value: String) -> void:
	doc.title = value
	_notice()

func _notice(message := "") -> void:
	notice.text = message if message else ("Есть изменения" if doc.dirty() else "25 × 17   ·   шаг 2 м")

func _hover(cell: Vector2i) -> void:
	position_label.text = "50 × 34 м" if cell == Routes.NONE else "Клетка   %02d / %02d" % [cell.x+1,cell.y+1]

func _update_report() -> void:
	play_button.disabled = not routes.playable()
	status.text = routes.warning if routes.warning else "Все старты связаны"
	status.add_theme_font_size_override("font_size", 16 if status.text.length() > 22 else 19)
	status.add_theme_color_override("font_color", Grid.YELLOW if routes.warning else Grid.TURQUOISE)
	distance.text = "%d м до соперника" % routes.meters() if routes.meters() else "Прохода нет"
	readout.text = "Клетки   %d / %d      Цели   %d" % [routes.reachable.size(),routes.open_cells,routes.targets.size()]
	var team := routes.red if routes.source in routes.red else routes.yellow
	var red := routes.source in routes.red
	starts.text = "Нет стартов" if team.is_empty() else "%s   %d / %d" % [
		"Красные" if red else "Жёлтые", team.find(routes.source)+1,team.size()]
	starts.add_theme_color_override("font_color", Grid.RED if red else Grid.YELLOW)
	yard.route(routes.path())
	grid.queue_redraw()
	_frame()

func _refresh() -> void:
	routes.assess(doc, routes.source)
	yard.build(doc)
	_update_report()
	_notice()

func _undo() -> void:
	if doc.undo():
		_refresh()

func _redo() -> void:
	if doc.redo():
		_refresh()

func _dismiss() -> void:
	overlay.hide()
	for child in overlay.get_children():
		overlay.remove_child(child)
		child.queue_free()

func _dialog(height: int) -> ColorRect:
	_dismiss()
	name_box.release_focus()
	var card := ColorRect.new()
	card.size = Vector2(448,height)
	card.position = (VIEW-card.size)*.5
	card.color = DARK
	overlay.add_child(card)
	overlay.show()
	return card

func _confirm(text: String, action: Callable) -> void:
	var card := _dialog(192)
	var message := _label(card, Label.new(), Rect2(24,16,400,89), text, 21)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(card, Rect2(24,125,179,42), "Отмена", _dismiss)
	_button(card, Rect2(222,125,202,42), "Продолжить", func():
		_dismiss()
		action.call()
	, true)

func _save() -> void:
	name_box.release_focus()
	var name := name_box.text.strip_edges()
	if not Doc.title_ok(name):
		_notice("Проверьте имя карты")
		return
	if FileAccess.file_exists(Doc.path(name)):
		_confirm("Заменить сохранённую арену «%s»?" % name, _write.bind(name,true))
	else:
		_write(name, false)

func _write(name: String, replace: bool) -> void:
	if doc.save(name, replace) != OK:
		_notice("Ошибка сохранения")
		return
	name_box.text = doc.title
	_notice("План сохранён")

func _library() -> void:
	var card := _dialog(492)
	_label(card, Label.new(), Rect2(24,12,392,44), "Планы арен", 26)
	_button(card, Rect2(24,62,400,40), "Новый пустой план", _open.bind("", false))
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(24,116)
	scroll.size = Vector2(400,296)
	card.add_child(scroll)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 374
	scroll.add_child(list)
	for built_in in [true, false]:
		var heading := "ПРИМЕРЫ" if built_in else "МОИ АРЕНЫ"
		var subtitle := _label(list,Label.new(),Rect2(0,0,380,29),heading,16,Grid.MUTED)
		subtitle.custom_minimum_size.y = 29
		var names := PackedStringArray(Doc.SAMPLES.keys()) if built_in else Doc.documents()
		if names.is_empty():
			_label(list,Label.new(),Rect2(0,0,380,38),"Здесь появятся сохранённые планы",16,Grid.MUTED)
		for name in names:
			var item := _button(list,Rect2(0,0,374,42),name,_open.bind(name,built_in))
			item.clip_text = true
			item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			item.tooltip_text = name
			item.custom_minimum_size.y = 42
	_button(card, Rect2(24,426,400,42), "Закрыть", _dismiss)

func _open(name: String, sample: bool) -> void:
	if doc.dirty():
		_confirm("Открыть другой план и потерять несохранённые изменения?", _read.bind(name,sample))
	else:
		_read(name,sample)

func _read(name: String, sample: bool) -> void:
	_dismiss()
	if name.is_empty():
		doc.clear()
	elif sample:
		doc.example(name)
	elif doc.read(name) != OK:
		_notice("Ошибка чтения карты")
		return
	name_box.text = doc.title
	routes.source = Routes.NONE
	_refresh()

func _play() -> void:
	if not routes.playable() or active:
		return
	name_box.release_focus()
	if not play:
		play = Walk.new()
		world.add_child(play)
		hud.session = play
	if not play.begin(yard, doc, routes.source):
		return
	active = true
	large = false
	_pending = Walk.Command.new()
	_frame()
	if _interactive:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _stop() -> void:
	if not active:
		return
	if _interactive:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	active = false
	play.stop()
	_pending = Walk.Command.new()
	_frame()
	_update_report()

func _notification(what: int) -> void:
	if not _ready_for_input:
		return
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		grid._finish()
		_stop()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop()
		if doc.dirty():
			_confirm("Закрыть редактор без сохранения?", func(): get_tree().quit())
		else:
			get_tree().quit()

func _input(event: InputEvent) -> void:
	if not _ready_for_input:
		return
	if name_box.has_focus() and event is InputEventMouseButton and event.pressed \
			and not name_box.get_global_rect().has_point(event.position):
		name_box.release_focus()
	if active:
		if event is InputEventMouseMotion:
			var gain := .0011 if play.runner.aim_blend > .5 else .00235
			_pending.look += Vector2(event.relative.x,-event.relative.y) * gain
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_pending.shoot = true
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var code: int = event.physical_keycode if event.physical_keycode else event.keycode
	if active:
		match code:
			KEY_ESCAPE, KEY_F5: _stop()
			KEY_TAB: play.spawn(play.slot + 1)
			KEY_R: _pending.reload = true
			KEY_SPACE: _pending.jump = true
		get_viewport().set_input_as_handled()
		return
	if overlay.visible:
		if code == KEY_ESCAPE:
			_dismiss()
		return
	if large:
		match code:
			KEY_ESCAPE, KEY_TAB: _toggle_view()
			KEY_R: _rotate()
		return
	# Resolve the final segment before testing or saving the current map.
	grid._finish()
	var modified: bool = event.ctrl_pressed or event.is_command_or_control_pressed()
	if name_box.has_focus():
		if code == KEY_ESCAPE:
			name_box.release_focus()
		elif code == KEY_F5:
			_play()
		elif modified and code == KEY_S:
			_save()
		else:
			return
	elif modified:
		match code:
			KEY_S: _save()
			KEY_Z:
				if event.shift_pressed:
					_redo()
				else:
					_undo()
			KEY_Y: _redo()
			KEY_O: _library()
			_: return
	elif code >= KEY_1 and code <= KEY_7:
		_choose(SELECTION[code-KEY_1])
	elif code == KEY_F5:
		_play()
	elif code == KEY_TAB:
		_toggle_view()
	else:
		return
	get_viewport().set_input_as_handled()

func _physics_process(_dt: float) -> void:
	if not active or not _interactive:
		return
	_pending.sample_held()
	_pending.aim = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	_pending.crouch = Input.is_physical_key_pressed(KEY_C)
	play.tick(_pending)
	hud.queue_redraw()
	_pending = Walk.Command.new()
