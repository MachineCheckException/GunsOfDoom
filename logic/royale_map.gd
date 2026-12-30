extends "res://logic/royale_zone.gd"
## North-up views of the same server timeline used for storm damage. Only
## two circles are public. Future destinations and opponents are not shown.
const Canvas = preload("res://logic/arena_canvas.gd")
const Guns = preload("res://logic/ballistics.gd")

func caption() -> String:
	if finished:
		return "Зона закрыта"
	return ("Сужение · %d с" if closing else "До сужения %d с") % remaining

func notice(body) -> String:
	if outside(body.position):
		return "За зоной · −%d HP/с" % damage()
	if stage == 1 and not closing and remaining > PAUSE[0] - 6 and not body.in_slot(Guns.Slot.PRIMARY):
		return "Подберите оружие перед собой"
	return caption()

func circles(origin: Vector3, scale: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	for at: Vector3 in [center, target]:
		var delta := (flat(at) - flat(origin)) * scale
		var r: float = radius if result.is_empty() else RADIUS[stage]
		result.append(Vector3(delta.x, delta.y, r * scale))
	return result

# Split at the four sides of the map. An interval whose midpoint lies
# inside belongs entirely to this crop. Distant circles cost no segments.
static func arcs(frame: Rect2, at: Vector2, r: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	if r < .6 or not frame.grow(r).has_point(at):
		return result
	var ends := PackedFloat64Array([0.0, TAU])
	for x: float in [frame.position.x, frame.end.x]:
		if absf(x - at.x) < r:
			var a := acos((x - at.x) / r)
			ends.append(a)
			ends.append(TAU - a)
	for y: float in [frame.position.y, frame.end.y]:
		if absf(y - at.y) < r:
			var a := asin((y - at.y) / r)
			ends.append(fposmod(a, TAU))
			ends.append(PI - a)
	ends.sort()
	for i in range(1, ends.size()):
		var mid := (ends[i - 1] + ends[i]) * .5
		if ends[i] - ends[i - 1] > .0001 and frame.has_point(at + Vector2.from_angle(mid) * r):
			result.append(Vector2(ends[i - 1], ends[i]))
	return result

static func draw(canvas, frame: Rect2, origin: Vector2, rings: PackedVector3Array) -> void:
	for i in rings.size():
		var ring := rings[i]
		var at := origin + Vector2(ring.x, ring.y)
		var r := ring.z
		for span in arcs(frame.grow(-1.5), at, r):
			var count := maxi(3, ceili((span.y - span.x) * r / 4.0) + 1)
			canvas.draw_arc(at, r, span.x, span.y, count, Canvas.COAL, 2.6, true)
			if not i:
				canvas.draw_arc(at, r, span.x, span.y, count, Canvas.DANGER, 1.4, true)
				continue
			# The dashed line and the solid rim remain distinct in greyscale.
			var dashes := PackedVector2Array()
			for j in range(0, count - 1, 2):
				for k in [j, j + 1]:
					var angle := lerpf(span.x, span.y, float(k) / (count - 1))
					dashes.append(at + Vector2.from_angle(angle) * r)
			canvas.draw_multiline(dashes, Canvas.BLUE, 1.5, true)

func overlay(hud, frame: Rect2, feet: Vector3) -> void:
	var origin: Vector2 = hud._project(Vector3.ZERO)
	var scale: float = origin.distance_to(hud._project(Vector3.RIGHT))
	draw(hud, frame, origin, circles(Vector3.ZERO, scale))
	hud.caption(367, 130, caption(), 11, Canvas.CHALK, Canvas.LEFT, true)
	hud.draw_line(Vector2(367, 149), Vector2(383, 149), Canvas.DANGER, 1.5)
	hud.caption(389, 149, "Сейчас   %d м" % ceili(radius), 10, Canvas.LIGHT)
	hud.draw_dashed_line(Vector2(367, 165), Vector2(383, 165), Canvas.BLUE, 1.5, 3)
	hud.caption(389, 165, "Далее   %d м" % int(RADIUS[stage]), 10, Canvas.LIGHT)
	if outside(feet):
		hud.caption(367, 188, "За зоной   −%d HP/с" % damage(), 11, Canvas.DANGER, Canvas.LEFT, true)
