extends "res://logic/arena_canvas.gd"
## Only the server's objective snapshot can reveal a hostile position.
## Ordinary markers, relay roles and base labels never read enemy movement.
signal requested(kind: int)
const Mode = preload("res://logic/first_person.gd").Mode
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/objective_wire.gd")
const Marks = preload("res://logic/signal_marks.gd")
const LABELS := 3
const MAP_FRAME := Rect2(128, 26, 224, 220)
var messages := Marks.new()
var picker := preload("res://logic/signal_picker.gd").new()
var mini := preload("res://logic/mini_map.gd").new()
var targets := preload("res://logic/objective_targets.gd").new()
var _boxes: Array[Rect2] = []
var _last_tick := -1
var _run
var _scenario := -1
var _marks := PackedVector3Array()
var _relay := -1
var _until := 0

func _ready() -> void:
	name = "TeamSignals"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	set_process(false)

func bind(run) -> void:
	_run = run
	get_parent().add_child(mini)
	mini.bind(run, self)
	get_parent().add_child(picker)
	picker.bind(run)
	picker.selected.connect(_send)

func handle(event: InputEvent) -> bool:
	return picker.handle(event)

func _send(kind: int) -> void:
	var team := Marks.channel(_run)
	if team == Marks.OFF or kind < Marks.Kind.HERE or kind > Marks.Kind.HELP:
		return
	if team != Marks.SOLO:
		requested.emit(kind)
		return
	# Solo practice stays entirely local. In a match the server alone
	# resolves the ray, named site, visibility and authoritative position.
	var point: Vector3 = _run.runner.position
	if kind in [Marks.Kind.HERE, Marks.Kind.A, Marks.Kind.B]:
		var eye: Vector3 = _run.runner.eye()
		var end: Vector3 = eye - _run.runner.camera.global_basis.z * 90
		point = _run.trace(eye, end).get("position", end)
		if not _run.range_session.active and kind in [Marks.Kind.A, Marks.Kind.B]:
			var code := "A" if kind == Marks.Kind.A else "B"
			var site := Vector3(28.8, 2.4, -60.4) if code == "A" else Vector3(-40, 0, -67.2)
			point = _run.layout.sites().get(code, site)
	messages.put(-1, Marks.SOLO, kind, point, "Вы", _run.ticks)
	_refresh()

func reset() -> void:
	picker.cancel()
	targets.clear()
	messages.rows.clear()
	_boxes.clear()
	hide()
	_scenario = -1
	_relay = -1
	_until = 0
	set_process(false)
	_marks.clear()
	if _run.mode == Mode.MAP:
		_run.hud.queue_redraw()

func sync() -> void:
	var room: Dictionary = _run.arena.room_state
	_marks.clear()
	_relay = -1
	_until = 0
	_scenario = -1
	if _run.friends and room.get("phase") == Rules.LIVE:
		var status: Dictionary = room.get("objective", {})
		_scenario = Rules.scenario(room.get("rules", {}))
		if _scenario == Rules.RELAY:
			if _run.local_team in [0, 1]:
				_relay = status.get("star" if _run.local_team == 0 else "carrier", -1)
		elif _scenario != Rules.HUNT or status.get("star", -1) >= 0:
			if _scenario == Rules.HUNT:
				_until = status.get("until", 0)
			# Survival publishes patients first, followed by entry gates.
			# Render only friendly patients with the dedicated medical cross.
			var patients: int = status.get("wounded", 0) if _scenario == Rules.SURVIVAL else 0
			for mark: Vector3 in status.get("marks", []):
				if patients:
					patients &= patients - 1
					continue
				if mark.is_finite() and mark.length() <= 250.0:
					_marks.append(mark)
				if _scenario == Rules.HUNT or _marks.size() == Wire.SPOTS:
					break
	targets.sync(_scenario, _marks, room.get("objective", {}), _run)
	picker.sync()
	messages.prune(Marks.channel(_run), _run.ticks)
	mini.sync()
	_refresh()
	if _run.mode == Mode.MAP:
		_run.hud.queue_redraw()

func receive(slot: int, team: int, kind: int, at: Vector3) -> bool:
	if not messages.receive(_run, slot, team, kind, at):
		return false
	_refresh()
	if _run.mode == Mode.MAP:
		_run.hud.queue_redraw()
	return true

func _refresh() -> void:
	var active := not messages.rows.is_empty() or not targets.rows.is_empty()
	set_process(active or (_until > 0 and not _marks.is_empty()))
	visible = active and _run.mode == Mode.PLAY and _run.runner.hp > 0 and not _run.spectator.active
	if visible:
		queue_redraw()

func _process(_delta: float) -> void:
	var changed := false
	if _until and _run.arena._server_tick >= _until:
		_marks.clear()
		_until = 0
		changed = true
	if (not messages.rows.is_empty() or not targets.rows.is_empty()) and _last_tick != _run.ticks:
		_last_tick = _run.ticks
		if not messages.rows.is_empty():
			changed = messages.prune(Marks.channel(_run), _run.ticks) or changed
		_refresh()
	elif changed:
		_refresh()
	if changed and _run.mode == Mode.MAP:
		_run.hud.queue_redraw()

func objectives() -> PackedVector3Array:
	# Tactical sites and dropped charges are filtered in objective_targets.
	# Never fall back to raw marks between rounds or for hidden drops.
	if targets.sites or _scenario == Rules.ROYALE or not _run.online or not _run.friends \
			or (_until and _run.arena._server_tick >= _until):
		return PackedVector3Array()
	if _scenario != Rules.RELAY:
		return _marks
	# Both role ids are public, but only a living ally may be highlighted.
	if _relay >= 0 and _run.local_team in [0, 1]:
		for peer: Dictionary in _run.peers:
			if peer.slot == _relay and peer.team == _run.local_team and peer.hp > 0:
				return PackedVector3Array([_run.runner.position if _relay == _run.local_slot else peer.position])
	return PackedVector3Array()

func _target(hud, center: Vector2, number: int) -> void:
	if _scenario == Rules.RELAY:
		hud.draw_arc(center, 10.0, 0, TAU, 28, COAL, 4)
		hud.draw_arc(center, 10.0, 0, TAU, 28, BLUE, 2)
		return
	hud.draw_circle(center, 9.0, COAL)
	if _scenario == Rules.HUNT:
		hud.draw_arc(center, 5, 0, TAU, 18, DANGER, 1.6)
		for axis in [Vector2.RIGHT, Vector2.UP, Vector2.LEFT, Vector2.DOWN]:
			hud.draw_line(center + axis * 3, center + axis * 8, DANGER, 1.6)
	else:
		hud.draw_arc(center, 7, 0, TAU, 24, ORANGE, 1.5)
		hud.caption(center.x, center.y, str(number), 10, CHALK, MID, true)

func draw_map(hud) -> void:
	var marks := objectives()
	if not messages.rows.is_empty() and Marks.channel(_run) != Marks.OFF:
		_map_signals(hud, maxi(marks.size(), targets.rows.size() + 1 if not targets.rows.is_empty() else 0))
	if not targets.rows.is_empty():
		targets.draw_map(hud, _run)
	elif not marks.is_empty():
		_map_objectives(hud, marks)
	mini.draw_wounds(hud)

func _map_objectives(hud, marks: PackedVector3Array) -> void:
	var title := "Цели"
	var subtitle := ""
	if _scenario == Rules.HUNT:
		title = "Лидер"
		subtitle = "Последняя засечка"
	elif _scenario == Rules.RELAY:
		title = "Эстафета"
		subtitle = "Вы стреляете" if _relay == _run.local_slot else "Ваш стрелок"
	hud.caption(367, 57, title, 13, CHALK, LEFT, true)
	if not subtitle.is_empty():
		hud.caption(367, 72, subtitle, 10, LIGHT)
	var frame := MAP_FRAME.grow(-4)
	for i in marks.size():
		var point: Vector2 = hud._project(marks[i])
		var distance := roundi(marks[i].distance_to(_run.runner.position))
		var y := (81 if subtitle.is_empty() else 96) + i * 22
		_target(hud, point.clamp(frame.position, frame.end).round(), i + 1)
		_target(hud, Vector2(377, y), i + 1)
		hud.caption(395, y, "%d м" % distance, 12, CHALK)

func _map_icon(hud, point: Vector2, kind: int) -> void:
	hud.draw_circle(point, 7, COAL)
	hud.draw_circle(point, 6, Marks.COLORS[kind])
	if kind == Marks.Kind.COVER:
		hud.shield_shape(point, 4, COAL)
	else:
		hud.caption(point.x, point.y, Marks.ICONS[kind], 11, COAL, MID, true)

func _map_signals(hud, goals: int) -> void:
	var frame := MAP_FRAME.grow(-4)
	var team := Marks.channel(_run)
	for index in range(messages.rows.size() - 1, -1, -1):
		var row := messages.rows[index]
		if row.team != team:
			continue
		var point: Vector2 = hud._project(row.at)
		_map_icon(hud, point.clamp(frame.position, frame.end).round(), row.kind)
	# Keep every active pin on the plan. Reserve the right margin first for
	# objectives, then show the latest messages with their original authors.
	var y := 72 if goals == 0 else maxi(136, 86 + goals * 22)
	if goals == 0:
		hud.caption(367, 50, "Мои метки" if team == Marks.SOLO else "Команда", 13, CHALK, LEFT, true)
	for row in messages.rows:
		if row.team != team:
			continue
		if y > 229:
			break
		_map_icon(hud, Vector2(374, y), row.kind)
		hud.caption(385, y - 5, Marks.TITLES[row.kind], 11, Marks.COLORS[row.kind], LEFT, true)
		hud.caption(385, y + 6, _fit(row.author, 79), 10, CHALK, LEFT, true)
		y += 28

func _fit(nick: String, width: float) -> String:
	if measure(nick, 10, true) <= width:
		return nick
	while not nick.is_empty() and measure(nick + "…", 10, true) > width:
		nick = nick.left(-1)
	return nick + "…"

func _free(box: Rect2) -> bool:
	var center := size * 0.5
	var top: float = _run.touch.hud_origin.y - 9 if _run.mobile else 0
	if box.intersects(Rect2(center - Vector2(43, 41), Vector2(86, 90))) \
			or box.intersects(Rect2(center.x - 104, 0, 208, 83 + top)):
		return false
	if _run.action.visible and box.intersects(_run.action.button):
		return false
	var feed = _run.highlights
	if feed.visible:
		if box.intersects(feed._badge):
			return false
		for note: Rect2 in feed._boxes:
			if box.intersects(note):
				return false
	if _run.mobile:
		var layout = _run.touch.touch_layout
		for key: String in layout.points:
			if key == "gear" and not _run.equipment.slot.visible:
				continue
			if layout.enabled(key) and layout._over_box(key, layout.points[key], box):
				return false
	for used in _boxes:
		if box.intersects(used.grow(2)):
			return false
	return true

func _place(point: Vector2, area: Rect2, span := Vector2(104, 27)) -> Rect2:
	var limit := area.end - span
	if limit.x < area.position.x or limit.y < area.position.y:
		return Rect2()
	var start := (point - Vector2(span.x * 0.5, span.y + 6)).round().clamp(area.position, limit)
	var left := point.x < size.x * 0.5
	var near := area.position.x if left else limit.x
	var far := limit.x if left else area.position.x
	var offset_x := minf(52, absf(near - far) / 2.0) * (1 if left else -1)
	var step := 21 if span.y < 21 else 32
	var beside := clampf(size.x * 0.5 + (-44 - span.x if left else 44), area.position.x, limit.x)
	var other := clampf(size.x * 0.5 + (44 if left else -44 - span.x), area.position.x, limit.x)
	for x: float in [start.x, beside, near, near + offset_x, other, far, far - offset_x]:
		for offset in [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6]:
			var box := Rect2(Vector2(x, clampf(start.y + step * offset, area.position.y, limit.y)), span)
			if _free(box):
				return box
	return Rect2()

func _label(row: Dictionary, area: Rect2, camera: Camera3D) -> void:
	var local := camera.to_local(row.at)
	var point := size * 0.5
	if local.z < -0.02:
		point = camera.unproject_position(row.at)
	else:
		point.x = size.x * (-1.0 if local.x < 0 else 2.0)
	var box := _place(point, area)
	if not box.has_area():
		return
	_boxes.append(box)
	var ink: Color = Marks.COLORS[row.kind]
	var distance := "%d м" % roundi(_run.runner.position.distance_to(row.at))
	var origin := box.position
	cut(box, Color("10151ade"), 4)
	var center := origin + Vector2(11, 13)
	var direction := (point - box.get_center()).normalized()
	if direction.is_zero_approx():
		direction = Vector2.UP
	var cross := direction.orthogonal() * 5
	draw_colored_polygon(PackedVector2Array([center + direction * 7, center - direction * 4 + cross,
			center - direction, center - direction * 4 - cross]), ink)
	var space := box.size.x - 29 - measure(distance, 10)
	caption(origin.x + 21, origin.y + 7, _fit(row.author, space), 10, CHALK, LEFT, true)
	caption(box.end.x - 5, origin.y + 7, distance, 10, LIGHT, RIGHT)
	caption(origin.x + 21, origin.y + 19, Marks.TITLES[row.kind], 11, ink, LEFT, true)
	if area.has_point(point) and _free(Rect2(point - Vector2(3, 3), Vector2(6, 6))):
		draw_circle(point, 3.5, COAL)
		draw_circle(point, 2.3, ink)

func _draw() -> void:
	_boxes.clear()
	var area := Rect2(Vector2.ZERO, size)
	if _run.mobile:
		area = _run.touch.touch_layout.safe
	area = area.grow_individual(-8, -45, -8, -45)
	targets.draw_field(self, area)
	if messages.rows.is_empty():
		return
	var team := Marks.channel(_run)
	for row in messages.rows:
		if row.team == team and row.expires > _run.ticks:
			_label(row, area, _run.runner.camera)
			if _boxes.size() >= LABELS + mini(2, targets.rows.size()):
				break
