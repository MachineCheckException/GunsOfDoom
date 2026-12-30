extends "res://logic/arena_canvas.gd"
## The short readout fits inside the toolbar reserved by the HUD editor.
## The detailed sheet uses the game's map pause, including on touch devices.
const GearIcons = preload("res://logic/gear_icons.gd")
const Data = preload("res://logic/arena_range.gd")
const Drill = preload("res://logic/range_drill.gd")
const Target = preload("res://logic/range_target.gd")
const Rules = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
const Zones = preload("res://logic/hit_zones.gd")
const BASE := Vector2(480, 270)
const SHIELD := 100
enum Action { NONE = 200, OPEN, ARMORY, CLOSE, SLIDE, CLEAR, RETURN, WOOD }
const CLOSE := Rect2(431, 6, 34, 30)
const ARMORY := Rect2(317, 6, 107, 30)
const SLIDE := Rect2(358, 177, 107, 31)
const CLEAR := Rect2(15, 223, 105, 34)
const RETURN := Rect2(126, 223, 84, 34)
const WOOD := Rect2(216, 223, 111, 34)
const RESUME := Rect2(333, 223, 132, 34)
const NOTE := Color("9ba9ae")
const SURFACE := Color("182126")
signal requested(action: int)
var drill: Drill
var target: Target
var detailed := false
var toolbar := Rect2()
var measured := 0
var _scale := 1.0
var _offset := Vector2.ZERO
var _pointer := -1
var _pressed: int = Action.NONE
var _over: int = Action.NONE
var _mobile := false

func bind(exercise: Drill, model: Target, mobile: bool) -> void:
	drill = exercise
	target = model
	_mobile = mobile
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	var safe := Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var usable := Rect2(DisplayServer.get_display_safe_area())
		var window := Vector2(DisplayServer.window_get_size())
		if usable.has_area() and window.x > 0 and window.y > 0:
			var ratio := size / window
			var rect := safe.intersection(Rect2(usable.position * ratio, usable.size * ratio))
			if rect.size.x >= size.x * .75 and rect.size.y >= size.y * .75:
				safe = rect
	_scale = clampf(minf(safe.size.x / BASE.x, safe.size.y / BASE.y), .01, 1)
	_offset = safe.get_center().round() - BASE * _scale * .5
	toolbar = Rect2(roundf(size.x * .5) - 73, roundf(maxf(9, safe.position.y + 3)), 146, 32)
	_release()

func _release() -> void:
	_pointer = -1
	_pressed = Action.NONE
	_over = Action.NONE
	queue_redraw()

func display(playing: bool, results: bool) -> void:
	detailed = results
	visible = playing or results
	_release()

static func distance_box(i: int) -> Rect2:
	return Rect2(15 + i * 35, 177, 32, 31)

static func shield_box(i: int) -> Rect2:
	return Rect2(235 + i * 37, 177, 34, 31)

func _hit(pos: Vector2) -> int:
	if not detailed:
		return Action.OPEN if toolbar.has_point(pos) else Action.NONE
	var at := (pos - _offset) / _scale
	if CLOSE.has_point(at) or RESUME.has_point(at):
		return Action.CLOSE
	if ARMORY.has_point(at):
		return Action.ARMORY
	if SLIDE.has_point(at):
		return Action.SLIDE
	if CLEAR.has_point(at):
		return Action.CLEAR
	if WOOD.has_point(at):
		return Action.WOOD
	if RETURN.has_point(at):
		return Action.RETURN
	for i in Data.DISTANCES.size():
		if distance_box(i).has_point(at):
			return Data.DISTANCES[i]
	for i in Data.SHIELDS.size():
		if shield_box(i).has_point(at):
			return SHIELD + Data.SHIELDS[i]
	return Action.NONE

func handle(event: InputEvent) -> bool:
	if not visible:
		return false
	if event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if event.pressed and not event.echo:
			match code:
				KEY_TAB:
					requested.emit(Action.CLOSE if detailed else Action.OPEN)
					return true
				KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER:
					if detailed:
						requested.emit(Action.CLOSE)
						return true
				KEY_B:
					requested.emit(Action.ARMORY)
					return true
				KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
					var direction := 1 if code == KEY_BRACKETRIGHT else -1
					var i := Data.DISTANCES.find(drill.metres)
					requested.emit(Data.DISTANCES[posmod(i + direction, Data.DISTANCES.size())])
					return true
		return detailed
	var pointer := -2
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		pointer = event.index
	elif event is InputEventMouse:
		if _mobile or (not detailed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
			return false
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
			return detailed
	else:
		return false
	if _pointer != -1 and _pointer != pointer:
		return detailed
	var hit := _hit(event.position)
	if event is InputEventScreenDrag or event is InputEventMouseMotion:
		if pointer != _pointer:
			return detailed
		if hit != _over:
			_over = hit
			queue_redraw()
		return true
	var canceled: bool = event.canceled if event is InputEventScreenTouch else false
	if event.pressed and not canceled:
		if hit == Action.NONE:
			return detailed
		_pressed = hit
		_over = hit
		_pointer = pointer
		queue_redraw()
		return true
	if pointer != _pointer:
		return detailed
	var activate := _pressed == hit and not canceled
	_release()
	if activate:
		requested.emit(hit)
	return true

func _held(which: int) -> bool:
	return _pressed == which and _over == which

func _draw() -> void:
	if not is_instance_valid(target) or not drill:
		return
	if detailed:
		draw_rect(Rect2(Vector2.ZERO, size), COAL)
		draw_set_transform(_offset, 0, Vector2.ONE * _scale)
		_sheet()
	else:
		_summary()

func _summary() -> void:
	var r := drill.report
	var box := toolbar
	var x := box.position.x
	var y := box.position.y
	cut(box, PRESSED if _held(Action.OPEN) else FIELD)
	var count := "%d/%d" % [r.hits, r.shots]
	caption(x+22, y+10, "%d м" % measured, 12, ORANGE, MID, true)
	caption(x+22, y+23, "Тир" if _mobile else "Tab", 9, LIGHT, MID)
	draw_rect(Rect2(x+42, y+5, 1, 22), DIVIDER)
	caption(x+72, y+10, count, 10 if count.length() > 7 else 12, CHALK, MID, true)
	caption(x+72, y+23, "Попадания", 9, LIGHT, MID)
	caption(x+115, y+16, "%d%%" % r.accuracy() if r.shots else "—", 13, CHALK, MID, true)
	stroke(Vector2(x+136, y+16), [Vector2(-2,-4),Vector2(2,0),Vector2(-2,4)], ORANGE, 1.5)

func _shot_map() -> void:
	draw_rect(Rect2(15, 46, 144, 103), SURFACE)
	var x := 46.0
	var bottom := 140.0
	const PX := 49.0
	var head := Vector2(x, bottom - 1.6*PX)
	draw_circle(head, Zones.HEAD_RADIUS*PX, BONE_COLOR, true, -1, true)
	draw_rect(Rect2(x-.26*PX, bottom-.78*PX, .52*PX, .78*PX), Color("829094"))
	draw_rect(Rect2(x-.365*PX, bottom-1.46*PX, .73*PX, .68*PX), BONE_COLOR)
	draw_rect(Rect2(x-.365*PX, bottom-1.46*PX, .73*PX, 2), BLUE if drill.shield else NOTE)
	draw_circle(Vector2(x, bottom-Data.TORSO*PX), .205*PX, PRESSED, true, -1, true)
	draw_circle(Vector2(x, bottom-Data.TORSO*PX), .095*PX, BONE_COLOR, true, -1, true)
	for mark in target.history:
		var p := Vector2(x + mark.x * PX, bottom - mark.y * PX)
		draw_circle(p, 2.45, INK, true, -1, true)
		draw_circle(p, 1.71, Target.EARLY if mark.w > 0 else Target.LATE, true, -1, true)
	for i in 3:
		var height: float = [61, 86, 116][i]
		var zone: int = [Zones.HEAD, Zones.BODY, Zones.LEGS][i]
		var title: String = ["Голова", "Корпус", "Ноги"][i]
		draw_line(Vector2(68, height), Vector2(76, height), DIVIDER, 1)
		caption(80, height, title, 10, LIGHT)
		caption(150, height, str(drill.report.zones[zone]), 11, CHALK, RIGHT, true)
	caption(80, 138, "%d из %d" % [drill.report.contacts, drill.report.pellets], 10, NOTE)

const BONE_COLOR := Color("becac9")

func _accuracy_row(y: int, title: String, hits: int, shots: int, tint: Color) -> void:
	draw_circle(Vector2(178, y), 3, tint, true, -1, true)
	caption(187, y, title, 11)
	draw_rect(Rect2(255, y-2, 134, 4), DIVIDER)
	if hits > 0:
		draw_rect(Rect2(255, y-2, 134.0 * hits / shots, 4), tint)
	caption(463, y, "%d / %d" % [hits, shots], 11, CHALK, RIGHT, true)

func _sheet() -> void:
	var r := drill.report
	caption(15, 21, "Тир", 20, CHALK, LEFT, true)
	draw_rect(Rect2(52, 11, 1, 20), DIVIDER)
	caption(64, 21, Rules.weapon_name(drill.weapon), 17, ORANGE, LEFT, true)
	if r.gear.throws > 0:
		GearIcons.icon(self,r.gear.last,Vector2(167,20),ORANGE,.85)
		caption(181,14,"Броски  %d     Урон  %d" % [r.gear.throws,r.gear.damage],10,CHALK,LEFT,true)
		var detail := "Поражено мишеней   %d" % r.gear.kills
		if r.gear.last == GearIcons.Gear.FLASH:
			detail = ("Ослепление   %.1f с" % (r.gear.flash_ticks*GearIcons.Gear.DT)).replace(".",",")
		caption(181,27,detail,10,LIGHT)
	panel_button(ARMORY, "Оружие" if _mobile else "B   Оружие", false, _held(Action.ARMORY), 12)
	var c := CLOSE.get_center()
	draw_rect(CLOSE, PRESSED if _held(Action.CLOSE) else PLATE)
	for d in [-1, 1]:
		var diagonal := Vector2(5, 5*d)
		draw_line(c - diagonal, c + diagonal, CHALK, 1.7, true)
	_shot_map()
	for i in 3:
		var label: String = ["Попадания", "Точность", "Серия / лучшая"][i]
		var value: String = ["%d / %d" % [r.hits, r.shots], "%d%%" % r.accuracy() if r.shots else "—",
			"%d / %d" % [r.current_streak, r.best_streak]][i]
		var x := 175 + i * 99
		caption(x, 51, label, 10, LIGHT)
		caption(x, 68, value, 16, CHALK, LEFT, true)
	_accuracy_row(90, "Первые 3", r.opening_hits, r.opening_shots, Target.EARLY)
	_accuracy_row(107, "Остальные", r.hits-r.opening_hits, r.shots-r.opening_shots, Target.LATE)
	draw_rect(Rect2(175, 120, 290, 1), DIVIDER)
	if r.kills:
		var timing := "%.2f с" % r.last_ttk
		var text := "Поражение за %s     Выстрелы  %d     Промахи  %d" % [timing.replace(".", ","), r.last_rounds, r.last_misses]
		caption(175, 135, text, 11, CHALK)
	else:
		caption(175, 135, "Цель    %d ОЗ     Щит    %d" % [drill.hp, drill.armor], 11, CHALK)
	caption(15, 164, "Дистанция от линии, м", 11, LIGHT)
	caption(235, 164, "Щит", 11, LIGHT)
	caption(358, 164, "Мишень", 11, LIGHT)
	for i in Data.DISTANCES.size():
		var d: int = Data.DISTANCES[i]
		panel_button(distance_box(i), str(d), d == drill.metres, _held(d), 13)
	for i in Data.SHIELDS.size():
		var value: int = Data.SHIELDS[i]
		panel_button(shield_box(i), str(value), value == drill.shield, _held(SHIELD+value), 13)
	draw_rect(SLIDE, PRESSED if _held(Action.SLIDE) else PLATE)
	caption(368, 192, "Движется" if drill.moving else "Стоит", 11, CHALK, LEFT, true)
	toggle_switch(Vector2(442, 192), drill.moving)
	panel_button(CLEAR, "Сбросить счёт", false, _held(Action.CLEAR), 11)
	panel_button(RETURN, "На рубеж", false, _held(Action.RETURN), 12)
	draw_rect(WOOD, PRESSED if _held(Action.WOOD) else PLATE)
	caption(224, 240, "Доска 1/2", 11, CHALK, LEFT, true)
	toggle_switch(Vector2(305, 240), drill.wood)
	panel_button(RESUME, "Продолжить", true, _held(Action.CLOSE), 13)
