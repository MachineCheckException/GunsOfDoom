extends RefCounted
## Long A. XY is east/north in source map units, Z is height, W is yaw.
## Approach via the Long doors or the slope under the bridge. Both bases
## have a split approach before turning the corner into two sightlines.
const REVISION := 2
const BOUNDS := Rect2(300, 800, 1240, 1488)
const SPAWNS := [
	Vector4(574, 858, 0, -0.02), Vector4(582, 946, 0, 0.54),
	Vector4(580, 1040, 0, -0.01), Vector4(674, 1146, 0, 1.05),
	Vector4(380, 2100, -128, 0.02), Vector4(466, 2140, -128, 0.18),
	Vector4(372, 2210, -128, -0.14), Vector4(462, 2242, -128, 0.02),
]
# Each Rect2 is left, south, width and depth. Bottom/top are source heights.
const COVER := [
	[Rect2(754, 906, 52, 86), 0, 108],
	[Rect2(1088, 934, 80, 120), 0, 108],
	[Rect2(1384, 948, 116, 52), 0, 108],
	[Rect2(1384, 1524, 72, 72), 0, 108],
	[Rect2(726, 2130, 72, 84), -88, 52],
	[Rect2(1096, 2144, 64, 72), 0, 108],
	[Rect2(1384, 2150, 116, 42), 0, 108],
]
# Two continuous firing lanes between the spawn screens.
const LANES := [
	[Vector2(1348, 1120), Vector2(1348, 2115)],
	[Vector2(1492, 1120), Vector2(1492, 2115)],
]
# Exit waypoints, indexed in the same order as SPAWNS.
const EXITS := [
	[Vector2(1280, 860), Vector2(1290, 1120)],
	[Vector2(708, 868), Vector2(1280, 860), Vector2(1290, 1120)],
	[Vector2(940, 1040), Vector2(1040, 1112), Vector2(1290, 1120)],
	[Vector2(718, 1040), Vector2(940, 1040), Vector2(1040, 1112), Vector2(1290, 1120)],
	[Vector2(1280, 2104)],
	[Vector2(700, 2100), Vector2(1280, 2104)],
	[Vector2(700, 2244), Vector2(1280, 2248), Vector2(1300, 2115)],
	[Vector2(1280, 2248), Vector2(1300, 2115)],
]
