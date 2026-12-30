extends RefCounted
## After Hours. The atrium and food court have exits on both levels.
const REVISION := 1
const BOUNDS := Rect2(-1080, -840, 2160, 1680)
const TITLE := "После закрытия"
const FOLDER := "mall"
const SITES := {"A": Vector3(0, 3.0, -13.8), "B": Vector3(0, 0, 12.5), "C": Vector3(0, 0, 4.7)}
const RADIUS := 2.0
const SPAWNS := [
	Vector4(-1016, -684, 0, .88), Vector4(-1016, -596, 0, -.88),
	Vector4(-1016, -364, 0, .88), Vector4(-1016, -276, 0, -.88),
	Vector4(-1016, -44, 0, .88), Vector4(-1016, 44, 0, -.88),
	Vector4(-1016, 276, 0, .88), Vector4(-1016, 364, 0, -.88),
	Vector4(-1016, 596, 0, .88), Vector4(-1016, 684, 0, -.88),
	Vector4(1016, -684, 0, 2.26), Vector4(1016, -596, 0, -2.26),
	Vector4(1016, -364, 0, 2.26), Vector4(1016, -276, 0, -2.26),
	Vector4(1016, -44, 0, 2.26), Vector4(1016, 44, 0, -2.26),
	Vector4(1016, 276, 0, 2.26), Vector4(1016, 364, 0, -2.26),
	Vector4(1016, 596, 0, 2.26), Vector4(1016, 684, 0, -2.26),
]
const EXITS := [
	[Vector2(-953, -769), Vector2(-768, -769)], [Vector2(-953, -511), Vector2(-768, -511)],
	[Vector2(-953, -449), Vector2(-768, -449)], [Vector2(-953, -191), Vector2(-768, -191)],
	[Vector2(-953, -129), Vector2(-768, -129)], [Vector2(-953, 129), Vector2(-768, 129)],
	[Vector2(-953, 191), Vector2(-768, 191)], [Vector2(-953, 449), Vector2(-768, 449)],
	[Vector2(-953, 511), Vector2(-768, 511)], [Vector2(-953, 769), Vector2(-768, 769)],
	[Vector2(953, -769), Vector2(768, -769)], [Vector2(953, -511), Vector2(768, -511)],
	[Vector2(953, -449), Vector2(768, -449)], [Vector2(953, -191), Vector2(768, -191)],
	[Vector2(953, -129), Vector2(768, -129)], [Vector2(953, 129), Vector2(768, 129)],
	[Vector2(953, 191), Vector2(768, 191)], [Vector2(953, 449), Vector2(768, 449)],
	[Vector2(953, 511), Vector2(768, 511)], [Vector2(953, 769), Vector2(768, 769)],
]
# Main court, shops, top of gallery, beneath it, stock corridor, atrium stairs.
const LANES := [
	[Vector2(-768, -14), Vector2(-406, -14), Vector2(-250, -188), Vector2(0, -188),
		Vector2(250, -188), Vector2(406, -14), Vector2(768, -14)],
	[Vector2(-768, -500), Vector2(0, -500), Vector2(768, -500)],
	[Vector2(-768, 552), Vector2(0, 552), Vector2(768, 552)],
	[Vector2(-768, 380), Vector2(0, 380), Vector2(768, 380)],
	[Vector2(-768, -750), Vector2(0, -750), Vector2(768, -750)],
	[Vector2(-768, 0), Vector2(-221, 0), Vector2(-221, 384), Vector2(0, 384),
		Vector2(221, 384), Vector2(221, 0), Vector2(768, 0)],
]

static func zone(p: Vector3) -> String:
	if absf(p.x) > 20.6:
		return "Вход 1" if p.x < 0 else "Вход 2"
	if p.z > 17.1:
		return "Служебный коридор"
	if p.z > 7.6:
		return "Магазины B"
	if p.z < -6.9:
		return "Галерея A" if p.y > 2.0 else "Фудкорт"
	return "Атриум C"
