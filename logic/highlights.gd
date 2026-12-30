extends "res://logic/arena_canvas.gd"
## Match-only presentation. Score, money, rank and objective UI stay in their
## own lanes; no combat controls are moved or intercepted here.
const Mode = preload("res://logic/first_person.gd").Mode
const History = preload("res://logic/frag_history.gd")
const Rules = preload("res://logic/party_rules.gd")
const Armory = preload("res://logic/armory_panel.gd")
const Sides = preload("res://logic/duel_panel.gd")
const Wire = History.Wire
const LIMIT := 3
const ROW := 17
const AWARD_TICKS := int(Wire.HZ * 2)
const ROW_TICKS := int(Wire.HZ * 4)
var _run
var personal := preload("res://logic/personal_log.gd").new()
var _history := History.new()
var _evening := preload("res://logic/evening.gd").new()
var _replay := preload("res://logic/skirmish.gd").new()
var _rows: Array[Dictionary] = []
var _awards := PackedStringArray()
var _until := 0
var _boxes: Array[Rect2] = []
var _badge := Rect2()

func _ready() -> void:
	name = "Highlights"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	hide()
	set_process(false)

func bind(run) -> void:
	_run = run
	personal.open(personal.FILE if not run.automated and DisplayServer.get_name() != "headless" else "")
	run.party.board.moments.collection.bind(personal)
	run.settings.collection.bind(personal)
	run.arena.room_updated.connect(personal.update)
	run.equipment.slot.visibility_changed.connect(queue_redraw)
	run.party.board.moments.evening = _evening
	run.party.board.moments.replay = _replay
	run.arena.room_updated.connect(record_replay)
	run.arena.snapshot.connect(_sample)
	run.arena.volley.connect(_shot.unbind(1))
	run.arena.room_updated.connect(_evening.update)
	run.arena.elimination.connect(_frag)

func set_awards(enabled: bool) -> void:
	if not enabled:
		_awards.clear()
		queue_redraw()

func record_replay(state: Dictionary, enabled := -1) -> void:
	if enabled < 0:
		enabled = _run.options.values.replay
	if enabled:
		_replay.update(state)
		_run.last_duel.room_update(state)
	else:
		_replay.reset()
		_run.last_duel.stop()

func _sample(states: Array) -> void:
	if not _run.options.values.replay:
		return
	if _run.friends:
		_replay.sample(states)
	elif _run.online:
		_replay.sample_quick(states)

func reset() -> void:
	_run.last_duel.stop()
	if not _run.friends or _run.arena.room_state.get("phase") != Rules.RESULTS:
		_replay.reset()
	if not _run.friends:
		personal.leave()
		_evening.clear()
	_history.reset()
	_rows.clear()
	_awards.clear()
	_until = 0
	_boxes.clear()
	_badge = Rect2()
	sync()

func sync() -> void:
	var present := not _rows.is_empty() or not _awards.is_empty()
	set_process(present)
	visible = present and _run.online and _run.mode == Mode.PLAY
	if visible:
		queue_redraw()

func _player(slot: int) -> Dictionary:
	if slot == -1:
		return {"id": -1, "name": "", "team": -1}
	var team := Wire.side(slot) if _run.team_mode else -1
	if _run.friends:
		var row := Rules.by_slot(_run.arena.room_state, slot)
		if not row.is_empty():
			return {"id": row.id, "name": row.name, "team": row.get("team", team)}
	var bot: bool = _run.bot_mode and slot != _run.local_slot
	for peer: Dictionary in _run.peers:
		if peer.slot == slot:
			bot = bot or peer.get("bot", false)
			break
	var nick := ("Бот" if bot else "Игрок") + " %02d" % (slot + 1)
	if not _run.team_mode and not _run.friends and slot < _run.CALLSIGNS.size():
		nick = "Бот" if bot else _run.CALLSIGNS[slot]
	return {"id": 0 if bot else slot + 1, "name": nick, "team": team}

func _shot(slot: int, origin: Vector3, ends: PackedVector3Array, weapon: int) -> void:
	if _run.options.values.replay:
		_replay.shot(_run.arena._server_tick, slot, origin, ends, weapon)

func _frag(tick: int, victim: int, attacker: int, weapon: int, zone: int) -> void:
	if not _run.online or _run.local_slot < 0:
		return
	var killer := _player(attacker)
	var event := _history.record(tick, victim, attacker, weapon, zone, killer.id)
	if event.is_empty():
		return
	# Capture names before the next room update can recycle a slot.
	if attacker == -1 and Wire.own_blast(weapon):
		killer.name = "Сам"
	event.killer = killer
	event.down = _player(victim)
	event.mine = _run.local_slot in [attacker, victim]
	_run.review.confirm(event, _run.local_slot, _player)
	if victim == _run.local_slot:
		_run.hud.queue_redraw()
	if _run.friends:
		_evening.record(event)
		_replay.record(event, _run.layout, _run.local_slot)
		if victim == _run.local_slot and not _run.review.friendly and _run.options.values.replay \
				and Rules.charge(_run.arena.room_state.get("rules", {})):
			_run.last_duel.after_round(_replay.last_duel(event, victim, _run.life), _run.arena.room_state)
	elif victim == _run.local_slot and not _run.review.friendly and _run.options.values.replay:
		_run.last_duel.prepare(_replay.last_duel(event, victim, _run.life))
	event.expires = _run.ticks + ROW_TICKS
	if attacker == _run.local_slot and _run.options.values.awards:
		var awards := History.awards(event)
		if not awards.is_empty():
			_awards = awards
			_until = _run.ticks + AWARD_TICKS
	elif victim == _run.local_slot:
		_awards.clear()
	_rows.push_front(event)
	if _rows.size() > LIMIT:
		_rows.pop_back()
	sync()

func _process(_delta: float) -> void:
	var changed := false
	while not _rows.is_empty() and _rows.back().expires <= _run.ticks:
		_rows.pop_back()
		changed = true
	if not _awards.is_empty() and _until <= _run.ticks:
		_awards.clear()
		changed = true
	if changed:
		sync()

func _blocked(box: Rect2) -> bool:
	if not _run.mobile:
		return false
	var controls = _run.touch.touch_layout
	for key: String in controls.points:
		if key == "gear" and not _run.equipment.slot.visible:
			continue
		if controls.enabled(key) and controls._over_box(key, controls.points[key], box):
			return true
	return false

# Preserve the central 220 logical pixels for the clock, objectives, awards
# paid in credits and reload gauge. Prefer the right edge, then the left.
func _lane(area: Rect2, right: bool, rows: int, maximum := 217.0) -> Rect2:
	var cx := size.x * 0.5
	var w := floorf(minf(maximum, area.end.x - cx - 110 if right else cx - 110 - area.position.x))
	if w < 91:
		return Rect2()
	var x := area.end.x - w if right else area.position.x
	var rect := Rect2(x, area.position.y + 42, w, rows * ROW - 1)
	while rect.end.y <= area.get_center().y + ROW:
		if not _blocked(rect) and not _over_feed(rect):
			return rect
		rect.position.y += 3
	return Rect2()

func _award_lane(area: Rect2) -> Rect2:
	var width := 91.0
	for title in _awards:
		width = maxf(width, ceilf(measure(title, 11, true)) + 15)
	for right in [false, true]:
		var lane := _lane(area, right, _awards.size(), width)
		if lane.has_area():
			return lane
	# Both thumbs may occupy the remaining side. Keep the streak below
	# the reload bar, without displacing kill confirmations or controls.
	var box := Rect2(roundf((size.x - width) * .5), ceilf(size.y * .5) + 52, width, _awards.size() * ROW - 1)
	if area.encloses(box) and not _blocked(box) and not _over_feed(box):
		return box
	return Rect2()

func _over_feed(box: Rect2) -> bool:
	for row in _boxes:
		if row.intersects(box.grow(2)):
			return true
	return false

func _layout() -> void:
	_boxes.clear()
	_badge = Rect2()
	var area := Rect2(Vector2.ZERO, size)
	if _run.mobile:
		area = _run.touch.touch_layout.safe
	area = area.grow(-8)
	for count in range(_rows.size(), 0, -1):
		var lane := _lane(area, true, count)
		if not lane.has_area():
			lane = _lane(area, false, count)
		if lane.has_area():
			for i in count:
				_boxes.append(Rect2(lane.position + Vector2.DOWN * ROW * i, Vector2(lane.size.x, ROW - 1)))
			break
	if not _awards.is_empty():
		_badge = _award_lane(area)

func _fit(nick: String, space: float, px: int) -> String:
	if measure(nick, px, true) <= space:
		return nick
	while not nick.is_empty() and measure(nick + "…", px, true) > space:
		nick = nick.left(-1)
	return nick + "…"

func _color(person: Dictionary) -> Color:
	return Sides.TEAM_COLORS[person.team] if person.team >= 0 else CHALK

func _row(row: Dictionary, box: Rect2) -> void:
	var y := box.get_center().y
	var px := 11 if box.size.x >= 142 else 10
	var head: bool = row.zone == History.Zones.HEAD
	var weapon: int = row.weapon
	var gap := 31 if weapon else 9
	var space := box.size.x - gap - 12 - (12 if head else 0)
	var killer: String = row.killer.name if weapon else ("Свои" if row.get("friendly") else "Падение")
	var victim: String = row.down.name
	var half := space * 0.5
	# A short nickname frees room for the longer one.
	killer = _fit(killer, space - minf(measure(victim, px, true), half), px)
	victim = _fit(victim, space - measure(killer, px, true), px)
	var spare := floorf(space - measure(killer, px, true) - measure(victim, px, true))
	box.size.x -= spare
	if box.position.x > size.x * 0.5:
		box.position.x += spare
	var x := box.position.x + 6
	draw_rect(box, Color("10151aed") if row.mine else Color("10151acb"))
	if row.mine:
		draw_rect(Rect2(box.position, Vector2(2, box.size.y)), ORANGE)
	caption(x, y, killer, px, _color(row.killer) if weapon else LIGHT, LEFT, true)
	x += measure(killer, px, true)
	if weapon > Wire.Ballistics.WEAPON_COUNT:
		preload("res://logic/gear_icons.gd").icon(self, weapon, Vector2(x + gap * 0.5, y), ORANGE, 0.58)
	elif weapon:
		var icon: Texture2D = Armory.PROFILES[weapon - 1]
		var span := icon.get_size() * minf(25.0 / icon.get_width(), 12.0 / icon.get_height())
		draw_texture_rect(icon, Rect2(Vector2(x + gap * 0.5, y) - span * 0.5, span), false)
	else:
		caption(x + gap * 0.5, y, "·", 11, LIGHT, MID, true)
	if head:
		var p := Vector2(x + gap + 3, y - 1)
		draw_arc(p, 3.4, 0, TAU, 15, ORANGE, 1.15, true)
		draw_circle(p, 1, ORANGE, true, -1, true)
		draw_line(p + Vector2(-3, 5), p + Vector2(3, 5), ORANGE, 1.6, true)
	caption(box.end.x - 6, y, victim, px, _color(row.down), RIGHT, true)

func _draw() -> void:
	_layout()
	for i in _boxes.size():
		_row(_rows[i], _boxes[i])
	if _badge.has_area():
		var ink := Color("171b20eb")
		var bar := _badge
		draw_rect(bar, ink)
		draw_rect(Rect2(bar.position, Vector2(2, bar.size.y)), ORANGE)
		for i in _awards.size():
			var px := 11 if measure(_awards[i], 11, true) + 11 <= bar.size.x else 10
			caption(bar.position.x + 7, bar.position.y + ROW * i + 8, _awards[i], px, ORANGE if i == 0 else CHALK, LEFT, true)
