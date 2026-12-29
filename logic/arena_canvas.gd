extends "res://logic/pixel_canvas.gd"
## Common drawing primitives for the high-resolution arena UI. The arena uses
## canvas_items scaling, so only 3D should get softer at a lower quality level.
const TYPEFACE := preload("res://art/ui/RobotoCondensed.ttf")
const CHALK := Color("fffaf0")
const LIGHT := Color("c2c7ca")
const ORANGE := Color("ffae55")
const BLUE := Color("96d4ff")
const DANGER := Color("ff775d")
const COAL := Color("14181c")
const FIELD := Color("181c20c9")
const PLATE := Color("292f34")
const PRESSED := Color("414950")
const DIVIDER := Color("ffffff26")
const SHADE := Color("090e15ce")
const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
static var _medium := _font(575)
static var _bold := _font(850)

static func _font(weight: int) -> FontVariation:
	var face := FontVariation.new()
	face.base_font = TYPEFACE
	face.variation_opentype = {"weight": weight}
	return face

static func measure(text: String, px: int, bold := false) -> float:
	var face := _bold if bold else _medium
	return face.get_string_size(text, LEFT, -1, px).x

# The vertical reference is the optical centre of uppercase letters and digits.
# Left aligned runs need no shaping pass for alignment.
func caption(x: float, y: float, text: String, px: int, ink := CHALK, anchor := LEFT, bold := false, outline := false) -> void:
	var face := _bold if bold else _medium
	var pos := Vector2(x, y + px * 0.35)
	if anchor != LEFT:
		pos.x -= measure(text, px, bold) * (0.5 if anchor == MID else 1.0)
	if outline:
		draw_string_outline(face, pos + Vector2(0, 0.5), text, LEFT, -1, px, 2, Color(SHADE, SHADE.a * ink.a))
	draw_string(face, pos, text, LEFT, -1, px, ink)

func cut(box: Rect2, ink := FIELD, lean := 4.0) -> void:
	var from := box.position
	var to := box.end
	draw_colored_polygon(PackedVector2Array([
		from + Vector2(lean, 0), Vector2(to.x, from.y),
		to - Vector2(lean, 0), Vector2(from.x, to.y)
	]), ink)

func stroke(at: Vector2, path: PackedVector2Array, ink: Color, width := 1.6) -> void:
	for i in path.size():
		path[i] += at
	draw_polyline(path, ink, width, true)

func shield_shape(at: Vector2, r: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		at + Vector2(-0.84, -0.75) * r, at + Vector2(0, -1.02) * r,
		at + Vector2(0.84, -0.75) * r, at + Vector2(0.72, 0.29) * r,
		at + Vector2(0, 1.04) * r, at + Vector2(-0.72, 0.29) * r
	]), color)

func keycap(x: float, y: float, key: String, ink := CHALK) -> void:
	var w := maxf(13, measure(key, 9, true) + 6)
	var box := Rect2(x - w * 0.5, y - 6, w, 12)
	draw_rect(box, Color(ink, 0.12))
	draw_rect(box, Color(ink, 0.54), false, 0.65)
	caption(x, y, key, 9, ink, MID, true)

func panel_button(box: Rect2, title: String, primary := false, held := false, px := 14) -> void:
	var bg := ORANGE if primary else PLATE
	var point := box.get_center()
	draw_rect(box, bg.lightened(0.16) if held else bg)
	caption(point.x, point.y - 0.5, title, px, COAL if primary else CHALK, MID, true)

# The team marks are recognisable even when the colour is hard to distinguish.
func team_mark(at: Vector2, side: int, color: Color, scale_px := 1.0) -> void:
	if side == 0:
		for i in 3:
			var w := (9.5 - 1.9 * i) * scale_px
			var y := at.y + (-4.2 + 2.9 * i) * scale_px
			for dir: int in [-1, 1]:
				var a := at.x + dir * w
				var b := at.x + dir * (3.4 - i * 0.4) * scale_px
				draw_colored_polygon(PackedVector2Array([Vector2(a,y), Vector2(b,y), Vector2(b - dir * 0.4 * scale_px, y+2*scale_px),
					Vector2(a - dir * 1.7 * scale_px, y+2*scale_px)]), color)
		draw_colored_polygon(PackedVector2Array([at + Vector2(-2.2,-6)*scale_px, at + Vector2(2.2,-6)*scale_px,
			at + Vector2(1,3)*scale_px, at + Vector2(2.9,3)*scale_px, at + Vector2(0,6.6)*scale_px,
			at + Vector2(-2.9,3)*scale_px, at + Vector2(-1,3)*scale_px]), color)
	else:
		var path := PackedVector2Array([Vector2(0,-7.0), Vector2(5,-7.0), Vector2(1,-1.2),
			Vector2(5,-1.2), Vector2(-3.5,7.8), Vector2(-1,1.3), Vector2(-5.4,1.3)])
		for i in path.size():
			path[i] = at + path[i] * scale_px
		draw_colored_polygon(path, color)

func toggle_switch(at: Vector2, enabled: bool) -> void:
	var color := ORANGE if enabled else PRESSED
	draw_rect(Rect2(at - Vector2(7, 7), Vector2(14, 14)), color)
	for side: int in [-1, 1]:
		draw_circle(at + Vector2(7 * side, 0), 7, color, true, -1, true)
	draw_circle(at + Vector2(7 if enabled else -7, 0), 5, COAL if enabled else LIGHT, true, -1, true)
