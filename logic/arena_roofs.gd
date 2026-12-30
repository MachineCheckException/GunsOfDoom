extends RefCounted
## High-rise courtyards. Two open shafts sit on either side of the catwalk.
const REVISION := 1
const BOUNDS := Rect2(-1120, -600, 2240, 1200)
const TITLE := "Последний этаж"
const FOLDER := "roofs"
const SITES := {"A": Vector3(0, .6, -10.7), "B": Vector3(0, 0, 9.65)}
const SPAWNS := [
	Vector4(-1040, -470, 0, .85), Vector4(-1040, -368, 0, -.87),
	Vector4(-1040, -54, 0, .90), Vector4(-1040, 54, 0, -.90),
	Vector4(-1040, 368, 0, .87), Vector4(-1040, 470, 0, -.85),
	Vector4(1040, -470, 0, 2.29), Vector4(1040, -368, 0, -2.27),
	Vector4(1040, -54, 0, 2.24), Vector4(1040, 54, 0, -2.24),
	Vector4(1040, 368, 0, 2.27), Vector4(1040, 470, 0, -2.29),
]
const EXITS := [
	[Vector2(-978, -550), Vector2(-780, -550)], [Vector2(-978, -280), Vector2(-780, -280)],
	[Vector2(-978, -137), Vector2(-780, -137)], [Vector2(-978, 137), Vector2(-780, 137)],
	[Vector2(-978, 280), Vector2(-780, 280)], [Vector2(-978, 550), Vector2(-780, 550)],
	[Vector2(978, -550), Vector2(780, -550)], [Vector2(978, -280), Vector2(780, -280)],
	[Vector2(978, -137), Vector2(780, -137)], [Vector2(978, 137), Vector2(780, 137)],
	[Vector2(978, 280), Vector2(780, 280)], [Vector2(978, 550), Vector2(780, 550)],
]
const LANES := [
	[Vector2(-780, 0), Vector2(0, 0), Vector2(780, 0)],
	[Vector2(-780, 428), Vector2(0, 428), Vector2(780, 428)],
	[Vector2(-780, -480), Vector2(-228, -480), Vector2(-188, -386),
		Vector2(0, -386), Vector2(188, -386), Vector2(228, -480), Vector2(780, -480)]
]

static func zone(p: Vector3) -> String:
	if absf(p.x) > 20.8:
		return "Западный лифт" if p.x < 0 else "Восточный лифт"
	if p.z > 7.8:
		return "Техэтаж B"
	if p.z < -7.8:
		return "Вертолётная A"
	if absf(p.x) < 9:
		return "Мостик" if absf(p.z) < 1.7 else "Двор"
	return "Вентиляция"
