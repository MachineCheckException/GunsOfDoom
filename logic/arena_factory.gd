extends RefCounted
## Shift change. Spawn and route coordinates follow the 40 units/m convention.
const REVISION := 1
const BOUNDS := Rect2(-1280, -720, 2560, 1440)
const TITLE := "Смена"
const FOLDER := "factory"
const SITES := {"A": Vector3(0, 0, -12.6), "B": Vector3(0, 1.2, 12.4)}
const RADIUS := 2.2
const SPAWNS := [
	Vector4(-1216, -616, 0, .83), Vector4(-1216, -536, 0, -.83),
	Vector4(-1216, -328, 0, .83), Vector4(-1216, -248, 0, -.83),
	Vector4(-1216, -40, 0, .83), Vector4(-1216, 40, 0, -.83),
	Vector4(-1216, 248, 0, .83), Vector4(-1216, 328, 0, -.83),
	Vector4(-1216, 536, 0, .83), Vector4(-1216, 616, 0, -.83),
	Vector4(1216, -616, 0, 2.31), Vector4(1216, -536, 0, -2.31),
	Vector4(1216, -328, 0, 2.31), Vector4(1216, -248, 0, -2.31),
	Vector4(1216, -40, 0, 2.31), Vector4(1216, 40, 0, -2.31),
	Vector4(1216, 248, 0, 2.31), Vector4(1216, 328, 0, -2.31),
	Vector4(1216, 536, 0, 2.31), Vector4(1216, 616, 0, -2.31),
]
const EXITS := [
	[Vector2(-1156, -692), Vector2(-976, -692)], [Vector2(-1156, -460), Vector2(-976, -460)],
	[Vector2(-1156, -404), Vector2(-976, -404)], [Vector2(-1156, -172), Vector2(-976, -172)],
	[Vector2(-1156, -116), Vector2(-976, -116)], [Vector2(-1156, 116), Vector2(-976, 116)],
	[Vector2(-1156, 172), Vector2(-976, 172)], [Vector2(-1156, 404), Vector2(-976, 404)],
	[Vector2(-1156, 460), Vector2(-976, 460)], [Vector2(-1156, 692), Vector2(-976, 692)],
	[Vector2(1156, -692), Vector2(976, -692)], [Vector2(1156, -460), Vector2(976, -460)],
	[Vector2(1156, -404), Vector2(976, -404)], [Vector2(1156, -172), Vector2(976, -172)],
	[Vector2(1156, -116), Vector2(976, -116)], [Vector2(1156, 116), Vector2(976, 116)],
	[Vector2(1156, 172), Vector2(976, 172)], [Vector2(1156, 404), Vector2(976, 404)],
	[Vector2(1156, 460), Vector2(976, 460)], [Vector2(1156, 692), Vector2(976, 692)],
]
# Direct floor, two outer lanes, then both crossovers linking the floor to A/B.
const LANES := [
	[Vector2(-976, 0), Vector2(0, 0), Vector2(976, 0)],
	[Vector2(-976, 608), Vector2(-496, 608), Vector2(-496, 424), Vector2(-196, 424),
		Vector2(0, 504), Vector2(196, 424), Vector2(496, 424), Vector2(496, 608), Vector2(976, 608)],
	[Vector2(-976, -496), Vector2(0, -496), Vector2(976, -496)],
	[Vector2(-976, 0), Vector2(-252, 0), Vector2(-252, 420), Vector2(0, 504),
		Vector2(252, 420), Vector2(252, 0), Vector2(976, 0)],
	[Vector2(-976, 0), Vector2(-320, 0), Vector2(-320, -496), Vector2(0, -496),
		Vector2(320, -496), Vector2(320, 0), Vector2(976, 0)],
]

static func zone(p: Vector3) -> String:
	if absf(p.x) > 25.8:
		return "Западная проходная" if p.x < 0 else "Восточная проходная"
	if p.z < -8:
		return "Насосная A" if absf(p.x) < 9 else "Служебный ход"
	if p.z > 8:
		return "Галерея B" if absf(p.x) < 14 else "Маршевая лестница"
	if absf(p.z) < 2.75:
		return "Цех"
	return "Турбины" if absf(p.x) > 10 else "Распределитель"
