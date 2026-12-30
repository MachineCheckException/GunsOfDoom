extends RefCounted
## Local cloth emblems. IDs are stable in the profile. Zero means no patch.
const TITLES := ["Закат", "Перевал", "Связка", "Маяк", "Опора", "Триумф"]
const GOALS := ["Стартовая", "Первый матч", "3 помощи за вечер",
	"Игрок матча", "Спасти союзника", "3 победы за вечер"]
const THREAD := [Color("ffab6b"), Color("a6dbff"), Color("5fd9b5"),
		Color("f2dd82"), Color("ff938a"), Color("c9aeff")]
const START := 1
const ALL := 0b111111
const SHIELD := [-10,-9, 0,-11, 10,-9, 10,2, 6,8, 0,11, -6,8, -10,2, -10,-9]

static func earned(row: Dictionary) -> int:
	var badges := START
	var goals := [row.matches >= 1, row.assists >= 3, row.best >= 1, row.revives >= 1, row.wins >= 3]
	for i in goals.size():
		if goals[i]:
			badges |= 1 << (i + 1)
	return badges

static func available(mask: int, id: int) -> bool:
	return id == 0 or (id > 0 and id <= TITLES.size() and bool(mask & (1 << (id - 1))))

static func _path(at: Vector2, u: float, xy: PackedFloat32Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		points.append(at + Vector2(xy[i], xy[i + 1]) * u)
	return points

static func draw(canvas: CanvasItem, at: Vector2, radius: float, id: int, locked := false) -> void:
	if not id or not available(ALL, id):
		return
	var u := radius / 11
	var thread: Color = Color("7a858e") if locked else THREAD[id - 1]
	var trim := Color("a4aaad") if locked else Color("fff3dc")
	var cloth := Color("11161e").lerp(thread, .12)
	var edge := _path(at, u, SHIELD)
	canvas.draw_colored_polygon(edge, cloth)
	canvas.draw_polyline(edge, thread, u * 1.25, true)
	if radius > 15:
		var stitches := _path(at, u * .86, SHIELD)
		for i in stitches.size() - 1:
			canvas.draw_dashed_line(stitches[i], stitches[i + 1], Color(thread, .75), .55, 1.45)
	match id:
		1: # Sun sinking behind the plateau
			canvas.draw_circle(at - Vector2(0, .8) * u, 4.7 * u, thread, true, -1, true)
			canvas.draw_rect(Rect2(at + Vector2(-5, 0) * u, Vector2(10, 4) * u), cloth)
			for i in 3:
				var p := at + Vector2(0, i * 2.2) * u
				var w := Vector2(6.6 - i * 1.4, 0) * u
				canvas.draw_line(p - w, p + w, trim if not i else thread, u * 1.2, true)
		2: # Peaks at the pass
			canvas.draw_colored_polygon(_path(at,u,[-7,3, -1,-6, 5,3]), thread)
			canvas.draw_colored_polygon(_path(at,u,[-2,3, 3,-4, 7,3]), trim)
			canvas.draw_polyline(_path(at,u,[-4,3, -1,-1, 2,3]), cloth, u * 1.5, true)
		3: # A pair of links
			canvas.draw_polyline(_path(at,u,[-2,2, -4,2, -6,0, -6,-3, -4,-5, 1,-5, 3,-3, 3,-1]), thread, u*1.9, true)
			canvas.draw_polyline(_path(at,u,[2,-2, 4,-2, 6,0, 6,3, 4,5, -1,5, -3,3, -3,1]), trim, u*1.9, true)
			canvas.draw_line(at + Vector2(-2,1) * u, at + Vector2(2,-1) * u, thread, u*1.7, true)
		4: # Beacon, split to keep the direction legible in monochrome
			canvas.draw_colored_polygon(_path(at,u,[0,-7, 2,-2, 7,0, 2,2, 0,7, -2,2, -7,0, -2,-2]), thread)
			canvas.draw_colored_polygon(_path(at,u,[0,-7, 2,-2, 7,0, 0,0]), trim)
			canvas.draw_colored_polygon(_path(at,u,[0,0, 0,7, -2,2, -7,0]), trim)
			canvas.draw_circle(at, 1.4*u, cloth, true, -1, true)
		5: # A heartbeat between two stitches
			canvas.draw_polyline(_path(at,u,[-7,0, -4,0, -2,-5, 1,5, 3,-2, 4,0, 7,0]), thread, u*1.75, true)
			canvas.draw_circle(at + Vector2(5,-4)*u, u*1.5, trim, true, -1, true)
		6: # Three wins
			canvas.draw_colored_polygon(_path(at,u,[-6,-4, -3,-1, 0,-6, 3,-1, 6,-4, 5,2, -5,2]), thread)
			canvas.draw_line(at + Vector2(-4,4) * u, at + Vector2(4,4) * u, trim, u*1.4, true)
