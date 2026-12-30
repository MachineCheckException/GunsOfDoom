extends "res://logic/arena_canvas.gd"
## A north-up, fixed-scale crop of the arena plan. Repaint this layer alone,
## so looking around never invalidates the static touch controls or reticle.
const Mode = preload("res://logic/first_person.gd").Mode
const Marks = preload("res://logic/signal_marks.gd")
const Rules = Marks.Rules
const PLAN := preload("res://art/dust_ii/overview.png")
const PANEL := Vector2(133, 31)
const WINDOW := Vector2(50, 29)
const SCALE := 1.8
const RATE := 1.0 / 20
const BOT := 6
const ALLY := 7
const GOAL := 8
const WOUND := 9
const FLAG := 10
const CHARGE := 12
const SITE := 13
const CASE := 15
const AID := Color("78f3b8")
var _run
var _signals
var _elapsed := 0.0
var frame := {}

func _ready() -> void:
	name = "MiniMap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	set_process(false)

func bind(run, signals) -> void:
	_run = run
	_signals = signals
	sync()

func sync() -> void:
	_elapsed = 0.0
	set_process(_run.mode == Mode.PLAY and not _run.range_session.active)
	update_plan()

func available() -> bool:
	return _run.mode == Mode.PLAY and not _run.range_session.active and not _run.spectator.active \
			and _run.runner.hp > 0 and (not _run.mobile or _run.touch.touch_layout.enabled("map"))

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= RATE or visible != available():
		_elapsed = fmod(_elapsed, RATE)
		update_plan()

func update_plan() -> void:
	if not available():
		frame.clear()
		hide()
		return
	var current := _sample()
	if visible and frame == current:
		return
	frame = current
	show()
	queue_redraw()

func ally(peer: Dictionary) -> bool:
	if peer.get("team", -1) != _run.local_team or peer.slot == _run.local_slot or not peer.has("position"):
		return false
	if _run.friends:
		var status: Dictionary = _run.arena.room_state.get("objective", {})
		if status.get("sides", false):
			if _run.local_slot < 0:
				return false
			var bitset: int = status.get("yellow", 0)
			return ((bitset >> peer.slot) & 1) == _run.local_team and ((bitset >> _run.local_slot) & 1) == _run.local_team
	return true

func wounded() -> PackedVector3Array:
	var result := PackedVector3Array()
	if not _run.online or not _run.friends or _run.local_team < 0:
		return result
	var room: Dictionary = _run.arena.room_state
	var mask: int = room.get("objective", {}).get("wounded", 0)
	if mask and room.get("phase") == Rules.LIVE:
		for peer: Dictionary in _run.peers:
			if mask & (1 << peer.slot) and ally(peer):
				result.append(peer.position)
	return result

func _pin(pins: PackedVector3Array, here: Vector3, point: Vector3, kind: int, edge := true) -> void:
	var pixel := Vector2(point.x - here.x, point.z - here.z) * SCALE
	var ratio := pixel.abs() / (WINDOW * 0.5 - Vector2.ONE * (5 if kind >= CHARGE else 4))
	if ratio.x > 1.0 or ratio.y > 1.0:
		if not edge:
			return
		pixel /= maxf(ratio.x, ratio.y)
	pins.append(Vector3(roundf(pixel.x), roundf(pixel.y), kind))

func _sample() -> Dictionary:
	var origin: Vector2 = _run.touch.map.position if _run.mobile else Vector2(11, 8)
	var here: Vector3 = _run.runner.position
	var center := Vector3(roundf(here.x * SCALE) / SCALE, 0, roundf(here.z * SCALE) / SCALE)
	var delta := Vector3(WINDOW.x, 0, WINDOW.y) / (2 * SCALE)
	var first: Vector2 = _run.layout.map_uv(center - delta)
	var last: Vector2 = _run.layout.map_uv(center + delta)
	var plan: Texture2D = _run.layout.overview if _run.layout.overview else PLAN
	var crop := Rect2(first * plan.get_size(), (last - first) * plan.get_size())
	var title: String = _run.hud.area_name(_run.hud._location(here))
	var hint := "Карта" if _run.mobile else ("G   Карта" if _run.friends else "Tab   Карта")
	var ink := LIGHT
	var pins := PackedVector3Array()
	var rings := PackedVector3Array()
	if _run.online and _run.local_team >= 0:
		for peer: Dictionary in _run.peers:
			if ally(peer) and peer.hp > 0:
				_pin(pins, center, peer.position, BOT if peer.get("bot", false) else ALLY, false)
	var goals: PackedVector3Array = _signals.objectives()
	if not _signals.targets.rows.is_empty():
		var primary: Dictionary = _signals.targets.rows[0]
		for i in range(_signals.targets.rows.size() - 1, -1, -1):
			var row: Dictionary = _signals.targets.rows[i]
			var kind := GOAL if row.color == ORANGE else Marks.Kind.COVER
			if row.get("case_tag", false):
				kind = CASE
			elif row.get("charge", false):
				kind = CHARGE
			elif row.has("site"):
				kind = SITE + row.site
			elif row.has("side"):
				kind = FLAG + row.side
			_pin(pins, center, row.at, kind)
		hint = "%s   %d м" % [primary.name, roundi(here.distance_to(primary.at))]
		if _signals._scenario in [Rules.MISSION, Rules.ESCAPE] and measure(hint, 9) > 72:
			hint = primary.name
		ink = primary.color
		if _signals.targets.royale:
			var storm = _signals.targets.storm
			if storm.sample(_run.arena.room_state.objective, _run.arena._server_tick):
				rings = storm.circles(center, SCALE)
				if storm.outside(here):
					hint = "За зоной"
					ink = DANGER
	elif not goals.is_empty():
		for point in goals:
			_pin(pins, center, point, Marks.Kind.ENEMY if _signals._scenario == Rules.HUNT else GOAL)
		var label := "Лидер" if _signals._scenario == Rules.HUNT else ("Стрелок" if _signals._scenario == Rules.RELAY else "Цель")
		hint = "%s   %d м" % [label, roundi(here.distance_to(goals[0]))]
		ink = DANGER if _signals._scenario == Rules.HUNT else ORANGE
	if not _signals.messages.rows.is_empty():
		var channel := Marks.channel(_run)
		for index in range(_signals.messages.rows.size() - 1, -1, -1):
			var row: Dictionary = _signals.messages.rows[index]
			if row.team == channel and row.expires > _run.ticks:
				_pin(pins, center, row.at, row.kind)
				hint = "%s   %d м" % [Marks.TITLES[row.kind], roundi(here.distance_to(row.at))]
				ink = Marks.COLORS[row.kind]
	var nearest := INF
	for point in wounded():
		_pin(pins, center, point, WOUND)
		nearest = minf(nearest, here.distance_to(point))
	if is_finite(nearest):
		hint = "Ранен   %d м" % roundi(nearest)
		ink = AID
	return {"origin": origin, "title": title, "hint": hint, "ink": ink, "pins": pins,
			"rings": rings,
			"plan": plan, "crop": crop, "yaw": roundf(_run.runner.yaw * 32) / 32.0}

static func cross_mark(canvas: Control, at: Vector2, width: float) -> void:
	for extra: float in [1.0, 0.0]:
		var color := COAL if extra else AID
		var extent := Vector2(width, width * 0.34) + Vector2.ONE * extra
		canvas.draw_rect(Rect2(at - extent, extent * 2), color)
		canvas.draw_rect(Rect2(at - Vector2(extent.y, extent.x), Vector2(extent.y, extent.x) * 2), color)

func draw_wounds(hud) -> void:
	var points := wounded()
	if points.is_empty():
		return
	for point in points:
		cross_mark(hud, hud._project(point).round(), 5)
	cross_mark(hud, Vector2(24, 204), 5)
	hud.caption(42, 204, "Ранен", 11, AID)

func _pin_shape(point: Vector2, kind: int) -> void:
	if kind == WOUND:
		cross_mark(self, point, 3)
	elif kind == CASE:
		draw_rect(Rect2(point - Vector2(5, 4), Vector2(10, 8)), COAL)
		draw_rect(Rect2(point - Vector2(4, 2), Vector2(8, 5)), ORANGE)
		draw_rect(Rect2(point - Vector2(2, 3), Vector2(4, 1)), ORANGE)
		for x in [-2, 2]:
			draw_rect(Rect2(point + Vector2(x, -2), Vector2(1, 5)), COAL)
	elif kind >= SITE:
		draw_rect(Rect2(point - Vector2(4, 4), Vector2(9, 9)), COAL)
		caption(point.x, point.y, "A" if kind == SITE else "B", 9, ORANGE if kind == SITE else BLUE, MID, true)
	elif kind == CHARGE:
		draw_rect(Rect2(point - Vector2(5, 4), Vector2(10, 8)), COAL)
		draw_rect(Rect2(point - Vector2(4, 2), Vector2(8, 5)), DANGER)
		draw_rect(Rect2(point - Vector2(2, 3), Vector2(4, 1)), DANGER)
		for x in [-2, 0, 2]:
			draw_rect(Rect2(point + Vector2(x, -1), Vector2(1, 3)), COAL)
	elif kind in [BOT, ALLY]:
		draw_circle(point, 2.0, COAL)
		draw_circle(point, 1.1 if kind == BOT else 1.65, BLUE)
	elif kind >= FLAG:
		var color: Color = _signals.targets.SIDES[kind - FLAG]
		draw_rect(Rect2(point - Vector2(3, 3), Vector2(7, 6)), COAL)
		draw_rect(Rect2(point - Vector2(2, 2), Vector2(5, 4)), color)
	else:
		var color: Color = ORANGE if kind == GOAL else Marks.COLORS[kind]
		diamond(roundi(point.x), roundi(point.y), 4, COAL)
		diamond(roundi(point.x), roundi(point.y), 3, color)

func _line(at: Vector2, label: String, px: int, ink: Color, bold := false) -> void:
	while px > 9 and measure(label, px, bold) > 72:
		px -= 1
	if measure(label, px, bold) > 72:
		while not label.is_empty() and measure(label + "…", px, bold) > 72:
			label = label.left(-1)
		label += "…"
	caption(at.x, at.y, label, px, ink, LEFT, bold)

func _draw() -> void:
	if frame.is_empty():
		return
	var at: Vector2 = frame.origin
	var rect := Rect2(at + Vector2.ONE, WINDOW)
	draw_rect(Rect2(at, PANEL), Color(COAL, 0.91))
	draw_rect(rect, DARK)
	var crop: Rect2 = frame.crop
	var visible_crop := crop.intersection(Rect2(Vector2.ZERO, frame.plan.get_size()))
	if visible_crop.has_area():
		var factor := rect.size / crop.size
		var p := rect.position + (visible_crop.position - crop.position) * factor
		draw_texture_rect_region(frame.plan, Rect2(p, visible_crop.size * factor), visible_crop)
	var center := rect.get_center().round()
	if not frame.rings.is_empty():
		preload("res://logic/royale_map.gd").draw(self, rect, center, frame.rings)
	for pin: Vector3 in frame.pins:
		_pin_shape(center + Vector2(pin.x, pin.y), int(pin.z))
	var direction := Vector2.from_angle(frame.yaw)
	for width: float in [6.0, 4.5]:
		var tail := center - direction * width * 0.75
		var flank := direction.orthogonal() * width * 0.7
		draw_colored_polygon(PackedVector2Array([center + direction * width, tail + flank, center - direction, tail - flank]),
				COAL if width > 5 else CHALK)
	_line(at + Vector2(55, 10), frame.title, 11, CHALK, true)
	_line(at + Vector2(55, 22), frame.hint, 10, frame.ink)
