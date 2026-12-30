extends RefCounted
## Objective coordinates come only from the public status packet. Role ids
## may affect instructions, never where we draw an opponent or a target.
const Canvas = preload("res://logic/arena_canvas.gd")
const Rules = preload("res://logic/party_rules.gd")
const Layout = preload("res://logic/arena_layout.gd")
const Escape = preload("res://logic/escape_plan.gd")
const Path = preload("res://logic/objective_path.gd")
const SIDES = preload("res://logic/duel_panel.gd").TEAM_COLORS
const FRAME := Rect2(128, 26, 224, 220)
var rows: Array[Dictionary] = []
var route := Path.new()
var _other_route: Path
var title := ""
var sites := false
var royale := false
var storm := preload("res://logic/royale_map.gd").new()
var _bases := PackedVector3Array()
var track := PackedVector3Array()

func clear() -> void:
	rows.clear()
	sites = false
	royale = false
	_bases.clear()
	track.clear()
	title = ""

func _add(at: Vector3, name: String, badge: String, color: Color) -> void:
	rows.append({"at": at, "name": name, "badge": badge, "color": color})

func sync(scenario: int, marks: PackedVector3Array, status: Dictionary, run) -> void:
	clear()
	if not run.online or not run.friends:
		return
	sites = scenario in [Rules.CHARGE_ONE, Rules.CHARGE, Rules.CHARGE_FIVE, Rules.ESCAPE]
	if marks.is_empty():
		return
	if scenario in [Rules.POINT, Rules.MOVING]:
		title = "Захват"
		_add(marks[0], "Точка", "1", Canvas.ORANGE)
		if scenario == Rules.MOVING and marks.size() > 1:
			_add(marks[1], "Далее", "2", Canvas.BLUE)
	elif scenario == Rules.FLAGS and marks.size() >= 4 and run.local_team in [0, 1]:
		_flags(marks, status, run.local_team, run.local_slot)
	elif scenario == Rules.ESCAPE:
		_escape(marks, status, run)
	elif scenario == Rules.PAYLOAD:
		_cargo(marks, status, run.layout.arena)
	elif scenario == Rules.MISSION:
		_relay_room(marks, status, run)
	elif scenario == Rules.ROYALE and marks.size() == 2 and storm.sample(status, run.arena._server_tick):
		royale = true
		title = "Зона %d/3" % storm.stage
		_add(storm.target, "К центру", "+", Canvas.BLUE)
	elif sites:
		_charge(marks, status, run, scenario == Rules.CHARGE_ONE)

func _relay_room(marks: PackedVector3Array, status: Dictionary, run) -> void:
	var stage: int = status.get("stage", -1)
	if stage not in [0, 1, 2] or marks.size() != (2 if stage == 1 else 1):
		return
	if run.layout.spillway:
		run.layout.spillway.present(stage)
	title = "Второй контур"
	if stage == 0:
		_add(marks[0], "Предохранитель", "1", Canvas.BLUE)
	elif stage == 2:
		_add(marks[0], "Выход", "3", Color("91ff7e"))
	else:
		# Point each partner at a different breaker. Either player may
		# still choose the other console and the server accepts the swap.
		for i in 2:
			var index: int = (run.local_slot + i) & 1
			_add(marks[index], "Пульт %d" % (index + 1), str(index + 1), Canvas.ORANGE if not i else Canvas.BLUE)
			if status.get("progress", 0):
				_progress(rows.back(), status)

func _charge(marks: PackedVector3Array, status: Dictionary, run, single: bool) -> void:
	var stage: int = status.get("stage", 0)
	if stage < 0 or stage >= 5 or run.local_team not in [0, 1] or (not single and marks.size() < 2):
		return
	# Dropping a malformed coordinate would change the meaning of later slots.
	if marks.size() != status.get("marks", []).size():
		return
	var here: Vector3 = run.runner.position
	var carrier: int = status.get("carrier", -1)
	var has_charge := marks.size() >= 3
	var nearest := 0
	var labels := ["A", "B"]
	if not single and here.distance_squared_to(marks[1]) < here.distance_squared_to(marks[0]):
		nearest = 1
	# Only a coordinate sent explicitly by the server can locate the charge.
	# Never follow the carrier or infer the site from a peer's transform.
	if stage >= 3:
		if not has_charge:
			return
		var planted := 0
		if not single and marks[2].distance_squared_to(marks[1]) < marks[2].distance_squared_to(marks[0]):
			planted = 1
		title = "Установлен" if stage == 3 else "Обезвреживание"
		_add(marks[2], "Заряд " + labels[planted], "", Canvas.DANGER)
		rows.back().charge = true
		if stage == 4:
			_progress(rows.back(), status)
		return
	title = "Площадка" if single else "Площадки"
	if stage == 1 and has_charge and carrier < 0:
		_add(marks[2], "Заряд", "", Canvas.DANGER)
		rows.back().charge = true
		rows.back().detail = "Выпал"
	if stage == 2:
		title = "Установка"
	for i in (1 if single else 2):
		var index := nearest if i == 0 else 1 - nearest
		_add(marks[index], "Точка " + labels[index], labels[index], Canvas.ORANGE if index == 0 else Canvas.BLUE)
		rows.back().site = index
	if stage == 2 and carrier >= 0 and carrier == run.local_slot:
		_progress(rows[0], status)

func _progress(row: Dictionary, status: Dictionary) -> void:
	var total: int = status.get("total", 0)
	if total > 0:
		var fraction := clampf(float(status.get("progress", 0)) / total, 0, 1)
		row.detail = "%d%%" % roundi(fraction * 100)
		row.progress = fraction

func _escape(marks: PackedVector3Array, status: Dictionary, run) -> void:
	var stage: int = status.get("stage", -1)
	if marks.size() != 3 or stage < 0 or stage >= Escape.OUT or run.local_team not in [0, 1]:
		return
	var carrier: int = status.get("carrier", -1)
	var ours: bool = carrier >= 0
	var live := Escape.site(stage)
	title = "Побег с грузом"
	if live >= 0:
		var paused := Escape.blocked(stage)
		var action := "Удержать" if ours else "Отбить"
		if paused:
			action = "Зачистить" if ours else "Стоп"
		var label: String = Escape.SITES[live]
		var color := Canvas.DANGER if paused or not ours else Canvas.BLUE
		_add(marks[live+1], action + " " + label, label, color)
		rows.back().site = live
		_progress(rows.back(), status)
		if paused:
			rows.back().detail = "Пауза"
		elif status.get("total", 0) > 0:
			var left: float = float(status.total - status.get("progress", 0)) / 70.0
			rows.back().detail = "%.1f с" % maxf(0.0, left)
		return
	var carrying: bool = stage == Escape.TRANSIT and ours and run.local_slot == carrier
	if stage != Escape.TRANSIT:
		_add(marks[0], "Кейс", "", Canvas.ORANGE)
		rows.back().detail = "В цеху" if stage == Escape.DEPOT else "На земле"
		if stage == Escape.DROPPED and status.get("until", 0) > run.arena._server_tick:
			var left: int = status.until - run.arena._server_tick
			rows.back().name = "Кейс %d с" % ceili(left / 70.0)
		rows.back().case_tag = true
	elif not carrying:
		_add(marks[0], "Прикрыть" if ours else "Перехват", "", Canvas.BLUE if ours else Canvas.DANGER)
		rows.back().detail = "Наш груз" if ours else "Засечка"
		rows.back().case_tag = true
	var here: Vector3 = run.runner.position
	var closer := int(here.distance_squared_to(marks[2]) < here.distance_squared_to(marks[1]))
	for i in 2:
		var index := closer if i == 0 else 1 - closer
		var gate: String = Escape.SITES[index]
		_add(marks[index+1], "%s · %d с" % [gate, Escape.SECONDS[index]], gate, Canvas.ORANGE if index == 0 else Canvas.BLUE)
		rows.back().detail = Escape.NAMES[index]
		rows.back().site = index
	if carrying:
		rows[1].alternate = true

func _cargo(marks: PackedVector3Array, status: Dictionary, arena: int) -> void:
	title = "Попытка %d" % clampi(status.get("stage", 1), 1, 2)
	_add(marks[0], "Груз", "", Canvas.ORANGE)
	rows.back().cargo = true
	_progress(rows.back(), status)
	if marks.size() < 2:
		return
	_add(marks[1], "Рубеж", ">", Canvas.BLUE)
	# Cargo follows the published lane, including every bend. The walking
	# graph can take shortcuts that do not belong on the cargo's track.
	var lane: Array = Layout.objectives(arena).route
	var begin := _along(lane, marks[0])
	var end := _along(lane, marks[1])
	if begin < 0 or end < 0 or is_equal_approx(begin, end):
		return
	track.append(marks[0])
	var index := floori(begin) + 1 if begin < end else ceili(begin) - 1
	while (index < end if begin < end else index > end):
		track.append(lane[index])
		index += 1 if begin < end else -1
	track.append(marks[1])

func _along(lane: Array, at: Vector3) -> float:
	var best := 1.0
	var cursor := -1.0
	for i in range(1, lane.size()):
		var start: Vector3 = lane[i - 1]
		var point := Geometry3D.get_closest_point_to_segment(at, start, lane[i])
		var distance := point.distance_squared_to(at)
		if distance < best:
			best = distance
			cursor = i - 1 + start.distance_to(point) / maxf(start.distance_to(lane[i]), 0.001)
	return cursor

func _flags(marks: PackedVector3Array, status: Dictionary, ours: int, slot: int) -> void:
	title = "Флаги"
	_bases = marks.slice(2, 4)
	var other := 1 - ours
	var stage: int = status.get("stage", 0)
	var holding: bool = slot >= 0 and status.get("carrier" if other else "star", -1) == slot \
			and (stage & (1 << other)) != 0
	var missing := (stage & (5 << ours)) != 0
	if holding:
		_add(_bases[ours], "Домой", "Б", SIDES[ours])
		rows.back().detail = "С флагом"
		rows.back().side = ours
	var order := [ours, other] if missing else [other, ours]
	for side: int in order:
		if holding and (side == other or not missing):
			continue
		var dropped := (stage & (4 << side)) != 0
		var taken := (stage & (1 << side)) != 0
		var action := "Прикрыть" if taken else "Забрать"
		if side == ours:
			action = "Вернуть" if missing else "Защита"
		_add(marks[side], action, "", SIDES[side])
		rows.back().detail = "Брошен" if dropped else ("Унесён" if taken else "На базе")
		rows.back().side = side
		rows.back().flag = true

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
	if row.has("progress"):
		panel.draw_rect(Rect2(box.position.x + 3, box.end.y - 2, (box.size.x - 6) * row.progress, 1.5), row.color)
	if area.has_point(aim) and panel._free(Rect2(aim - Vector2(5, 5), Vector2(10, 10))):
		if row.get("flag", false) or row.get("cargo", false) or sites:
			_badge(panel, aim.round(), row)
			return
		panel.draw_circle(aim, 4, Canvas.COAL)
		panel.draw_arc(aim, 3, 0, TAU, 15, row.color, 1.6, true)

func draw_field(panel, area: Rect2) -> void:
	for i in mini(2, rows.size()):
		_world(panel, rows[i], area)

func _walk(hud, run, end: Vector3, color: Color, second := false) -> float:
	if second and not _other_route:
		_other_route = Path.new()
	var cache := _other_route if second else route
	var path := cache.find(run.world, run.layout.arena, run.runner.position, end)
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
	if row.get("case_tag", false):
		hud.draw_rect(Rect2(at - Vector2(6, 3), Vector2(12, 8)), row.color)
		hud.draw_rect(Rect2(at - Vector2(3, 5), Vector2(6, 2)), row.color)
		for x in [-3, 3]:
			hud.draw_line(at + Vector2(x, -3), at + Vector2(x, 5), Canvas.COAL, 1.6)
		return
	if row.get("charge", false):
		hud.draw_rect(Rect2(at - Vector2(6, 3), Vector2(12, 8)), row.color)
		hud.draw_rect(Rect2(at - Vector2(3, 5), Vector2(6, 2)), row.color)
		for x in [-3, 0, 3]:
			hud.draw_line(at + Vector2(x, -1), at + Vector2(x, 3), Canvas.COAL, 1.4)
		return
	if row.get("cargo", false):
		hud.draw_rect(Rect2(at - Vector2(5, 4), Vector2(10, 8)), row.color, false, 1.5)
		hud.draw_line(at + Vector2(-4, 3), at + Vector2(4, -3), row.color, 1.5, true)
		hud.draw_line(at + Vector2(-4, -3), at + Vector2(4, 3), row.color, 1.5, true)
		return
	if row.get("flag", false):
		hud.draw_line(at + Vector2(-3, -5), at + Vector2(-3, 5), Canvas.CHALK, 1.4)
		hud.draw_colored_polygon(PackedVector2Array([at + Vector2(-2, -5), at + Vector2(5, -5),
				at + Vector2(3, -2), at + Vector2(5, 1), at + Vector2(-2, 1)]), row.color)
		return
	hud.draw_arc(at, 7, 0, TAU, 24, row.color, 1.4, true)
	hud.caption(at.x, at.y, row.badge, 10, Canvas.CHALK, Canvas.MID, true)

func _cart_track(hud) -> void:
	# Run the dashed track beside the route on shared lanes. The cart and
	# the player may be heading in opposite directions toward each other.
	var line := PackedVector2Array()
	for i in track.size():
		var before: Vector2 = hud._project(track[maxi(0, i - 1)])
		var after: Vector2 = hud._project(track[mini(track.size() - 1, i + 1)])
		line.append(hud._project(track[i]) + (after - before).orthogonal().normalized() * 4.5)
	for i in range(1, line.size()):
		var a := line[i - 1]
		var b := line[i]
		if a.distance_squared_to(b) > 0.01:
			hud.draw_line(a, b, Canvas.COAL, 3.2, true)
			hud.draw_dashed_line(a, b, Canvas.BLUE, 1.5, 4.0)
			if a.distance_squared_to(b) > 28 * 28:
				_arrow(hud, a.lerp(b, 0.38), (b - a).normalized(), Canvas.BLUE)

func draw_map(hud, run) -> void:
	if royale and storm.sample(run.arena.room_state.objective, run.arena._server_tick):
		storm.overlay(hud, FRAME, run.runner.position)
	if not track.is_empty():
		_cart_track(hud)
	var alternatives: bool = rows.size() == 2 and rows[1].get("alternate", false)
	var second := _walk(hud, run, rows[1].at, rows[1].color, true) if alternatives else 0.0
	var meters := _walk(hud, run, rows[0].at, rows[0].color)
	hud.caption(367, 57, title, 13, Canvas.CHALK, Canvas.LEFT, true)
	var frame := FRAME.grow(-4)
	for side in _bases.size():
		var base: Vector2 = hud._project(_bases[side])
		hud.draw_arc(base, 11, 0, TAU, 28, Canvas.COAL, 3.4)
		hud.draw_arc(base, 11, 0, TAU, 28, SIDES[side], 1.4)
	for i in rows.size():
		var row := rows[i]
		var point: Vector2 = hud._project(row.at)
		# A planted or dropped charge wins over a nearby site letter.
		if i == 0 or not (rows[0].get("charge", false) or rows[0].get("case_tag", false)) \
				or point.distance_to(hud._project(rows[0].at)) >= 17:
			_badge(hud, point.clamp(frame.position, frame.end).round(), row)
		var distance := roundi(row.at.distance_to(run.runner.position))
		if alternatives:
			var length := meters if i == 0 else second
			if length > 0.0:
				distance = roundi(length)
		var y := 82 + i * 27
		_badge(hud, Vector2(375, y), row)
		hud.caption(389, y - 5, row.name, 11, row.color, Canvas.LEFT, true)
		var description := "%d м" % distance
		if row.has("detail"):
			description = row.detail + "   " + description
		hud.caption(389, y + 6, description, 10 if Canvas.measure(description, 10) < 80 else 9, Canvas.CHALK)
	if meters > 0.0 and not alternatives:
		hud.caption(367, 77 + rows.size() * 27, "Путь   %d м" % roundi(meters), 10, rows[0].color)
