extends RefCounted
## Container terminal. Navigation uses the same 40 units/metre as Long.
## Coordinates are east, north, elevation, yaw. The site is in world metres.
const REVISION := 1
const BOUNDS := Rect2(-960, -600, 1920, 1200)
const TITLE := "Перегрузка"
const FOLDER := "terminal"
const SITES := {"C": Vector3(0, 0.8, 0)}
const SPAWNS := [
	Vector4(-896, -468, 0, 0.68), Vector4(-896, -364, 0, -0.75),
	Vector4(-896, -56, 0, 0.82), Vector4(-896, 56, 0, -0.82),
	Vector4(-896, 364, 0, 0.75), Vector4(-896, 468, 0, -0.68),
	Vector4(896, -468, 0, 2.46), Vector4(896, -364, 0, -2.39),
	Vector4(896, -56, 0, 2.32), Vector4(896, 56, 0, -2.32),
	Vector4(896, 364, 0, 2.39), Vector4(896, 468, 0, -2.46),
]
const EXITS := [
	[Vector2(-824, -548), Vector2(-682, -548)],
	[Vector2(-824, -278), Vector2(-682, -278)],
	[Vector2(-824, -136), Vector2(-682, -136)],
	[Vector2(-824, 136), Vector2(-682, 136)],
	[Vector2(-824, 278), Vector2(-682, 278)],
	[Vector2(-824, 548), Vector2(-682, 548)],
	[Vector2(824, -548), Vector2(682, -548)],
	[Vector2(824, -278), Vector2(682, -278)],
	[Vector2(824, -136), Vector2(682, -136)],
	[Vector2(824, 136), Vector2(682, 136)],
	[Vector2(824, 278), Vector2(682, 278)],
	[Vector2(824, 548), Vector2(682, 548)],
]
const GRAY_LANES := [
	[Vector2(-682, -414), Vector2(0, -414), Vector2(682, -414)],
	[Vector2(-682, 0), Vector2(0, 0), Vector2(682, 0)],
	[Vector2(-682, 414), Vector2(0, 414), Vector2(682, 414)],
]
const LANES := [
	GRAY_LANES[0], GRAY_LANES[1],
	[Vector2(-682, 414), Vector2(-84, 414), Vector2(-44, 474), Vector2(0, 474),
		Vector2(44, 474), Vector2(84, 414), Vector2(682, 414)],
]

static func zone(p: Vector3) -> String:
	if absf(p.x) > 18:
		return "Западные ворота" if p.x < 0 else "Восточные ворота"
	if p.z > 6:
		return "Погрузка"
	if p.z < -8.7:
		if absf(p.x) < 2.3:
			return "Перегрузка"
		return "Проход 01" if p.x < 0 else "Проход 02"
	if absf(p.x) < 6 and absf(p.z) < 3.2:
		return "Помост"
	return "Склад" if p.z < 0 else "Двор"
