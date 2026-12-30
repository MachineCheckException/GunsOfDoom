extends RefCounted
## Objective coordinates come only from the public status packet. Role ids
## may affect instructions, never where we draw an opponent or a target.
const Canvas = preload("res://logic/arena_canvas.gd")
const Rules = preload("res://logic/party_rules.gd")
const Path = preload("res://logic/objective_path.gd")
const FRAME := Rect2(128, 26, 224, 220)
var rows: Array[Dictionary] = []
var route := Path.new()
var title := ""

func clear() -> void:
	rows.clear()
	title = ""

func _add(at: Vector3, name: String, badge: String, color: Color) -> void:
	rows.append({"at": at, "name": name, "badge": badge, "color": color})

func sync(scenario: int, marks: PackedVector3Array, _status: Dictionary, run) -> void:
	clear()
	if not run.online or not run.friends or marks.is_empty():
		return
	if scenario in [Rules.POINT, Rules.MOVING]:
		title = "Захват"
		_add(marks[0], "Точка", "1", Canvas.ORANGE)
		if scenario == Rules.MOVING and marks.size() > 1:
			_add(marks[1], "Далее", "2", Canvas.BLUE)

func _arrow(canvas, at: Vector2, direction: Vector2, color: Color) -> void:
	if direction.is_zero_approx():
		direction = Vector2.UP
	var cross := direction.orthogonal() * 4
	canvas.draw_colored_polygon(PackedVector2Array([at + direction * 5, at - direction * 4 + cross,
			at - direction, at - direction * 4 - cross]), color)

func _world(panel, row: Dictionary, area: Rect2) -> void:
	var runner = panel._run.runner
	var position: Vector3 = row.at + Vector3.UP * 1.12
	var camera: Camera3D = runner.camera
	var local := camera.to_local(position)
	var aim: Vector2 = panel.size * 0.5
	if local.z < -0.02:
		aim = camera.unproject_position(position)
	else:
		aim.x = panel.size.x * (-1 if local.x < 0 else 2)
	var distance := roundi(row.at.distance_to(runner.position))
	var text := "%s   %d м" % [row.name, distance]
	var span := Vector2(23 + ceili(Canvas.measure(text, 10, true)), 18)
	var box: Rect2 = panel._place(aim, area, span)
	if not box.has_area():
		return
	panel._boxes.append(box)
	panel.cut(box, Color(Canvas.COAL, 0.9), 3)
	_arrow(panel, box.position + Vector2(10, 9), (aim - box.get_center()).normalized(), row.color)
	panel.caption(box.position.x + 19, box.position.y + 9, text, 10, row.color, Canvas.LEFT, true)
	if area.has_point(aim) and panel._free(Rect2(aim - Vector2(5, 5), Vector2(10, 10))):
		panel.draw_circle(aim, 4, Canvas.COAL)
		panel.draw_arc(aim, 3, 0, TAU, 15, row.color, 1.6, true)

func draw_field(panel, area: Rect2) -> void:
	for i in mini(2, rows.size()):
		_world(panel, rows[i], area)

func _walk(hud, run, end: Vector3, color: Color) -> float:
	var path := route.find(run.world, run.layout.arena, run.runner.position, end)
	if path.size() < 2:
		return 0
	var points := PackedVector2Array()
	var meters := 0.0
	for i in path.size():
		if i:
			meters += path[i - 1].distance_to(path[i])
		points.append(hud._project(path[i]))
	hud.draw_polyline(points, Canvas.COAL, 3.4, true)
	hud.draw_polyline(points, color, 1.4, true)
	var gap := 0.0
	for i in range(1, points.size()):
		var section := points[i] - points[i - 1]
		gap += section.length()
		if gap >= 26 and points[i].distance_to(points[-1]) >= 12:
			_arrow(hud, points[i], section.normalized(), color)
			gap = 0.0
	return meters

func _badge(hud, at: Vector2, row: Dictionary) -> void:
	hud.draw_circle(at, 9.0, Canvas.COAL)
	hud.draw_arc(at, 7, 0, TAU, 24, row.color, 1.4, true)
	hud.caption(at.x, at.y, row.badge, 10, Canvas.CHALK, Canvas.MID, true)

func draw_map(hud, run) -> void:
	var meters := _walk(hud, run, rows[0].at, rows[0].color)
	hud.caption(367, 57, title, 13, Canvas.CHALK, Canvas.LEFT, true)
	var frame := FRAME.grow(-4)
	for i in rows.size():
		var row := rows[i]
		var point: Vector2 = hud._project(row.at)
		_badge(hud, point.clamp(frame.position, frame.end).round(), row)
		var distance := roundi(row.at.distance_to(run.runner.position))
		var y := 82 + i * 27
		_badge(hud, Vector2(375, y), row)
		hud.caption(389, y - 5, row.name, 11, row.color, Canvas.LEFT, true)
		hud.caption(389, y + 6, "%d м" % distance, 10, Canvas.CHALK)
	if meters > 0.0:
		hud.caption(367, 77 + rows.size() * 27, "Путь   %d м" % roundi(meters), 10, rows[0].color)
