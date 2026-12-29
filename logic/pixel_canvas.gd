extends Control
## The 5x7 pixel font fills a 16-column sheet, starting at ASCII 32.
const FONT := preload("res://art/ui/glyphs.png")
const PAPER := Color("fff0cf")
const GOLD := Color("ffad43")
const AQUA := Color("58f3e5")
const CORAL := Color("ff5d3b")
const DARK := Color("0b121a")
const INK := Color("141d27")
const MUTED := Color("97aaa9")

func bar(x: int, y: int, w: int, h: int, color: Color) -> void:
	draw_rect(Rect2(x, y, w, h), color)

func label(x: int, y: int, text: String, color := PAPER, zoom := 1) -> void:
	var size_px := Vector2(5 * zoom, 7 * zoom)
	for i in text.length():
		var code := text.unicode_at(i) - 32
		if code <= 0 or code >= 96:
			continue
		var cell := Vector2((code % 16) * 6, (code >> 4) * 8)
		var dest := Rect2(Vector2(x + i * 6 * zoom, y), size_px)
		draw_texture_rect_region(FONT, dest, Rect2(cell, Vector2(5, 7)), color)

func centered(x: int, y: int, text: String, color := PAPER, zoom := 1) -> void:
	label(x - ((text.length() * 6 - 1) * zoom >> 1), y, text, color, zoom)

func banner(y: int, text: String, color: Color) -> void:
	var half := text.length() * 3 + 6
	bar(240 - half, y, half * 2, 15, Color(DARK, 0.84))
	centered(240, y + 4, text, color)

func slant(x1: int, x2: int, y: int, x3: int, x4: int, end: int, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		Vector2(x1, y), Vector2(x2 + 1, y), Vector2(x4 + 1, end + 1), Vector2(x3, end + 1)
	]), color)

func diamond(x: int, y: int, radius: int, color: Color) -> void:
	for i in radius:
		bar(x - radius + i, y - i, 1, 1, color)
		bar(x + i, y - radius + i, 1, 1, color)
		bar(x + radius - i, y + i, 1, 1, color)
		bar(x - i, y + radius - i, 1, 1, color)
