extends RefCounted
## Long A. XY is east/north in source map units, Z is height, W is yaw.
## Each base has two exits around a screen and a detached forward spawn.
const REVISION := 1
const BOUNDS := Rect2(1000, 800, 540, 1488)
const SPAWNS := [
	Vector4(1060, 880, 0, -0.10), Vector4(1060, 996, 0, -0.95),
	Vector4(1060, 1128, 0, 0.02), Vector4(1440, 858, 0, -2.96),
	Vector4(1090, 2112, 0, 0.02), Vector4(1090, 2180, 0, 0.55),
	Vector4(1090, 2248, 0, 0.04), Vector4(1460, 2240, 0, 3.04),
]
# Each Rect2 is left, south, width and depth. Bottom/top are source heights.
const COVER := [
	[Rect2(1152, 936, 40, 140), 0, 108],
	[Rect2(1384, 948, 116, 52), 0, 108],
	[Rect2(1384, 1524, 72, 72), 0, 108],
	[Rect2(1200, 2144, 40, 72), 0, 108],
	[Rect2(1384, 2150, 116, 42), 0, 108],
]
# Two continuous firing lanes between the spawn screens.
const LANES := [
	[Vector2(1348, 1120), Vector2(1348, 2115)],
	[Vector2(1492, 1120), Vector2(1492, 2115)],
]
# Exit waypoints, indexed in the same order as SPAWNS.
const EXITS := [
	[Vector2(1280, 880), Vector2(1290, 1120)],
	[Vector2(1100, 1120), Vector2(1290, 1120)],
	[Vector2(1290, 1120)],
	[Vector2(1310, 880), Vector2(1310, 1120)],
	[Vector2(1280, 2115)],
	[Vector2(1130, 2115), Vector2(1280, 2115)],
	[Vector2(1300, 2248), Vector2(1300, 2115)],
	[Vector2(1310, 2240), Vector2(1310, 2115)],
]
