extends RefCounted
## Upper tunnels. Four screened approaches meet at a short fork. One lane
## goes across the straight corridor, the other wraps the back of the stack.
const REVISION := 1
const BOUNDS := Rect2(-2140, 756, 892, 924)
const SPAWNS := [
	Vector4(-1698, 820, 32, -1.12), Vector4(-1640, 910, 32, -1.43),
	Vector4(-1302, 1082, 32, 3.03), Vector4(-1368, 1184, 32, 1.83),
	Vector4(-2000, 1612, 32, 1.35), Vector4(-1952, 1500, 32, 1.63),
	Vector4(-2094, 1196, 32, -0.55), Vector4(-2022, 1252, 32, -1.06),
]
const COVER := [
	[Rect2(-1750, 970, 84, 36), 32, 132],
	[Rect2(-1464, 1104, 44, 178), 32, 132],
	[Rect2(-1710, 1128, 76, 64), 32, 132],
	[Rect2(-2056, 1408, 82, 44), 32, 132],
	[Rect2(-1972, 1146, 48, 108), 32, 132],
]
const LANES := [
	[Vector2(-1550, 1236), Vector2(-1860, 1236)],
	[Vector2(-1550, 1072), Vector2(-1758, 1072), Vector2(-1792, 1206), Vector2(-1860, 1236)],
]
const EXITS := [
	[Vector2(-1630, 930), Vector2(-1628, 1040), Vector2(-1540, 1072)],
	[Vector2(-1628, 1040), Vector2(-1540, 1072)],
	[Vector2(-1400, 1064), Vector2(-1540, 1072)],
	[Vector2(-1376, 1064), Vector2(-1540, 1072)],
	[Vector2(-1946, 1484), Vector2(-1946, 1342), Vector2(-1860, 1300)],
	[Vector2(-1946, 1342), Vector2(-1860, 1300)],
	[Vector2(-2012, 1216), Vector2(-2004, 1316), Vector2(-1860, 1300)],
	[Vector2(-2004, 1316), Vector2(-1860, 1300)],
]
