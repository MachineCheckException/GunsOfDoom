extends RefCounted
## Mid has a long downhill sightline, a separate raised catwalk and a short
## staircase across the low end. XY east/north, Z height and W spawn yaw.
const REVISION := 1
const BOUNDS := Rect2(-848, 256, 1136, 1320)
const SPAWNS := [
	Vector4(-710, 364, 0, -0.75), Vector4(-670, 470, 0, 0.02),
	Vector4(-504, 330, 0, -1.64), Vector4(-370, 376, 0, -2.89),
	Vector4(-150, 378, 0, -1.67), Vector4(50, 356, 0, -2.76),
	Vector4(212, 322, 0, -2.7), Vector4(244, 416, 0, 2.85),
	Vector4(-800, 1496, -112, 0.76), Vector4(-770, 1400, -112, 0.05),
	Vector4(-662, 1328, -112, -0.87), Vector4(-604, 1508, -112, 0.99),
	Vector4(4, 1440, 0, 3.08), Vector4(-26, 1504, 0, 2.47),
	Vector4(114, 1440, 0, -2.38), Vector4(238, 1510, 0, 2.61),
]
const COVER := [
	[Rect2(-598, 276, 42, 154), 0, 106],
	[Rect2(-448, 442, 159, 54), 0, 108],
	[Rect2(-70, 260, 42, 158), 0, 106],
	[Rect2(100, 406, 44, 104), 0, 106],
	[Rect2(-396, 988, 56, 88), -84, 40],
	[Rect2(-238, 1196, 54, 60), 0, 106],
	[Rect2(-712, 1422, 44, 121), -112, -6],
	[Rect2(-106, 1472, 36, 100), 0, 106],
	[Rect2(36, 1400, 36, 72), 0, 106],
	[Rect2(166, 1484, 32, 90), 0, 106],
	# Connect both floors without requiring a jump. 40 cm rise, 60 cm tread.
	[Rect2(-476, 1484, 24, 92), -128, -112, &"step"],
	[Rect2(-452, 1484, 24, 92), -128, -96, &"step"],
	[Rect2(-428, 1484, 24, 92), -128, -80, &"step"],
	[Rect2(-404, 1484, 24, 92), -128, -64, &"step"],
	[Rect2(-380, 1484, 24, 92), -128, -48, &"step"],
	[Rect2(-356, 1484, 24, 92), -128, -32, &"step"],
	[Rect2(-332, 1484, 24, 92), -128, -16, &"step"],
	[Rect2(-308, 1484, 24, 92), -128, 0, &"step"],
	[Rect2(-284, 1484, 24, 92), -128, 16, &"step"],
	[Rect2(-260, 1484, 20, 92), -128, 32, &"step"],
	[Rect2(-240, 1484, 24, 92), 0, 16, &"step"],
]
const LANES := [
	[Vector2(-454, 700), Vector2(-454, 1420)],
	[Vector2(-156, 700), Vector2(-156, 1496)],
]
const STAIRS := [Vector2(-495, 1458), Vector2(-495, 1524), Vector2(-156, 1524)]
const EXITS := [
	[Vector2(-650, 470), Vector2(-510, 470), Vector2(-485, 588), Vector2(-340, 652)],
	[Vector2(-510, 470), Vector2(-485, 588), Vector2(-340, 652)],
	[Vector2(-502, 500), Vector2(-484, 584), Vector2(-340, 652)],
	[Vector2(-500, 372), Vector2(-502, 500), Vector2(-484, 584), Vector2(-340, 652)],
	[Vector2(-176, 552), Vector2(-340, 652)],
	[Vector2(12, 462), Vector2(-176, 460), Vector2(-201, 618), Vector2(-340, 652)],
	[Vector2(176, 360), Vector2(26, 356), Vector2(12, 462), Vector2(-176, 460), Vector2(-201, 618), Vector2(-340, 652)],
	[Vector2(212, 356), Vector2(26, 356), Vector2(12, 462), Vector2(-176, 460), Vector2(-201, 618), Vector2(-340, 652)],
	[Vector2(-752, 1392), Vector2(-602, 1400)],
	[Vector2(-602, 1400)],
	[Vector2(-602, 1400)],
	[Vector2(-602, 1400)],
	[Vector2(-156, 1440)],
	[Vector2(-30, 1440), Vector2(-156, 1440)],
	[Vector2(104, 1510), Vector2(-24, 1510), Vector2(-30, 1440), Vector2(-156, 1440)],
	[Vector2(236, 1442), Vector2(112, 1442), Vector2(104, 1510), Vector2(-24, 1510), Vector2(-30, 1440), Vector2(-156, 1440)],
]

static func crossing(index: int, lane: int) -> Array:
	if index < 8:
		return []
	if index < 12:
		return [Vector2(-458, 1410)] if lane == 0 else [Vector2(-482, 1410)] + STAIRS
	if lane == 1:
		return []
	var down := STAIRS.duplicate()
	down.reverse()
	return down
