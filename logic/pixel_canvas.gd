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

# One additional row of glyphs, А through Я and then Ё. Each number is one
# 5-bit scanline. Keep the existing sheet's cell size and uppercase style.
const CYRILLIC := [
	[14, 17, 17, 31, 17, 17, 17], # А
	[31, 16, 16, 30, 17, 17, 30], # Б
	[30, 17, 17, 30, 17, 17, 30], # В
	[31, 16, 16, 16, 16, 16, 16], # Г
	[ 7,  9,  9,  9,  9, 31, 17], # Д
	[31, 16, 16, 30, 16, 16, 31], # Е
	[21, 21, 21, 14, 21, 21, 21], # Ж
	[14, 17,  1,  6,  1, 17, 14], # З
	[17, 17, 19, 21, 25, 17, 17], # И
	[10,  4, 17, 19, 21, 25, 17], # Й
	[17, 18, 20, 24, 20, 18, 17], # К
	[ 7,  9,  9,  9,  9,  9, 17], # Л
	[17, 27, 21, 21, 17, 17, 17], # М
	[17, 17, 17, 31, 17, 17, 17], # Н
	[14, 17, 17, 17, 17, 17, 14], # О
	[31, 17, 17, 17, 17, 17, 17], # П
	[30, 17, 17, 30, 16, 16, 16], # Р
	[14, 17, 16, 16, 16, 17, 14], # С
	[31,  4,  4,  4,  4,  4,  4], # Т
	[17, 17, 17, 15,  1, 17, 14], # У
	[ 4, 14, 21, 21, 21, 14,  4], # Ф
	[17, 17, 10,  4, 10, 17, 17], # Х
	[18, 18, 18, 18, 18, 31,  1], # Ц
	[17, 17, 17, 15,  1,  1,  1], # Ч
	[21, 21, 21, 21, 21, 21, 31], # Ш
	[21, 21, 21, 21, 21, 31,  1], # Щ
	[24,  8,  8, 14,  9,  9, 14], # Ъ
	[17, 17, 17, 29, 21, 21, 29], # Ы
	[16, 16, 16, 30, 17, 17, 30], # Ь
	[14, 17,  1,  7,  1, 17, 14], # Э
	[18, 21, 21, 29, 21, 21, 18], # Ю
	[15, 17, 17, 15,  5,  9, 17], # Я
	[10,  0, 31, 16, 30, 16, 31], # Ё
]
static var _cyrillic: ImageTexture

static func _russian_font() -> ImageTexture:
	if not _cyrillic:
		var sheet := Image.create(CYRILLIC.size() * 6, 8, false, Image.FORMAT_RGBA8)
		for i in CYRILLIC.size():
			for y in 7:
				for x in 5:
					if CYRILLIC[i][y] & (16 >> x):
						sheet.set_pixel(i * 6 + x, y, Color.WHITE)
		_cyrillic = ImageTexture.create_from_image(sheet)
	return _cyrillic

func bar(x: int, y: int, w: int, h: int, color: Color) -> void:
	draw_rect(Rect2(x, y, w, h), color)

func label(x: int, y: int, text: String, color := PAPER, zoom := 1) -> void:
	var size_px := Vector2(5 * zoom, 7 * zoom)
	for i in text.length():
		var ch := text.unicode_at(i)
		if ch <= 32:
			continue
		var dest := Rect2(Vector2(x + i * 6 * zoom, y), size_px)
		if ch < 128:
			var code := ch - 32
			var cell := Vector2((code % 16) * 6, (code >> 4) * 8)
			draw_texture_rect_region(FONT, dest, Rect2(cell, Vector2(5, 7)), color)
		elif (ch >= 0x410 and ch <= 0x44f) or ch == 0x401 or ch == 0x451:
			var index := 32 if ch == 0x401 or ch == 0x451 else (ch - 0x410) % 32
			draw_texture_rect_region(_russian_font(), dest, Rect2(index * 6, 0, 5, 7), color)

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
