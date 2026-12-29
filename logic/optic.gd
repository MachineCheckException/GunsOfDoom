extends "res://logic/arena_canvas.gd"
## Fixed optical overlay, with no second camera or copy of the framebuffer.
## The reticle is drawn in logical viewport units at the actual optical axis.
const Mask = preload("res://shaders/optic.gdshader")
const Guns = preload("res://logic/ballistics.gd")
const INK_LINE := Color("0d161cfa")
const LIT_LINE := Color("fff5d770")
const DOT := Color("ff592e")
const RADIUS := 0.428
var _lens := ColorRect.new()
var _glass := ShaderMaterial.new()
var dot_color := DOT
var _meters := 0
var _spread := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	show_behind_parent = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_glass.shader = Mask
	_lens.material = _glass
	_lens.show_behind_parent = true
	_lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_lens)
	_lens.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	_fit()

func _fit() -> void:
	_glass.set_shader_parameter("lens_scale", size / maxf(1, RADIUS * minf(size.y, size.x)))
	queue_redraw()

func sync(active: bool, meters: int, spread: int) -> void:
	visible = active
	if not active or (_meters == meters and _spread == spread):
		return
	_meters = meters
	_spread = spread
	queue_redraw()

func _hair(a: Vector2, b: Vector2, width: float = 0.8) -> void:
	draw_line(a, b, LIT_LINE, width + 0.7, true)
	draw_line(a, b, INK_LINE, width, true)

func _draw() -> void:
	var r := minf(size.x, size.y) * RADIUS
	draw_set_transform(size * 0.5)
	draw_arc(Vector2.ZERO, r - 1.6, 0.0, TAU, 144, Color("0c171ec9"), 1.75, true)
	for i in 4:
		var dir := Vector2.RIGHT.rotated(i * PI / 2)
		var side := dir.orthogonal()
		var angle := dir.angle()
		draw_arc(Vector2.ZERO, r + 2.0, angle - 0.18, angle + 0.18, 12, Color("899ba3aa"), 0.75, true)
		_hair(dir * 5, dir * (r - 1.0))
		_hair(dir * (r * 0.63), dir * (r - 1.0), 2.45)
		for j in range(1, 6):
			var p := dir * (j * 10)
			var extent := 3.2 if j % 2 == 0 else 1.65
			_hair(p - side * extent, p + side * extent, 0.7)
	# Moving and airborne shots open the brackets. The dot stays on-axis.
	if _spread > 0:
		for side: int in [-1, 1]:
			var x := side * (minf(_spread, r * 0.55) + 4)
			draw_line(Vector2(x, -3), Vector2(x, 3), Color(DARK, 0.85), 2.4)
			draw_line(Vector2(x, -3), Vector2(x, 3), ORANGE, 1.0)
	draw_circle(Vector2.ZERO, 1.85, INK_LINE, true, -1.0, true)
	draw_circle(Vector2.ZERO, 1.04, dot_color, true, -1.0, true)
	var row := roundi(r * 0.65)
	cut(Rect2(-33, row - 7, 66, 15), FIELD, 2.5)
	caption(-15, row, "%.1f×" % Guns.ZOOM[Guns.PIKE - 1], 10, ORANGE, MID, true)
	caption(14, row, "%d м" % _meters if _meters > 0 else "—", 10, CHALK, MID, true)
