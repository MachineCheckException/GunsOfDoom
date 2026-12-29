extends RefCounted
## Red starts on the southern ridge. Yellow starts below the CT bridge.
## Rows are [east, north, yaw] in the source map's horizontal coordinates.
const Runner = preload("res://logic/runner.gd")
const CLEARANCE := 2.0 * Runner.RADIUS + 0.01
# Each base has at least one more point than the total number of fighters.
# Points are >= 1.5 m apart, so any occupied cylinder excludes at most one.
const POINTS := [
	[
		Vector3(-1550, -700, -0.02), Vector3(-1710, -714, -0.04), Vector3(-1420, -700, 0.02),
		Vector3(-1290, -700, 0.03), Vector3(-1690, -845, -0.28), Vector3(-1560, -835, -0.25),
		Vector3(-1435, -846, -0.25), Vector3(-1314, -835, -0.28), Vector3(-1660, -578, 0.24),
		Vector3(-1542, -565, 0.31), Vector3(-1410, -580, 0.28), Vector3(-1286, -566, 0.36),
		Vector3(-1720, -408, 0.96), Vector3(-1456, -408, 0.96), Vector3(-1380, -408, 0.96),
		Vector3(-1296, -408, 1.00), Vector3(-1524, -412, 0.96), Vector3(-1216, -412, 1.20),
		Vector3(-1136, -416, 1.45), Vector3(-1588, -436, 0.92), Vector3(-1660, -456, 0.88),
		Vector3(-1376, -480, 0.83), Vector3(-1256, -484, 0.97), Vector3(-1540, -492, 0.80),
		Vector3(-1720, -504, 0.78), Vector3(-1468, -504, 0.78), Vector3(-1608, -516, 0.75),
		Vector3(-1176, -524, 1.18), Vector3(-1352, -544, 0.67), Vector3(-1476, -572, 0.58),
		Vector3(-1568, -632, 0.12), Vector3(-1340, -632, 0.18), Vector3(-1224, -632, 0.24),
		Vector3(-1136, -632, 0.31), Vector3(-1712, -636, 0.10), Vector3(-1484, -636, 0.13),
		Vector3(-1944, -660, 0.15), Vector3(-1876, -660, 0.20), Vector3(-1784, -660, 2.85),
		Vector3(-1632, -664, 0.07), Vector3(-1356, -696, 0.05), Vector3(-1484, -708, 0.02),
		Vector3(-1192, -716, 0.01), Vector3(-1948, -724, -0.06), Vector3(-1788, -732, -3.01),
		Vector3(-1872, -740, -2.77), Vector3(-1356, -760, -0.08), Vector3(-1628, -764, -0.06),
		Vector3(-1560, -768, -0.07), Vector3(-1492, -772, -0.08), Vector3(-1424, -776, -0.10),
		Vector3(-1252, -776, -0.14), Vector3(-1740, -784, -2.80), Vector3(-1816, -796, -2.57),
		Vector3(-1136, -796, -0.27), Vector3(-1948, -820, -0.37), Vector3(-1376, -820, -0.19),
		Vector3(-1872, -852, -2.07), Vector3(-1768, -852, -2.48), Vector3(-1624, -852, -0.17),
		Vector3(-1216, -852, -0.36),
	], [
		Vector3(380, 2200, 3.10), Vector3(164, 2208, 2.97), Vector3(270, 2196, -3.08),
		Vector3(157, 2100, -3.02), Vector3(265, 2095, -2.91), Vector3(385, 2101, -0.25),
		Vector3(472, 2172, 0.02), Vector3(168, 2340, 2.61), Vector3(300, 2340, 2.75),
		Vector3(452, 2310, 0.78), Vector3(225, 2450, 2.48), Vector3(400, 2440, 1.03),
		Vector3(253, 2504, 1.90), Vector3(313, 2504, 1.11), Vector3(377, 2504, 1.29),
		Vector3(487, 2503, 1.99), Vector3(185, 2496, 1.72), Vector3(123, 2493, 1.34),
		Vector3(340, 2450, 1.11), Vector3(461, 2448, 1.99), Vector3(282, 2429, 0.91),
		Vector3(123, 2426, 1.29), Vector3(185, 2402, 1.78), Vector3(488, 2393, 2.14),
		Vector3(337, 2389, 0.99), Vector3(246, 2380, 2.02), Vector3(430, 2375, 1.99),
		Vector3(378, 2344, 1.05), Vector3(226, 2323, 2.05), Vector3(122, 2299, 1.09),
		Vector3(326, 2285, 0.61), Vector3(387, 2284, 0.87), Vector3(180, 2278, 1.92),
		Vector3(-104, 2276, 1.50), Vector3(-42, 2276, 1.94), Vector3(265, 2276, 2.35),
		Vector3(95, 2238, 0.73), Vector3(427, 2238, 2.35), Vector3(488, 2238, 2.57),
		Vector3(221, 2232, 2.35), Vector3(324, 2224, 0.26), Vector3(-76, 2222, 1.80),
		Vector3(-15, 2220, 2.36), Vector3(-201, 2179, 2.95), Vector3(29, 2178, 3.07),
		Vector3(-95, 2164, 3.09), Vector3(321, 2161, 3.13), Vector3(132, 2156, 3.13),
		Vector3(214, 2155, 3.13), Vector3(-26, 2151, 3.14), Vector3(-152, 2141, -3.10),
		Vector3(74, 2137, -3.11), Vector3(443, 2119, -0.34), Vector3(20, 2109, -3.03),
		Vector3(-201, 2105, -2.85), Vector3(-89, 2103, -2.96), Vector3(326, 2083, -3.04),
		Vector3(-145, 2078, -2.80), Vector3(-33, 2078, -2.92), Vector3(91, 2078, -2.98),
		Vector3(488, 2078, -3.06),
	],
]

static func feet(team: int, index: int) -> Vector3:
	var p: Vector3 = POINTS[team][index]
	var floor_height := 128.0 if team == 0 else -128.0
	return Vector3(p.x, floor_height + 0.2, -p.y) / 40.0

static func yaw(team: int, index: int) -> float:
	return POINTS[team][index].z

static func pick(team: int, occupied: Array[Vector3], rng: RandomNumberGenerator, previous: int = -1) -> int:
	# Both bases have level floors. A jumper may still overlap a spawn, while
	# a player on the bridge above the yellow base cannot block it.
	var base_y := feet(team, 0).y
	var nearby: Array[Vector2] = []
	for other in occupied:
		if absf(other.y - base_y) < Runner.STANDING:
			nearby.append(Vector2(other.x, other.z))
	# Prefer open ground, randomizing nearly equal choices and any spots
	# farther than 5 m from the nearest player.
	var best := -1.0
	var choice := -1
	for i in POINTS[team].size():
		if i == previous:
			continue
		var point := feet(team, i)
		var candidate := Vector2(point.x, point.z)
		var nearest_sq := 25.0
		for other in nearby:
			nearest_sq = minf(nearest_sq, candidate.distance_squared_to(other))
			if nearest_sq <= best:
				break
		if nearest_sq < CLEARANCE * CLEARANCE or nearest_sq <= best:
			continue
		var score := nearest_sq * rng.randf_range(0.86, 1.0)
		if score > best:
			best = score
			choice = i
	return choice
