extends RefCounted
## Site B. The two sides can meet by the tunnels, at the double doors, or
## across the raised site. The eastern steps give that site a second approach.
const REVISION := 1
const BOUNDS := Rect2(-2092, 1816, 730, 1248)
# World metres, unlike the map-unit layout below.
const SITE := Vector3(-47.6, 0.8, -65.6)
const RADIUS := 2.15
# Keep the rear alcoves out of regular team starts near the objective.
const TEAM_SPAWNS := 12
const SPAWNS := [
	Vector4(-2040, 1948, 0, 0.12), Vector4(-1960, 1952, 0, 0.12),
	Vector4(-2052, 2078, 0, 0.06), Vector4(-1966, 2084, 0, 0.09),
	Vector4(-2052, 2224, 0, 0.02), Vector4(-1966, 2212, 0, 0.04),
	Vector4(-1424, 1950, 0, 3.04), Vector4(-1504, 1946, 0, 3.08),
	Vector4(-1414, 2082, 0, 3.04), Vector4(-1500, 2074, 0, 3.08),
	Vector4(-1420, 2210, 0, 3.08), Vector4(-1502, 2220, 0, 3.05),
	Vector4(-2060, 2990, 32, 1.15), Vector4(-1918, 2990, 32, 1.42),
	Vector4(-1604, 2850, 0, 1.18), Vector4(-1482, 2840, 0, 1.54),
]
const COVER := [
	[Rect2(-1772, 1920, 84, 336), 0, 122],
	[Rect2(-2092, 1986, 180, 46), 0, 114],
	[Rect2(-2092, 2128, 158, 38), 0, 110],
	[Rect2(-2092, 2260, 188, 38), 0, 122],
	[Rect2(-1550, 1986, 188, 46), 0, 114],
	[Rect2(-1530, 2128, 168, 38), 0, 110],
	[Rect2(-1558, 2260, 196, 58), 0, 122],
	[Rect2(-2012, 2940, 44, 124), 32, 152],
	[Rect2(-2060, 2774, 198, 66), 32, 152],
	[Rect2(-1560, 2820, 44, 98), 0, 120],
	[Rect2(-1720, 2738, 226, 28), 0, 120],
	# Bridge the kerb between the lower yard and the capture area.
	[Rect2(-1772, 2632, 28, 112), 32, 48, &"step"],
	[Rect2(-1744, 2632, 32, 112), 0, 64, &"step"],
	[Rect2(-1712, 2632, 28, 112), 0, 48, &"step"],
	[Rect2(-1684, 2632, 28, 112), 0, 32, &"step"],
	[Rect2(-1656, 2632, 28, 112), 0, 16, &"step"],
]
const WEST_RAMP := [Vector2(-1832, 2284), Vector2(-1930, 2330), Vector2(-1930, 2500),
	Vector2(-1904, 2624), Vector2(-1820, 2688)]
const EAST_STEPS := [Vector2(-1532, 2688), Vector2(-1532, 2380), Vector2(-1628, 2298)]
const LANES := [
	[Vector2(-1832, 1882), Vector2(-1628, 1882)],
	[Vector2(-1832, 2298), Vector2(-1628, 2298)],
	WEST_RAMP + EAST_STEPS,
]
const EXITS := [
	[Vector2(-1832, 1948)], [Vector2(-1832, 1948)],
	[Vector2(-1832, 2070)], [Vector2(-1832, 2070)],
	[Vector2(-1832, 2210)], [Vector2(-1832, 2210)],
	[Vector2(-1628, 1948)], [Vector2(-1628, 1948)],
	[Vector2(-1628, 2070)], [Vector2(-1628, 2070)],
	[Vector2(-1628, 2210)], [Vector2(-1628, 2210)],
	[Vector2(-2040, 2910), Vector2(-1960, 2880), Vector2(-1850, 2874), Vector2(-1820, 2842), Vector2(-1820, 2688)],
	[Vector2(-1910, 2880), Vector2(-1850, 2874), Vector2(-1820, 2842), Vector2(-1820, 2688)],
	[Vector2(-1600, 2792), Vector2(-1464, 2792), Vector2(-1464, 2688), Vector2(-1532, 2688)],
	[Vector2(-1464, 2792), Vector2(-1464, 2688), Vector2(-1532, 2688)],
]

static func rear_route(index: int, lane: int) -> Array:
	var west := index < TEAM_SPAWNS + 2
	if lane == 2:
		var across: Array = EAST_STEPS.duplicate() if west else WEST_RAMP.duplicate()
		if not west:
			across.reverse()
		return EXITS[index] + across
	var descent: Array = WEST_RAMP.duplicate() if west else EAST_STEPS.duplicate()
	var path: Array = LANES[lane].duplicate()
	if west:
		descent.reverse()
	else:
		path.reverse()
	return EXITS[index] + descent + path
