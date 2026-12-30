extends Control
## Painted plan view. A drag is a single undo step even when pointer events
## skip cells. Strokes remain four-connected to avoid accidental openings.
signal edited
signal hovered(cell: Vector2i)
const Routes = preload("res://tools/forge/routes.gd")
const Doc = Routes.Doc
const PITCH := 32
const RED := Color("fb755e")
const YELLOW := Color("f5cb5b")
const TURQUOISE := Color("7fe2c9")
const INK := Color("14202a")
const PAPER := Color("e6e9e5")
const MUTED := Color("96aab9")
const LETTERS := preload("res://art/ui/RobotoCondensed.ttf")
var model: Doc
var paths: Routes
var tool := Doc.WALL
var cursor := Routes.NONE
var show_paths := true
var _button := MOUSE_BUTTON_NONE
var _last := Routes.NONE
var _eraser := false

func _ready() -> void:
	size = Vector2(Doc.WIDTH, Doc.HEIGHT) * PITCH
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	mouse_exited.connect(_leave)

func _leave() -> void:
	_finish()
	cursor = Routes.NONE
	hovered.emit(cursor)
	queue_redraw()

func cell_at(at: Vector2) -> Vector2i:
	var spot := Vector2i((at / PITCH).floor())
	return spot if Doc.inside(spot) else Routes.NONE

func _paint(target: Vector2i) -> void:
	var kind := Doc.FLOOR if _eraser else tool
	if _last == Routes.NONE:
		_last = target
	model.paint(_last, kind)
	var diff := (target - _last).abs()
	var direction := (target - _last).sign()
	var error := diff.x - diff.y
	while _last != target:
		if error > 0:
			_last.x += direction.x
			error -= diff.y
		else:
			_last.y += direction.y
			error += diff.x
		model.paint(_last, kind)
	queue_redraw()

func _finish() -> void:
	if _button != MOUSE_BUTTON_NONE:
		_button = MOUSE_BUTTON_NONE
		_last = Routes.NONE
		if model.finish():
			edited.emit()

func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouse:
		return
	var spot := cell_at(event.position)
	if spot != cursor:
		cursor = spot
		hovered.emit(cursor)
		queue_redraw()
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if not event.pressed:
			if event.button_index == _button:
				_finish()
		elif spot != Routes.NONE and _button == MOUSE_BUTTON_NONE:
			_button = event.button_index
			_eraser = _button == MOUSE_BUTTON_RIGHT
			model.begin()
			_paint(spot)
		accept_event()
	elif _button != MOUSE_BUTTON_NONE and event is InputEventMouseMotion and spot != Routes.NONE:
		_paint(spot)
		accept_event()

static func icon(canvas: CanvasItem, at: Vector2, symbol: String) -> void:
	var box := Rect2(at - Vector2(13, 13), Vector2(26, 26))
	match symbol:
		Doc.WALL:
			canvas.draw_rect(box, Color("c9d1ce"))
			canvas.draw_rect(Rect2(box.position + Vector2.DOWN*19, Vector2(26,7)), Color("849196"))
			canvas.draw_line(at + Vector2(-9,-7), at + Vector2(9,-7), PAPER, 2)
		Doc.CRATE:
			canvas.draw_rect(box, Color("be7852"))
			canvas.draw_rect(box.grow(-3), Color("713d2d"),  false, 2)
			for side in [-1, 1]:
				var end := Vector2(8, side * 8)
				canvas.draw_line(at - end, at + end, Color("f8c393"), 2, true)
		Doc.COVER:
			canvas.draw_rect(box, Color("28696f"))
			for j in 3:
				var p := at + Vector2(-11 + j * 7, 7)
				canvas.draw_line(p, p + Vector2(7,-14), Color("8ed5cd"), 3, true)
		Doc.TARGET:
			for ring in 4:
				canvas.draw_circle(at, 12.0 - ring * 3, PAPER if ring % 2 == 0 else RED, true, -1, true)
		Doc.RED, Doc.YELLOW:
			canvas.draw_circle(at, 13, RED if symbol == Doc.RED else YELLOW, true, -1, true)
			canvas.draw_string(LETTERS, at + Vector2(-12,6), "К" if symbol == Doc.RED else "Ж",
					HORIZONTAL_ALIGNMENT_CENTER, 24, 17, INK)
		_:
			canvas.draw_rect(box, MUTED, false, 1.5)
			canvas.draw_line(at + Vector2(-8,8), at + Vector2(8,-8), MUTED, 1.5, true)

func _middle(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(.5,.5)) * PITCH

func _draw() -> void:
	if not model or not paths:
		return
	draw_rect(Rect2(Vector2.ZERO, size).grow(2), Color("435363"), false, 1)
	for y in Doc.HEIGHT:
		for x in Doc.WIDTH:
			var spot := Vector2i(x, y)
			var box := Rect2(Vector2(spot) * PITCH, Vector2.ONE * (PITCH - 1))
			var value := model.tile(spot)
			var fill := Color("263844") if (x+y)%2 else Color("273946")
			if show_paths and paths.source != Routes.NONE and Routes.open(value) and not paths.reachable.has(spot):
				fill = Color("6b3940")
			draw_rect(box, fill)
			if value not in [Doc.FLOOR, Doc.RED, Doc.YELLOW]:
				icon(self, _middle(spot), value)
	if show_paths and _button == MOUSE_BUTTON_NONE:
		var line := PackedVector2Array()
		for spot in paths.path():
			line.append(_middle(spot))
		if line.size() > 1:
			draw_polyline(line, Color("1b4848"), 8, true)
			draw_polyline(line, TURQUOISE, 3.5, true)
			for i in range(2, line.size() - 1, 4):
				var center := line[i]
				var v := (center - line[i-1]).normalized()
				for signum in [-1, 1]:
					draw_line(center, center - v*5 + v.orthogonal()*signum*5, TURQUOISE, 3, true)
	for kind in [Doc.RED, Doc.YELLOW]:
		for spot in model.locate(kind):
			icon(self, _middle(spot), kind)
			if paths.source == spot:
				draw_arc(_middle(spot), 15.5, 0, TAU, 30, PAPER, 2, true)
	for spot in paths.blocked + paths.hidden:
		draw_rect(Rect2(_middle(spot) - Vector2.ONE*15, Vector2.ONE*30), RED, false, 2)
	if cursor != Routes.NONE:
		var hover := Rect2(Vector2(cursor)*PITCH, Vector2.ONE*PITCH)
		draw_rect(hover, Color(TURQUOISE,.18))
		draw_rect(hover, PAPER, false, 2)
