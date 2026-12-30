extends "res://logic/arena_canvas.gd"
## Capture only the owner's gesture. Other fingers keep moving and aiming.
signal selected(kind: int)
const Marks = preload("res://logic/signal_marks.gd")
const Mode = preload("res://logic/first_person.gd").Mode
const FREE := -1
const KEY := -2
const MOUSE := -3
const HOLD := 0.26
const FRAME := Vector2(214, 86)
var _run
var _owner := FREE
var _side := Marks.OFF
var _life := -1
var _press := Vector2.ZERO
var _cursor := Vector2.ZERO
var _elapsed := 0.0
var _choice := 0
var _panel := Rect2()

func _ready() -> void:
	name = "SignalPicker"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(cancel)
	hide()
	set_process(false)

func bind(run) -> void:
	_run = run
	sync()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		cancel()

func _enabled() -> bool:
	return _run.mode == Mode.PLAY and _run.runner.hp > 0 and not _run.spectator.active and _side != Marks.OFF

func _button() -> bool:
	return _run.mobile and _run.touch.touch_layout.enabled("ping")

func sync() -> void:
	var previous := _side
	_side = Marks.channel(_run)
	if previous != _side or not _enabled() or _life != _run.life:
		cancel()
	_update()
	queue_redraw()

func _update() -> void:
	var watch: bool = _run.mobile and _side != Marks.OFF and _run.mode == Mode.PLAY
	set_process(watch or _owner != FREE)
	visible = _enabled() and (_button() or _owner != FREE)

func cancel() -> void:
	_owner = FREE
	_choice = 0
	_elapsed = 0.0
	_panel = Rect2()
	if _run:
		_update()
	queue_redraw()

func _take(id: int, point: Vector2) -> void:
	_owner = id
	_life = _run.life
	_press = point
	_cursor = point
	_elapsed = 0.0
	_choice = 0
	_update()
	queue_redraw()

func _release(canceled: bool) -> void:
	var kind := _choice if _panel.has_area() else Marks.Kind.HERE
	if _panel.has_area() and kind == 0:
		canceled = true
	if _owner >= 0 and not _panel.has_area() and not _run.touch.touch_layout.hit("ping", _cursor):
		canceled = true
	if _side != Marks.channel(_run) or _life != _run.life or not _enabled():
		canceled = true
	cancel()
	if not canceled:
		selected.emit(kind)

func option(kind: int) -> Rect2:
	var index := kind - 1
	return Rect2(_panel.position + Vector2(6 + (index % 2) * 103, 20 + (index >> 1) * 32), Vector2(99, 29))

func _open() -> void:
	var area := Rect2(Vector2.ZERO, size).grow(-4)
	var pos := (size - FRAME) * 0.5
	if _owner >= 0:
		area = _run.touch.touch_layout.safe.grow(-4)
		pos = _press + Vector2(23 if _press.x < size.x * 0.5 else -FRAME.x - 23, -41)
		pos.y = maxf(pos.y, _run.touch.touch_layout.toolbar.end.y + 2.0)
	_panel = Rect2(pos.round().clamp(area.position, area.end - FRAME), FRAME)
	_track()

func _track() -> void:
	if not _panel.has_area():
		return
	_choice = 0
	if _cursor.distance_to(_press) >= 10:
		if _owner < 0:
			_choice = 1 + int(_cursor.x >= _press.x) + 2 * int(_cursor.y >= _press.y)
		else:
			for i in range(1, 5):
				if option(i).grow(2).has_point(_cursor):
					_choice = i
					break
	queue_redraw()

func _process(delta: float) -> void:
	if _owner != FREE:
		if not _enabled() or _life != _run.life or _side != Marks.channel(_run):
			cancel()
			return
		_elapsed += delta
		if _elapsed >= HOLD and not _panel.has_area():
			_open()
	_update()

func handle(event: InputEvent) -> bool:
	if not _enabled():
		return false
	if event is InputEventScreenTouch:
		if _owner == event.index:
			if not event.pressed or event.canceled:
				_cursor = event.position
				_track()
				_release(event.canceled)
			return true
		if _button() and event.pressed and not event.canceled and _run.touch.touch_layout.hit("ping", event.position):
			if _owner == FREE:
				_take(event.index, event.position)
			return true
	elif event is InputEventScreenDrag and event.index == _owner:
		_cursor = event.position
		_track()
		return true
	elif event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code == KEY_Z:
			if event.pressed and not event.echo and _owner == FREE:
				_take(KEY, size * 0.5)
			elif not event.pressed and _owner == KEY:
				_release(false)
			return true
		if _owner != FREE and event.pressed and code == KEY_ESCAPE:
			cancel()
			return true
		if _owner in [KEY, MOUSE] and code >= KEY_1 and code <= KEY_4:
			if event.pressed:
				if not _panel.has_area():
					_open()
				_choice = code - KEY_1 + 1
				queue_redraw()
			return true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		if event.pressed and _owner == FREE:
			_take(MOUSE, size * 0.5)
		elif not event.pressed and _owner == MOUSE:
			_release(false)
		return true
	elif event is InputEventMouseMotion and _owner in [KEY, MOUSE]:
		_cursor += event.relative
		_track()
		return true
	return false

static func icon(canvas: Control, at: Vector2, down := false) -> void:
	var ink := ORANGE if down else CHALK
	canvas.draw_circle(at, 16, Color(COAL, 0.84 if down else 0.58))
	canvas.draw_arc(at, 16, 0, TAU, 30, Color(ink, 0.76), 1.1, true)
	var center := at + Vector2.UP * 2.5
	canvas.draw_arc(center, 6, PI * 0.79, TAU + PI * 0.21, 22, ink, 2, true)
	canvas.draw_polyline(PackedVector2Array([at + Vector2(-4.8, 1.0), at + Vector2(0, 9.0), at + Vector2(4.8, 1.0)]), ink, 2, true)
	canvas.draw_circle(center, 2.0, ink)

func _draw() -> void:
	if _button():
		icon(self, _run.touch.touch_layout.points.ping, _owner >= 0)
	if not _panel.has_area():
		return
	var touch := _owner >= 0
	var hint := "Сдвиньте палец и отпустите" if touch else "Мышь или 1–4    ·    Esc отменяет"
	cut(_panel, Color(COAL, 0.97))
	caption(_panel.get_center().x, _panel.position.y + 10, hint, 10, CHALK, MID, true)
	for kind in range(1, 5):
		var box := option(kind)
		var selected_now := _choice == kind
		var color: Color = Marks.COLORS[kind]
		cut(box, color if selected_now else PLATE, 3)
		var text: String = Marks.TITLES[kind]
		if not touch:
			text = "%d  %s" % [kind, text]
		caption(box.get_center().x, box.get_center().y, text, 12 if touch else 11, COAL if selected_now else color, MID, true)
