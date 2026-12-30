extends "res://logic/visor.gd"
const Run = preload("res://logic/dust_run.gd")
const TeamPanel = preload("res://logic/duel_panel.gd")
const Bases = preload("res://logic/team_spawns.gd")
const StatsCanvas = preload("res://logic/arena_canvas.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const HitZones = preload("res://logic/hit_zones.gd")
const Race = preload("res://logic/gun_race.gd")
const PLAN := preload("res://art/dust_ii/overview.png")
const Optic = preload("res://logic/optic.gd")
const RELOAD_WIDTH := 56
const RAMP_STEPS := Ballistics.RAMP_MAX / Ballistics.RAMP_STEP
@onready var session: Run = $"../.."

var network_button: Rect2:
	get:
		return Rect2(107, 137, 266 if session.bot_mode or session.friends else 154, 24)
var bot_button: Rect2:
	get:
		return Rect2() if session.bot_mode or session.friends else Rect2(267, 137, 106, 24)
var settings_button := Rect2(107, 195, 266, 24)
var _dot_color := GOLD
var _hit_shield := 0
var _ammo_hint_id := WeaponHint.NONE
var _reload_aim := false
var teams_button := Rect2(107, 166, 266, 24)

# Cache the values shown on screen. Several physics ticks or network updates
# can happen between frames, but only their final visible state matters.
var _mode := -1
var _connection := Vector4i()
var _bot := false
var _address := ""
var _place := ""
var _vitals := Vector4i()
var _inventory := Vector2i()
var _reload_width := -1
var _ramp := 0
var _hit := Vector3i.ZERO
var _sight := 0
var _hurt := Vector2.ZERO
var _aimed := false
var _threat := Vector2.ZERO
var _threat_time := 0
var _optic := Optic.new()
var _score_left := 0
var _score_right := 0
var _place_in_match := 1
var _opponent := false
var _notice := ""
var _income := Vector2i.ZERO
var _next_point := -1
var _zone_clock := Vector4i.ZERO
var _zone_hint := ""
var _map_tick := -1
var _retry := false
var _tenths := 0
var _record := Vector2i()
var _roster := Vector2i()
var _map_position := Vector3.ZERO
var _map_yaw := 0.0
var _allies := PackedVector2Array()
var _human_allies := PackedVector2Array()

var stats_enabled := false
var _stats: StatsCanvas
var _frames := 0
var _elapsed := 0.0
var _slowest := 0.0
var _readings := PackedStringArray()

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_optic.name = "Optic"
	_optic.hide()
	add_child(_optic)

func sight_color(tint: Color, standard: bool) -> void:
	_dot_color = tint
	_optic.dot_color = Optic.DOT if standard else tint
	reticle_color = CHALK if standard else tint
	_optic.queue_redraw()
	queue_redraw()

func _process(delta: float) -> void:
	if not session.is_node_ready():
		return
	if stats_enabled:
		_tick_stats(delta)
	_sync_state(true)

func _sync_state(request_draw: bool) -> void:
	var connection := Vector4i(int(session.online), int(session.connecting), session.local_slot, session.local_team)
	var dirty := _mode != session.mode or _connection != connection or _bot != session.bot_mode or _address != session.server_address
	_mode = session.mode
	if _mode != Run.Mode.PLAY:
		_optic.hide()
	_connection = connection
	_bot = session.bot_mode
	_address = session.server_address
	match session.mode:
		Run.Mode.PLAY:
			_refresh_field(dirty, request_draw)
		Run.Mode.PAUSE:
			var record := Vector2i(session.kills, session.deaths)
			var roster := Vector2i(session.peers.size(), _bot_count() if session.team_mode else 0)
			if dirty or _record != record or _roster != roster:
				_record = record
				_roster = roster
				if request_draw:
					if session.mobile:
						session.touch.queue_redraw()
					else:
						queue_redraw()
		Run.Mode.MAP:
			var runner := session.runner
			var interval := 7 if session.callouts.targets.storm.closing else 70
			var stamp: int = session.arena._server_tick / interval if session.callouts.targets.royale else -1
			if _track_allies() or dirty or _map_position != runner.position or _map_yaw != runner.yaw or stamp != _map_tick:
				_map_tick = stamp
				_map_position = runner.position
				_map_yaw = runner.yaw
				if request_draw:
					queue_redraw()

func _refresh_field(dirty: bool, request_draw: bool) -> void:
	var p := session.runner
	var place := _location(p.position)
	var vitals := Vector4i(p.hp, p.weapon, p.armor, p.ammo())
	var inventory := Vector2i(p.credits if session.online else 0, int(p.reload_ticks > 0))
	var hint := weapon_hint(p, vitals.w)
	if dirty or _vitals != vitals or _inventory != inventory or _place != place or _ammo_hint_id != hint:
		_ammo_hint_id = hint
		if session.mobile and request_draw:
			session.touch.queue_redraw()
		else:
			dirty = true
		_place = place
		_vitals = vitals
		_inventory = inventory
	# Aim and the incoming-fire arc never invalidate the static touch controls.
	var aimed := p.hp > 0 and p.aim_blend >= 0.55
	var scoped := session.scope_active()
	if _aimed != aimed or _optic.visible != scoped:
		_aimed = aimed
		dirty = true
	var spread := roundi(size.y * 0.5 * p.magnification() / p.HIP_TAN * tan(p.ballistics.deviation())) if scoped else 0
	_optic.sync(scoped, session.scope_range, spread)
	var remaining := session.incoming_ticks if session.show_direction else 0
	var threat := session.threat_direction() if remaining > 0 else Vector2.ZERO
	if _threat != threat or _threat_time != remaining:
		_threat = threat
		_threat_time = remaining
		dirty = true
	# Rebuild the reticle only when the bar advances one pixel or a damage
	# label moves. Mid-reload frames do not invalidate the touch controls.
	var width := -1
	var ramp := 0
	if p.hp > 0 and p.reload_ticks > 0:
		width = roundi(RELOAD_WIDTH * clampf(p.reload_progress(), 0, 1))
	elif p.hp > 0 and p.weapon == Ballistics.RIVET:
		ramp = p.spin / Ballistics.RAMP_STEP
	if _ramp != ramp:
		_ramp = ramp
		dirty = true
	var hit := Vector3i.ZERO
	if p.hp > 0 and session.show_damage and session.hit_time > 0 and session.hit_damage > 0:
		hit = Vector3i(session.hit_zone, session.hit_damage, (session.hit_time + 3) >> 2)
	var restore := session.waiting_for_aim()
	if _hit != hit or _reload_width != width or _hit_shield != session.hit_shield or restore != _reload_aim:
		_reload_aim = restore
		_hit_shield = session.hit_shield
		_hit = hit
		_reload_width = width
		dirty = true
	# Recoil decays asymptotically. Redraw only at the next visible pixel.
	var sight := 0 if p.hp <= 0 else (-1 if p.mark > 0 else _crosshair_radius(p))
	var hurt := Vector2(p.hurt, p.hit_side) if p.hp > 0 and p.hurt > 0.02 else Vector2.ZERO
	if sight != _sight or hurt != _hurt or not session.hands:
		dirty = true
		_sight = sight
		_hurt = hurt
	if session.online:
		var left := session.team_scores[0] if session.team_mode else session.kills
		var right := session.team_scores[1] if session.team_mode else session.rival_kills
		var opponent := session.friends or session.team_mode or session.bot_mode or session.peers.size() == 2
		if session.callouts.targets.royale:
			left = session.arena.room_state.red
			right = session.kills
		elif session.friends and (not session.team_mode or Run.PartyRules.jugger(session.arena.room_state.get("rules", {}))):
			var place_in_match := 1
			if session.race_step:
				place_in_match = session.race_position
				left = session.race_points
			elif not session.arena.room_state.get("objective", {}).get("points", {}).is_empty():
				var points: Dictionary = session.arena.room_state.objective.points
				left = points.get(session.local_slot, 0)
				for value: int in points.values():
					place_in_match += int(value > left)
			else:
				for member: Dictionary in session.peers:
					place_in_match += int(member.kills > left)
			if place_in_match != _place_in_match:
				_place_in_match = place_in_match
				dirty = true
		if _score_left != left or _score_right != right or _opponent != opponent:
			_score_left = left
			_score_right = right
			_opponent = opponent
			dirty = true
		if p.hp <= 0:
			var tenths := roundi(session.respawn * 10.0)
			var record := Vector2i(session.kills, session.deaths)
			if _tenths != tenths or _record != record:
				_tenths = tenths
				_record = record
				dirty = true
	var next_point := _point_seconds()
	var clock := Vector4i.ZERO
	var zone := session.callouts.targets.storm
	if session.callouts.targets.royale and zone.sample(session.arena.room_state.objective, session.arena._server_tick):
		clock = Vector4i(zone.stage, -zone.remaining if zone.closing else zone.remaining,
				zone.damage() if zone.outside(p.position) else 0, p.in_slot(Ballistics.Slot.PRIMARY))
	if _zone_clock != clock:
		_zone_clock = clock
		_zone_hint = zone.notice(p) if clock.x else ""
		dirty = true
	if next_point != _next_point:
		_next_point = next_point
		dirty = true
	var notice := session.note if session.note_time > 0 else ""
	var payment := Vector2i(session.income_reason, session.income_amount) if session.income_ticks > 0 else Vector2i.ZERO
	var retry := not session.online and session.note_time > 110
	if dirty or _notice != notice or _retry != retry or _income != payment:
		_income = payment
		_notice = notice
		_retry = retry
		if request_draw:
			queue_redraw()

func toggle_stats() -> void:
	stats_enabled = not stats_enabled
	if not stats_enabled:
		_stats.hide()
		return
	if not _stats:
		# Diagnostics have their own draw list. Updating FPS does not rebuild
		# the reticle, scoreboard, weapon status or touch controls.
		_stats = StatsCanvas.new()
		_stats.name = "Performance"
		_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stats.draw.connect(_draw_stats)
		_stats.hide()
		_stats.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_sibling(_stats)

func _tick_stats(delta: float) -> void:
	if session.mode != Run.Mode.PLAY or session.runner.hp <= 0:
		_stats.hide()
		return
	var first := not _stats.visible
	if first:
		_frames = 0
		_elapsed = 0.0
		_slowest = 0.0
		_stats.show()
	_frames += 1
	_elapsed += delta
	_slowest = maxf(_slowest, delta)
	if not first and _elapsed < 0.5:
		return
	_stats.position = Vector2(session.touch.hud_origin.x if session.mobile else 10.0, roundf(size.y * 0.5) - 51.0)
	_readings.clear()
	_readings.append("FPS %d   PEAK %.1f MS" % [roundi(_frames / maxf(_elapsed, 0.0001)), _slowest * 1000.0])
	if session.online and not session.bot_mode:
		var net := session.net_stats()
		_readings.append("RTT %.0f   JIT %.1f MS" % [net.rtt_ms, net.jitter_ms])
		_readings.append("GAPS %.1f%%   FIX %.0f CM" % [net.loss_pct, net.correction_cm])
		_readings.append("RX %.1f  TX %.1f KB/S" % [net.down_bps / 1000.0, net.up_bps / 1000.0])
	_frames = 0
	_elapsed = 0.0
	_slowest = 0.0
	_stats.queue_redraw()

func _draw_stats() -> void:
	var width := 0.0
	for line in _readings:
		width = maxf(width, measure(line, 9))
	_stats.draw_rect(Rect2(0, 0, width + 14, 8 + _readings.size() * 11), FIELD)
	for row in _readings.size():
		_stats.caption(7, 9 + row * 11, _readings[row], 9, ORANGE if row == 0 else CHALK)

func _draw() -> void:
	if not session.is_node_ready() or (session.mode == Run.Mode.PLAY and session.spectator.active):
		return
	# A mode change may have already scheduled a draw before _process.
	# Record its new state without scheduling the same work a second time.
	if _mode != session.mode:
		_sync_state(false)
	var runner := session.runner
	if session.mode in [Run.Mode.TITLE, Run.Mode.NETWORK, Run.Mode.ARMORY, Run.Mode.SETTINGS, Run.Mode.HUD_EDIT,
			Run.Mode.FRIENDS, Run.Mode.STANDINGS]:
		return
	if session.mode == Run.Mode.PAUSE:
		if not session.mobile:
			_pause()
		return
	if session.mode == Run.Mode.MAP:
		if session.range_session.active:
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color("14181cf6"))
	elif runner.hp > 0 and session.mode == Run.Mode.PLAY:
		if runner.hurt > 0.02:
			_hurt_edges(runner)
		if _threat_time > 0 and not _threat.is_zero_approx():
			_damage_direction()
	if session.mobile:
		draw_set_transform((size - Vector2(480, 270)) * 0.5)
	if session.mode == Run.Mode.MAP:
		_map(runner)
		return
	if runner.hp > 0:
		if not session.hands:
			_weapon(runner, session.seconds, true)
		if _hit.z > 0 and session.mode == Run.Mode.PLAY:
			_hit_feedback(runner)
		else:
			_crosshair(runner)
		if _reload_width >= 0 and session.mode == Run.Mode.PLAY:
			_reload_bar()
		elif _ramp > 0:
			_spin_gauge()
	elif session.online:
		if session.mobile:
			draw_set_transform(Vector2.ZERO)
		_eliminated()
	if session.mode == Run.Mode.PLAY:
		if session.mobile:
			# The reticle stays centered on tablets. The match status belongs
			# to the top row with the map and health, inside the safe area.
			draw_set_transform(Vector2(roundf((size.x - 480) * 0.5), session.touch.hud_origin.y - 9))
		_match_status()
		if session.mobile and session.race_step and runner.hp > 0 and session.touch.touch_layout.enabled("armory"):
			# The player's layout owns this rectangle, even on a wide display.
			draw_set_transform(session.touch.armory.position + Vector2(0, 3))
			_race_display()
	if not session.mobile and runner.hp > 0:
		_dust_gauges(runner)
		if not session.callouts.mini.available():
			location_readout(Vector2(11, 10), _location(runner.position), false)

func _crosshair(p: Player) -> void:
	if _optic.visible:
		return
	if p.mark > 0.0:
		_hit_marker(HitZones.BODY, CHALK)
		return
	var point := Vector2(240, 135)
	var color := _dot_color if _aimed else reticle_color
	var gap := float(_sight)
	if p.weapon == Ballistics.PIKE:
		# A wide, hollow sight warns against firing early. Even at full
		# sprint the arms must stay clear of the score and the action pad.
		gap = clampf(gap, 14.0, 44.0)
	else:
		draw_circle(point, 1.65, SHADE, true, -1.0, true)
		draw_circle(point, 0.86, color, true, -1.0, true)
	if p.weapon == 2:
		for i in 4:
			var angle := i * PI * 0.5
			draw_arc(point, gap, angle - 0.49, angle + 0.49, 12, SHADE, 2.45, true)
			draw_arc(point, gap, angle - 0.49, angle + 0.49, 12, reticle_color, 1.1, true)
		return
	for i in 4:
		if i % 2 == 1 and _aimed:
			continue
		var dir := Vector2.RIGHT.rotated(i * PI * 0.5)
		var a := point + dir * gap
		var b: Vector2 = a + dir * (5.0 if p.weapon == Ballistics.PIKE else 3.5)
		draw_line(a - dir * 0.55, b + dir * 0.55, SHADE, 2.5, true)
		draw_line(a, b, reticle_color, 1.15, true)

func _spin_gauge() -> void:
	# One segment per acceleration step. Leave the central axis open for
	# the lower crosshair arm as it expands during a running burst.
	var point := Vector2(240, 135)
	for i in RAMP_STEPS:
		var angle := PI / 2 + (RAMP_STEPS / 2.0 - i - 0.5) * 0.205
		angle += 0.155 if angle > PI / 2 else -0.155
		draw_arc(point, 28, angle - 0.092, angle + 0.092, 5, SHADE, 3.4, true)
		var ink := ORANGE if i < _ramp else Color(CHALK, 0.35)
		draw_arc(point, 28, angle - 0.075, angle + 0.075, 5, ink, 1.8, true)

func _reload_bar() -> void:
	var y := 164.0
	cut(Rect2(200, y - 2, 80, 18))
	var label := "Взвод болта" if _ammo_hint_id == WeaponHint.WINDING else "Перезарядка"
	caption(234 if _reload_aim else 240, y + 4.5, label, 9, CHALK, MID, true)
	if _reload_aim:
		# Same crosshair as the aim button. It vanishes when the player
		# cancels the queued aim during reload.
		var at := Vector2(267, y + 5)
		draw_arc(at, 3.1, 0, TAU, 20, ORANGE, 1.1, true)
		for i in 4:
			var axis := Vector2.RIGHT.rotated(i * PI / 2)
			draw_line(at + axis * 2, at + axis * 4.7, ORANGE, 1, true)
	draw_rect(Rect2(212, y + 11, RELOAD_WIDTH, 2), DIVIDER)
	if _reload_width > 0:
		draw_rect(Rect2(212, y + 11, _reload_width, 2), ORANGE)

func _hit_marker(zone: int, color: Color) -> void:
	var c := Vector2(240, 135)
	for sx: int in [-1, 1]:
		for sy: int in [-1, 1]:
			var length := 8
			if (zone == HitZones.HEAD and sy < 0) or (zone == HitZones.LEGS and sy > 0):
				length = 11
			var dir := Vector2(sx, sy)
			draw_line(c + dir * 3.5, c + dir * (length + 0.5), SHADE, 3.1, true)
			draw_line(c + dir * 4, c + dir * length, color, 1.65, true)

func _hit_feedback(p: RunnerType) -> void:
	var zone := _hit.x
	var ink := DANGER if zone == HitZones.HEAD else CHALK
	if _hit_shield:
		ink = BLUE
	if p.mark > 0:
		_hit_marker(zone, ink)
	else:
		_crosshair(p)
	var y := 99 + mini(8, _hit.z)
	var alpha := minf(1, _hit.z * 0.4)
	var part := "Голова" if zone == HitZones.HEAD else ("Ноги" if zone == HitZones.LEGS else "Корпус")
	if _hit_shield:
		part = "Щит пробит" if _hit_shield == 2 else "Щит"
	caption(275, y, str(_hit.y), 19, Color(ink, alpha), MID, true, true)
	caption(275, y + 13, part, 10, Color(CHALK, alpha), MID, true, true)

func _dust_gauges(p: RunnerType) -> void:
	health_readout(Vector2(11, 233), p.hp, p.armor)
	ammo_readout(Vector2(375, 235), p.weapon, p.ammo(), p.reload_ticks > 0, false, p.one_round, _ammo_hint_id)
	if session.shop_enabled():
		credits_readout(Vector2(363, 10), p.credits, session.online, false)

func _point_seconds() -> int:
	# Rotation and match end have different clocks. The second marker is
	# published only for an upcoming move, never for the final countdown.
	if not session.friends or not session.online:
		return -1
	var room := session.arena.room_state
	if not room.has("objective") or Run.PartyRules.scenario(room.rules) != Run.PartyRules.MOVING:
		return -1
	var obj: Dictionary = room.objective
	if obj.get("marks", []).size() < 2 or not obj.get("until", 0):
		return -1
	var remaining: int = obj.until - session.arena._server_tick
	return maxi(0, ceili(float(remaining) / Run.ArenaLink.Wire.HZ))

func _objective_notice(state: Dictionary, note: String) -> String:
	var obj: Dictionary = state.get("objective", {})
	if not _zone_hint.is_empty():
		return _zone_hint
	if obj.get("wounded", 0):
		if session.action.kind == &"objective":
			return "Не отпускайте" if session.action.held else ("Удерживайте кнопку" if session.mobile else "Удерживайте E")
		if obj.wounded & (1 << session.local_slot):
			return "Вы ранены · ждите помощи" if state.players.size() > 1 else "Самопомощь · один раз за матч"
		return "Союзник ранен · подойдите ближе"
	if _next_point >= 0:
		return "Точка 2 через %d с" % _next_point if _next_point else "Смена точки"
	var detail: String = obj.get("detail", "")
	if not detail.is_empty() and (note.is_empty() or (Run.PartyRules.charge(state.rules) and obj.get("stage") in [2, 3, 4])):
		return detail
	return note

# Merge a kill and its payout before selecting the instructions. Otherwise
# the most recent hit would hide the final seconds of a moving point.
func _status_lines() -> PackedStringArray:
	var alive := session.runner.hp > 0
	var note := _notice if alive else ""
	if alive and session.runner.medkit_until:
		note = "Лечение · без стрельбы"
	var reward := ""
	if _income.y > 0 and (alive or _income.x == Ballistics.Income.ASSIST):
		var label := "Убийство"
		match _income.x:
			Ballistics.Income.KILL:
				if not note.is_empty() and note == session.frag_label:
					label = note
					note = ""
			Ballistics.Income.ASSIST: label = "Помощь"
			Ballistics.Income.RESPAWN: label = "На закупку"
		reward = "%s    +%d очк." % [label, _income.y]
	if alive and session.friends:
		var message := _objective_notice(session.arena.room_state, note)
		if message != note and reward.is_empty():
			reward = note
		note = message
	if alive and note.is_empty() and reward.is_empty() and not session.team_mode and not session.bot_mode and session.peers.size() < 2:
		note = "Ждём соперника"
	return PackedStringArray([note, reward])

func _notice_span(y: int) -> Vector2:
	# Feed and command labels reserve this central strip. Respect any
	# controls the player has dragged into it without moving their layout.
	var span := Vector2(136, 344)
	if not session.mobile:
		return span
	var layout = session.touch.touch_layout
	var offset := Vector2(roundf((size.x - 480) * .5), session.touch.hud_origin.y - 9)
	for key: String in layout.points:
		if not layout.enabled(key) or (key == "gear" and not session.equipment.slot.visible):
			continue
		var point: Vector2 = layout.points[key] - offset
		var half: Vector2 = layout.half_size(key) + Vector2.ONE
		if absf(point.y - y) >= half.y + 9 or point.x + half.x <= span.x or point.x - half.x >= span.y:
			continue
		if point.x > (span.x + span.y) * .5:
			span.y = point.x - half.x
		else:
			span.x = point.x + half.x
	return span

func _fit_note(text: String, px: int, width: float) -> String:
	if measure(text, px, true) <= width:
		return text
	# Preserve a numeric payout even when a long nickname has to be cut.
	var start := text.rfind("    +")
	var suffix := text.substr(start) if start >= 0 else ""
	if start >= 0:
		text = text.left(start)
	var low := 0
	var high := text.length()
	while low < high:
		var midpoint := (low + high + 1) >> 1
		if measure(text.left(midpoint) + "…" + suffix, px, true) <= width:
			low = midpoint
		else:
			high = midpoint - 1
	if low:
		return text.left(low) + "…" + suffix
	var amount := suffix.strip_edges()
	return amount if measure(amount, px, true) <= width else amount.get_slice(" ", 0)

func _announce(y: int, text: String, ink := CHALK) -> void:
	var span := _notice_span(y)
	var width := span.y - span.x - 16
	if width < 18:
		return
	var px := 11 if measure(text, 11, true) <= width else 10
	text = _fit_note(text, px, width)
	if text.is_empty():
		return
	var half := measure(text, px, true) * .5 + 8
	var cx := clampf(240, span.x + half, span.y - half)
	cut(Rect2(cx - half, y - 9, 2 * half, 18), FIELD, 3)
	caption(cx, y - .5, text, px, ink, MID, true)

func _match_status() -> void:
	if session.connecting:
		_announce(43, "Подключение к серверу…", ORANGE)
	elif session.online:
		_scoreboard()
		var lines := _status_lines()
		if not lines[0].is_empty():
			_announce(49, lines[0], DANGER if _zone_clock.z > 0 else CHALK)
		if not lines[1].is_empty():
			_announce(49 if lines[0].is_empty() else 69, lines[1], ORANGE)
	elif session.range_session.active:
		# Clear the practice toolbar and omit the free-roam lobby shortcut.
		if session.note_time > 0:
			_announce(55, session.note, ORANGE)
	elif session.note_time > 0:
		_announce(42, session.note, ORANGE)
		if session.note_time > 110:
			_announce(63, "Выбор матча в меню паузы" if session.mobile else "F2   Дуэль         F4   Командный бой")

func side_name() -> String:
	if session.team_mode:
		return Run.TEAM_NAMES[session.local_team]
	return Run.CALLSIGNS[session.local_slot] if session.local_slot in [0, 1] else ""

func _bot_count() -> int:
	var bots := 0
	for state: Dictionary in session.peers:
		if state.bot:
			bots += 1
	return bots

func roster_summary() -> String:
	var bots := _bot_count()
	return "ИГРОКОВ %d   БОТОВ %d" % [session.peers.size() - bots, bots]

func _friends_score() -> void:
	var state := session.arena.room_state
	if state.is_empty():
		return
	var clock := Run.PartyRules.clock(state.seconds) if state.rules.minutes or state.seconds > 0 else "до %d" % state.rules.limit
	if Run.PartyRules.co_op(state.rules) and state.seconds == 0:
		clock = "В бою"
		if state.objective.wounded:
			clock = "%d с" % maxi(0, ceili(float(state.objective.until - session.arena._server_tick) / 70.0))
	cut(Rect2(168, 10, 144, 26), Color(COAL, 0.9))
	if session.race_step and not session.mobile:
		_race_display()
	if state.has("objective") and not state.objective.get("title", "").is_empty():
		caption(240, 18, clock, 11, CHALK, MID, true)
		caption(240, 29, state.objective.title, 9, ORANGE, MID, true)
	elif Run.PartyRules.chamber(state.rules):
		var lives := maxi(0, Run.PartyRules.LIVES - session.deaths)
		caption(240, 18, clock, 11, CHALK, MID, true)
		caption(240, 29, "Жизни %d" % lives, 9, LIGHT if lives > 1 else ORANGE, MID)
	elif state.rules.minutes and state.rules.limit and Run.PartyRules.scenario(state.rules):
		caption(240, 18, clock, 11, CHALK, MID, true)
		caption(240, 29, "до %d" % state.rules.limit, 9, LIGHT, MID)
	else:
		caption(240, 22, clock, 13, CHALK, MID, true)
	if Run.PartyRules.scenario(state.rules) == Run.PartyRules.ROYALE:
		caption(191, 18, "Живы", 9, LIGHT, MID)
		caption(191, 29, "%d/%d" % [state.red, state.rules.size], 11, CHALK, MID, true)
		caption(289, 18, "Фраги", 9, LIGHT, MID)
		caption(289, 29, str(session.kills), 11, CHALK, MID, true)
	elif Run.PartyRules.scenario(state.rules) == Run.PartyRules.MISSION:
		caption(191, 18, "Этап", 9, LIGHT, MID)
		caption(191, 29, "%d/3" % state.red, 11, CHALK, MID, true)
		caption(289, 18, "Попытки", 9, LIGHT, MID)
		caption(289, 29, str(state.yellow), 11, CHALK, MID, true)
	elif session.team_mode and not Run.PartyRules.jugger(state.rules):
		for side in 2:
			var points := _score_left if side == 0 else _score_right
			var x := 202 if side == 0 else 278
			var tint: Color = TeamPanel.TEAM_COLORS[side]
			if points < 1000:
				team_mark(Vector2(182 if side == 0 else 298, 23), side, tint, 0.95)
			caption(x if points < 1000 else (196 if side == 0 else 284), 22, str(points),
					17 if points < 100 else 13, tint, MID, true)
			if side == session.local_team:
				draw_rect(Rect2(x - 9, 33, 18, 2), CHALK)
	else:
		caption(177, 22, "Вы", 10, BLUE, LEFT, true)
		caption(201, 22, str(_score_left), 16 if _score_left < 100 else 12, BLUE, MID, true)
		caption(286, 22, "%d/%d" % [_place_in_match, session.peers.size()], 14, ORANGE, MID, true)

func _race_display() -> void:
	var step := session.race_step
	var total := session.race_points
	var level := Race.tier(total, step)
	var gun: int = Race.ORDER[level]
	var done := mini(step, total - level * step)
	if session.mobile:
		cut(Rect2(0, 0, 88, 26), Color(COAL, 0.9))
		caption(6, 9, "%d/6  %s" % [level + 1, Ballistics.weapon_name(gun)], 10, CHALK, LEFT, true)
		for i in step:
			draw_rect(Rect2(6 + i * (46.0 / step), 19, 46.0 / step - 2, 3), ORANGE if i < done else Color(LIGHT, 0.35))
		if level + 1 < Race.ORDER.size():
			var next: Texture2D = Run.ArmoryPanel.PROFILES[Race.ORDER[level + 1] - 1]
			var width := minf(26, 13 * next.get_width() / float(next.get_height()))
			var height := width * next.get_height() / next.get_width()
			draw_texture_rect(next, Rect2(70 - width * 0.5, 13 - height * 0.5, width, height), false, LIGHT)
		else:
			caption(69, 13, "Финал", 9, ORANGE, MID, true)
		return
	cut(Rect2(318, 10, 149, 26), Color(COAL, 0.9))
	caption(325, 19, "%d из %d   %s" % [level + 1, Race.ORDER.size(), Ballistics.weapon_name(gun)], 11, CHALK, LEFT, true)
	for i in step:
		draw_rect(Rect2(325 + i * (88.0 / step), 29, (88.0 / step) - 2, 3), ORANGE if i < done else Color(LIGHT, 0.35))
	if level + 1 < Race.ORDER.size():
		var icon: Texture2D = Run.ArmoryPanel.PROFILES[Race.ORDER[level + 1] - 1]
		var w := minf(38, 17 * icon.get_width() / float(icon.get_height()))
		var h := w * icon.get_height() / icon.get_width()
		caption(417, 22, "›", 14, ORANGE, MID, true)
		draw_texture_rect(icon, Rect2(441 - w * 0.5, 23 - h * 0.5, w, h), false, LIGHT)
	else:
		caption(439, 22, "Финал", 10, ORANGE, MID, true)

func _scoreboard() -> void:
	if session.friends:
		_friends_score()
		return
	var teams := session.team_mode
	var high := maxi(_score_left, _score_right)
	var px := 20 if high < 1000 else (16 if high < 10000 else (12 if high < 1000000 else 10))
	var wide := high >= 1000000 or (not teams and high >= 100000)
	var width := 72.0 if high >= 100 else 58.0
	for side in 2:
		var mine := side == (session.local_team if teams else session.local_slot)
		var present := mine or _opponent
		var tint: Color = TeamPanel.TEAM_COLORS[side] if teams else (BLUE if side == 0 else ORANGE)
		var points := (session.team_scores[side] if teams else (session.kills if mine else session.rival_kills))
		var dir := -1.0 if side == 0 else 1.0
		var center := 240.0 + dir * (width + 1.0) * 0.5
		cut(Rect2(center - width * 0.5, 11, width, 24), Color(COAL, 0.84))
		var emblem := center + dir * (width * 0.5 - (14 if teams else 17))
		if not wide:
			if teams:
				team_mark(Vector2(emblem, 23), side, tint)
			else:
				var who := "Вы" if mine else ("Бот" if session.bot_mode else "Враг")
				caption(emblem, 23, who if present else "…", 10, tint if present else LIGHT, MID, true)
		var score_x := center if wide else center - dir * 9.0
		caption(score_x, 23, str(points) if present else "–", px, tint if wide else CHALK, MID, true)
		if mine:
			var p := Vector2(center, 35)
			draw_colored_polygon(PackedVector2Array([p + Vector2(-4, 0), p + Vector2(4, 0), p + Vector2(0, 3.5)]), tint)

func _hurt_edges(p: Player) -> void:
	# Draw all the way to the edges on wider phones too.
	for i in 12:
		var opacity := (1.0 - i / 12.0) * p.hurt * 0.56
		draw_rect(Rect2(Vector2.ZERO, size).grow(-i * 3.0), Color(CORAL, opacity), false, 3.0)

func _damage_direction() -> void:
	var center := size * 0.5
	var angle := _threat.angle()
	var alpha := minf(1.0, _threat_time / 24.0)
	var r := 48.0 + 5.0 * minf(1.0, _threat_time / 52.0)
	var hue := Color(CORAL, alpha)
	for side: int in [-1, 1]:
		var a := angle + side * 0.035
		var b := angle + side * 0.35
		draw_arc(center, r, a, b, 12, Color(DARK, alpha * 0.78), 4.5, true)
		draw_arc(center, r, a, b, 12, hue, 2.5, true)
	var tip := center + _threat * (r + 6.0)
	var edge := center + _threat * (r - 1.0)
	var half := _threat.orthogonal() * 4.5
	draw_colored_polygon(PackedVector2Array([tip, edge - half, edge + half]), hue)

func _eliminated() -> void:
	if session.last_duel.active:
		var mid := size.x * 0.5
		var ink := ORANGE if session.last_duel.shot else CHALK
		draw_circle(size * 0.5, 1.8 if session.last_duel.shot else 1.0, ink)
		var y := size.y - 30.0
		draw_rect(Rect2(mid - 143, y - 16, 286, 34), Color(COAL, 0.90))
		caption(mid, y - 7, "Повтор  ·  Вид соперника  ·  " + session.review.name, 12, CHALK, MID, true)
		var skip := "Коснись экрана" if session.mobile else "Пробел"
		caption(mid, y + 8, skip + " — пропустить", 11, ORANGE, MID)
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("140e0f6f"))
	var x := roundf(size.x * 0.5)
	var y := roundf(size.y * 0.5)
	var report := session.review
	var balance := report.budget(session)
	var life_time := ("%.1f" % session.respawn).replace(".", ",")
	var title := "Огонь своих" if report.friendly else "Вы погибли"
	var detail := report.details() if report.confirmed else session.defeat_detail
	var has_details := not detail.is_empty()
	var box := Rect2(x - 109, y - 51, 218, 130 if balance >= 0 else 114)
	draw_rect(box, Color(COAL, 0.96))
	caption(x, y - 35, title, 17, CHALK, MID, true)
	if report.confirmed:
		caption(x, y - 17, report.name, 13, BLUE if report.friendly else LIGHT, MID, true)
	if has_details:
		caption(x, y - 1, detail, 11, CHALK, MID)
	var damage := report.damage()
	caption(x, y + 15, damage, 10 if measure(damage, 11) > 205 else 11, LIGHT, MID)
	draw_line(Vector2(x - 99, y + 25), Vector2(x + 99, y + 25), DIVIDER)
	caption(x, y + 37, "Возрождение через %s с" % life_time, 13, ORANGE, MID, true)
	caption(x, y + 53, "Убийства   %d         Смерти   %d" % [session.kills, session.deaths], 10, LIGHT, MID)
	if balance >= 0:
		caption(x, y + 67, "После возрождения   %d очк." % balance, 12, CHALK, MID, true)

func _pause() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_rect(Rect2(90, 13, 300, 244), Color("15191cfa"))
	var live := session.online and not session.bot_mode
	var match_title := "Свободная игра"
	var summary := session.layout.title()
	var join := "F2    Дуэль"
	if session.online:
		var team: String = Run.TEAM_LABELS[session.local_team].capitalize() if session.team_mode else ("С ботом" if session.bot_mode else "Дуэль")
		if session.friends and not session.team_mode:
			team = "Каждый за себя"
		summary = "%s        Убийства   %d        Смерти   %d" % [team, session.kills, session.deaths]
		match_title = "Бой продолжается" if live else "Пауза"
		join = "L    Покинуть матч"
	elif session.connecting:
		match_title = "Подключение к серверу"
		join = "L    Отменить вход"
	if live and session.team_mode:
		caption(240, 26, match_title, 15, CHALK, MID, true)
		caption(240, 43, summary, 11, ORANGE, MID)
		caption(240, 57, roster_summary().capitalize(), 10, LIGHT, MID)
	else:
		caption(240, 33, match_title, 19, CHALK, MID, true)
		caption(240, 53, summary, 11, ORANGE if live else LIGHT, MID)
	var left := [["WASD", "Движение"], ["Shift", "Бег"], ["C", "Присесть"], ["Пробел", "Прыжок"]]
	var right := [["ЛКМ", "Огонь"], ["ПКМ", "Прицел"], ["R", "Перезарядка"], ["B", "Магазин"]]
	if not session.shop_enabled():
		right[3] = ["Tab", "Таблица"]
	for col in 2:
		var rows := left if col == 0 else right
		var x := 130 + col * 135
		for i in rows.size():
			keycap(x, 73 + i * 16, rows[i][0])
			caption(x + 24, 73 + i * 16, rows[i][1], 11)
	panel_button(network_button, join, false, false, 12)
	if not session.bot_mode and not session.friends:
		panel_button(bot_button, "F3    С ботом", false, false, 12)
	if session.friends:
		panel_button(teams_button, "Tab    Таблица матча", false, false, 12)
	else:
		panel_button(teams_button, "F4    Командный бой    %d на %d" % [TeamPanel.Wire.TEAM_SIZE, TeamPanel.Wire.TEAM_SIZE], false, false, 12)
	panel_button(settings_button, "F1    Настройки", false, false, 12)
	caption(240, 237, "Esc   Продолжить           Q   Главное меню", 11, LIGHT, MID)

func _location(p: Vector3) -> String:
	if session.range_session.active:
		return "Рубеж 01"
	if session.layout.arena != Run.Layout.FULL:
		return session.layout.zone(p)
	# The bridge to A spans the lower passage through CT spawn.
	if p.z < -46.0:
		if p.x < -32.0:
			return "B SITE"
		if p.x < -14.0:
			return "B DOORS"
		if p.x < 32.0 and p.y < -1.0:
			return "CT SPAWN"
		if p.x >= 17.0:
			return "A SITE" if p.z < -57.0 else "A RAMP"
		if p.x > 0.0:
			return "SHORT A"
		return "MID DOORS"
	if p.x < -17.0 and p.z < -15.0:
		return "LOWER TUNNEL" if p.y < 0.0 else "UPPER TUNNEL"
	if p.z > 15.0 or (p.x < -16.0 and p.z > 6.0):
		return "T SPAWN"
	if p.x < -21.0:
		return "OUTSIDE B"
	if p.x > 27.0 and p.z > -13.0:
		return "PIT"
	if p.x > 20.0 or (p.x >= 12.0 and p.z <= -21.0):
		return "LONG A"
	if p.x >= 11.0 and p.z <= -4.0:
		return "LONG DOORS"
	if p.z < -36.0 and p.x < -7.0:
		return "MID DOORS"
	if p.z < -14.0 and p.x >= -6.5:
		return "SHORT A"
	if p.z > -7.0 and p.x >= 0.0:
		return "OUTSIDE LONG"
	return "MID"

func _project(p: Vector3) -> Vector2:
	if session.layout.overview:
		return Vector2(128, 26) + Vector2(224, 220) * session.layout.map_uv(p)
	# tools/dust_survey.gd bakes the floor plan at 3x the HUD resolution.
	return Vector2(256, 195) + Vector2(p.x, p.z) * 1.8

func _site(p: Vector3, code: String) -> void:
	var center := _project(p).round()
	draw_rect(Rect2(center - Vector2(6, 7), Vector2(13, 15)), DARK)
	draw_rect(Rect2(center - Vector2(5, 6), Vector2(11, 13)), GOLD)
	caption(center.x, center.y, code, 11, COAL, MID, true)

func _ally_points() -> PackedVector2Array:
	_track_allies()
	return _allies

func _track_allies() -> bool:
	var count := 0
	var humans := 0
	var changed := false
	if session.team_mode:
		for state: Dictionary in session.peers:
			if not session.callouts.mini.ally(state) or state.hp <= 0:
				continue
			var point := _project(state.position).round()
			if count == _allies.size():
				_allies.append(point)
				changed = true
			elif _allies[count] != point:
				_allies[count] = point
				changed = true
			count += 1
			if not state.bot:
				if humans == _human_allies.size():
					_human_allies.append(point)
					changed = true
				elif _human_allies[humans] != point:
					_human_allies[humans] = point
					changed = true
				humans += 1
	if count != _allies.size():
		_allies.resize(count)
		changed = true
	if humans != _human_allies.size():
		_human_allies.resize(humans)
		changed = true
	return changed

func _base_markers() -> void:
	# Keep base labels off the exact spawn so the player arrow stays clear.
	for team in 2:
		var spawn_at := Bases.feet(team, 0)
		if session.layout.arena:
			spawn_at = session.layout.feet(team * (session.layout.team_spawn_count() >> 1))
		var point := _project(spawn_at).round()
		var color: Color = TeamPanel.TEAM_COLORS[team]
		draw_arc(point, 11, 0, TAU, 28, DARK, 3)
		draw_arc(point, 11, 0, TAU, 28, color, 1)
		var marker := point + Vector2(22 if team == 0 else -23, 0)
		draw_rect(Rect2(marker - Vector2(9, 6), Vector2(18, 12)), DARK)
		caption(marker.x, marker.y, "T" if team == 0 else "CT", 10, color, MID, true)

func _team_map() -> void:
	if session.layout.arena != Run.Layout.SPILLWAY:
		_base_markers()
	for point in _ally_points():
		draw_circle(point, 2.3, DARK)
		draw_circle(point, 1.4, TeamPanel.TEAM_COLORS[session.local_team])
	# Draw friends last so thirty clustered allies cannot bury a real player.
	for point in _human_allies:
		draw_circle(point, 4.1, DARK)
		draw_circle(point, 3.1, TeamPanel.TEAM_COLORS[session.local_team])
		diamond(roundi(point.x), roundi(point.y), 2, Color.WHITE)

func _map(p: Player) -> void:
	var overview := session.layout.overview
	draw_texture_rect(overview if overview else PLAN, Rect2(128, 26, 224, 220), false)
	if overview and not session.callouts.targets.sites:
		var sites := session.layout.sites()
		for code in sites:
			_site(sites[code], code)
	elif not session.callouts.targets.sites and not session.callouts.targets.royale:
		_site(Vector3(28.8, 2.4, -60.4), "A")
		_site(Vector3(-40, 0, -67.2), "B")
	if session.team_mode:
		_team_map()
	elif not session.online:
		var start := _project(session.spawn.position)
		diamond(roundi(start.x), roundi(start.y), 4, CHALK)
	session.callouts.draw_map(self)
	var pos := _project(p.position)
	var look := Vector2.from_angle(p.yaw)
	var side := look.orthogonal()
	draw_circle(pos, 7.0, COAL)
	for span: float in [9.0, 7.0]:
		var tip := pos + look * span
		var rear := pos - look * span * 0.6
		var half := side * span * 0.65
		draw_colored_polygon(PackedVector2Array([tip, rear - half, pos - look, rear + half]),
			COAL if span > 7.0 else CHALK)
	caption(16, 22, session.layout.title(), 15 if overview else 19, CHALK, LEFT, true)
	caption(16, 42, area_name(_location(p.position)), 12, ORANGE)
	if session.layout.arena == Run.Layout.SPILLWAY:
		caption(16, 78, "Отряд", 15, CHALK, LEFT, true)
		draw_circle(Vector2(24, 161), 4.3, TeamPanel.TEAM_COLORS[0])
		diamond(24, 161, 2, CHALK)
		caption(42, 161, "Напарник", 11)
		if session.arena.room_state.get("objective", {}).get("stage") == 2:
			caption(16, 97, "Точка сохранена", 11, BLUE)
	elif session.team_mode:
		var team := session.local_team
		var color: Color = TeamPanel.TEAM_COLORS[team]
		caption(16, 78, Run.TEAM_LABELS[team].capitalize(), 15, color, LEFT, true)
		for i in 2:
			var y := 100 + i * 18
			team_mark(Vector2(24, y), i, TeamPanel.TEAM_COLORS[i], 0.86)
			caption(42, y, "База T" if i == 0 else "База CT", 11)
		draw_circle(Vector2(24, 162), 2.3, color)
		draw_circle(Vector2(24, 181), 4.3, color)
		diamond(24, 181, 2, CHALK)
		caption(42, 162, "Союзный бот", 11)
		caption(42, 181, "Напарник", 11)
	elif not session.online:
		diamond(24, 117, 4, CHALK)
		caption(42, 117, "Старт", 11)
	draw_colored_polygon(PackedVector2Array([Vector2(30, 141), Vector2(18, 136), Vector2(21, 141), Vector2(18, 146)]), CHALK)
	caption(42, 141, "Вы", 11)
	var live := session.online and not session.bot_mode
	caption(464, 21, "Бой продолжается" if live else "Пауза", 11, ORANGE if live else LIGHT, RIGHT)
	caption(464, 253, "Коснитесь экрана, чтобы закрыть" if session.mobile else ("G   Закрыть карту" if session.friends else "Tab   Закрыть карту"), 11, LIGHT, RIGHT)
