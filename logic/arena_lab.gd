extends RefCounted
## Sector H. A shared rally point and four separate, sheltered entry teams.
## World positions use metres except for the common SPAWNS/EXITS/LANES format.
const REVISION := 1
const BOUNDS := Rect2(-1200, -960, 2400, 1920)
const TITLE := "Сектор Н"
const FOLDER := "lab"
const SITES := {"A": Vector3(0, 0, -12.1), "B": Vector3(0, 0, 12.1), "C": Vector3.ZERO}
const RADIUS := 2.0
const DEFENDERS := [
	Vector3(0, 0, 0), Vector3(-2, 0, -2), Vector3(2, 0, -2),
	Vector3(-2, 0, 2), Vector3(2, 0, 2),
]
# West, north, east, south. Each gate has three separate entry marks.
const WAVES := [
	[Vector3(-22, 0, 0), Vector3(-22, 0, 2.15), Vector3(-22, 0, -2.15)],
	[Vector3(0, 0, -21.2), Vector3(-2.15, 0, -21.2), Vector3(2.15, 0, -21.2)],
	[Vector3(22, 0, 0), Vector3(22, 0, -2.15), Vector3(22, 0, 2.15)],
	[Vector3(0, 0, 21.2), Vector3(2.15, 0, 21.2), Vector3(-2.15, 0, 21.2)],
]
const APPROACHES := [
	[Vector3(-22, 0, -6.35), Vector3(-6.35, 0, -6.35), Vector3(-6.35, 0, 0), Vector3.ZERO],
	[Vector3(6.35, 0, -21.2), Vector3(6.35, 0, -6.35), Vector3(6.35, 0, 0), Vector3.ZERO],
	[Vector3(22, 0, 6.35), Vector3(6.35, 0, 6.35), Vector3(6.35, 0, 0), Vector3.ZERO],
	[Vector3(-6.35, 0, 21.2), Vector3(-6.35, 0, 6.35), Vector3(-6.35, 0, 0), Vector3.ZERO],
]
const SUPPLIES := [Vector3(-13.1, 0, -12.1), Vector3(13.1, 0, -12.1)]
const EXIT := Vector3(11.9, 0, 20.7)
const EVACUATION := [Vector3.ZERO, Vector3(6.35, 0, 0), Vector3(6.35, 0, 20.7), EXIT]
const SPAWNS := [
	Vector4(-1136, -652, 0, .89), Vector4(-1136, -548, 0, -.89),
	Vector4(-1136, -52, 0, .89), Vector4(-1136, 52, 0, -.89),
	Vector4(-1136, 548, 0, .89), Vector4(-1136, 652, 0, -.89),
	Vector4(1136, -652, 0, 2.25), Vector4(1136, -548, 0, -2.25),
	Vector4(1136, -52, 0, 2.25), Vector4(1136, 52, 0, -2.25),
	Vector4(1136, 548, 0, 2.25), Vector4(1136, 652, 0, -2.25),
]
const EXITS := [
	[Vector2(-1084, -774), Vector2(-880, -774)], [Vector2(-1084, -426), Vector2(-880, -426)],
	[Vector2(-1084, -174), Vector2(-880, -174)], [Vector2(-1084, 174), Vector2(-880, 174)],
	[Vector2(-1084, 426), Vector2(-880, 426)], [Vector2(-1084, 774), Vector2(-880, 774)],
	[Vector2(1084, -774), Vector2(880, -774)], [Vector2(1084, -426), Vector2(880, -426)],
	[Vector2(1084, -174), Vector2(880, -174)], [Vector2(1084, 174), Vector2(880, 174)],
	[Vector2(1084, 426), Vector2(880, 426)], [Vector2(1084, 774), Vector2(880, 774)],
]
# Defence floor from both flanks, supply rooms, specimen rooms and extraction.
const LANES := [
	[Vector2(-880, 254), Vector2(-254, 254), Vector2(-254, 0), Vector2(0, 0),
		Vector2(254, 0), Vector2(254, 254), Vector2(880, 254)],
	[Vector2(-880, -254), Vector2(-254, -254), Vector2(-254, 0), Vector2(0, 0),
		Vector2(254, 0), Vector2(254, -254), Vector2(880, -254)],
	[Vector2(-880, 484), Vector2(-524, 484), Vector2(0, 484), Vector2(524, 484), Vector2(880, 484)],
	[Vector2(-880, -484), Vector2(-524, -484), Vector2(0, -484), Vector2(524, -484), Vector2(880, -484)],
	[Vector2(-880, -784), Vector2(-476, -828), Vector2(0, -828), Vector2(476, -828), Vector2(880, -784)],
]

static func zone(p: Vector3) -> String:
	if p.z > 17.1 and p.x > 6:
		return "Эвакуация"
	if absf(p.x) > 24.9:
		return "Шлюз 01" if p.x < 0 else "Шлюз 03"
	if absf(p.z) > 17.1:
		return "Шлюз 02" if p.z < 0 else "Шлюз 04"
	if absf(p.x) > 17.8:
		return "Западное крыло" if p.x < 0 else "Восточное крыло"
	if absf(p.z) > 8.7:
		if absf(p.x) < 8.5:
			return "Изолятор A" if p.z < 0 else "Изолятор B"
		return "Снабжение" if p.z < 0 else "Образцы"
	return "Рубеж C"
