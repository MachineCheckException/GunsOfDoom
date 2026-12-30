extends "res://logic/arena_canvas.gd"
## A single contextual action fits between the sticks on a 480×270 viewport.
## Keep the pointer captured until release, even if the action disappears.
signal use(kind: StringName, item: int)
var kind := &""
var item := 0
var title := ""
var detail := ""
var held := false
var button := Rect2()
var _finger := -1
var _key := false
var progress := 0.0
var mobile := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()
	hide()

func _layout() -> void:
	button = Rect2((size * Vector2(0.5, 0.72) - Vector2(88, 18)).round(), Vector2(176, 36))

func present(action: StringName, id: int, line: String, hint := "", fraction := 0.0) -> void:
	var value := roundf(clampf(fraction, 0.0, 1.0) * 100.0) / 100.0
	if kind != action or item != id:
		held = false
	if visible and kind == action and id == item and title == line and detail == hint and value == progress:
		return
	kind = action
	item = id
	title = line
	detail = hint
	progress = value
	show()
	queue_redraw()

func dismiss(release := false) -> void:
	if release:
		_key = false
		_finger = -1
	kind = &""
	item = 0
	held = false
	hide()

func handle(event: InputEvent) -> bool:
	if event is InputEventKey and KEY_E in [event.keycode, event.physical_keycode]:
		if not event.pressed and _key:
			_key = false
			held = false
			queue_redraw()
			return true
		if visible and event.pressed:
			if not event.echo and not _key:
				_key = true
				held = true
				queue_redraw()
				use.emit(kind, item)
			return true
	if event is InputEventScreenTouch:
		if not event.pressed and event.index == _finger:
			_finger = -1
			held = false
			queue_redraw()
			return true
		if visible and event.pressed and _finger < 0 and button.has_point(event.position):
			_finger = event.index
			held = true
			queue_redraw()
			use.emit(kind, item)
			return true
	if event is InputEventScreenDrag and event.index == _finger:
		if held and not button.grow(12).has_point(event.position):
			held = false
			queue_redraw()
		return true
	return false

func _draw() -> void:
	var p := button.position
	cut(button, Color(COAL, 0.94))
	draw_rect(Rect2(p + Vector2(4, 3), Vector2(2, 30)), CHALK if held else ORANGE)
	if not mobile:
		keycap(p.x + 19, p.y + 18, "E")
	var x := button.get_center().x + (3 if mobile else 12)
	var max_w := 159 if mobile else 140
	var px := 13
	while px > 9 and measure(title, px, true) > max_w:
		px -= 1
	caption(x, p.y + (18 if detail.is_empty() else 11), title, px, ORANGE, MID, true)
	if not detail.is_empty():
		caption(x, p.y + 25, detail, 10, CHALK, MID)
	if progress > 0.0:
		draw_rect(Rect2(p + Vector2(3, 33), Vector2(170 * progress, 2)), ORANGE)
