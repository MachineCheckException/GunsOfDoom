extends "res://logic/visor.gd"
const Run = preload("res://logic/dust_run.gd")
const TeamPanel = preload("res://logic/duel_panel.gd")
const Bases = preload("res://logic/team_spawns.gd")
const PixelCanvas = preload("res://logic/pixel_canvas.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const HitZones = preload("res://logic/hit_zones.gd")
const PLAN := preload("res://art/dust_ii/overview.png")
const Optic = preload("res://logic/optic.gd")
const RELOAD_WIDTH := 56
@onready var session: Run = $"../.."

var network_button: Rect2:
	get:
		return Rect2(107, 137, 266 if session.bot_mode else 154, 24)
var bot_button: Rect2:
	get:
		return Rect2() if session.bot_mode else Rect2(267, 137, 106, 24)
var settings_button := Rect2(107, 195, 266, 24)
var _dot_color := GOLD
var _hit_shield := 0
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
var _hit := Vector3i.ZERO
var _sight := 0
var _hurt := Vector2.ZERO
var _aimed := false
var _threat := Vector2.ZERO
var _threat_time := 0
var _optic := Optic.new()
var _score_left := 0
var _score_right := 0
var _opponent := false
var _notice := ""
var _retry := false
var _tenths := 0
var _record := Vector2i()
var _roster := Vector2i()
var _map_position := Vector3.ZERO
var _map_yaw := 0.0
var _allies := PackedVector2Array()
var _human_allies := PackedVector2Array()

var stats_enabled := false
var _stats: PixelCanvas
var _frames := 0
var _elapsed := 0.0
var _slowest := 0.0
var _readings := PackedStringArray()

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_optic.name = "Optic"
	_optic.hide()
	add_child(_optic)

func sight_color(tint: Color, standard: bool) -> void:
	_dot_color = tint
	_optic.dot_color = Optic.DOT if standard else tint
	reticle_color = PAPER if standard else tint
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
			if _track_allies() or dirty or _map_position != runner.position or _map_yaw != runner.yaw:
				_map_position = runner.position
				_map_yaw = runner.yaw
				if request_draw:
					queue_redraw()

func _refresh_field(dirty: bool, request_draw: bool) -> void:
	var p := session.runner
	var place := _location(p.position)
	var vitals := Vector4i(p.hp, p.weapon, p.armor, p.ammo())
	var inventory := Vector2i(p.credits if session.online else 0, int(p.reload_ticks > 0))
	if dirty or _vitals != vitals or _inventory != inventory or _place != place:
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
	if p.hp > 0 and p.reload_ticks > 0:
		width = roundi(RELOAD_WIDTH * clampf(p.reload_progress(), 0, 1))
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
		var opponent := session.team_mode or session.bot_mode or session.peers.size() == 2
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
	var notice := session.note if session.note_time > 0 else ""
	var retry := not session.online and session.note_time > 110
	if dirty or _notice != notice or _retry != retry:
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
		_stats = PixelCanvas.new()
		_stats.name = "Performance"
		_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stats.draw.connect(_draw_stats)
		_stats.hide()
		_stats.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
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
	var chars := 0
	for line in _readings:
		chars = maxi(chars, line.length())
	_stats.bar(0, 0, chars * 6 + 12, 8 + _readings.size() * 11, Color(DARK, 0.88))
	for row in _readings.size():
		_stats.label(6, 6 + row * 11, _readings[row], AQUA if row == 0 else PAPER)

func _draw() -> void:
	if not session.is_node_ready():
		return
	# A mode change may have already scheduled a draw before _process.
	# Record its new state without scheduling the same work a second time.
	if _mode != session.mode:
		_sync_state(false)
	var runner := session.runner
	if session.mode in [Run.Mode.TITLE, Run.Mode.NETWORK, Run.Mode.ARMORY, Run.Mode.SETTINGS, Run.Mode.HUD_EDIT]:
		return
	if session.mode == Run.Mode.PAUSE:
		if not session.mobile:
			_pause()
		return
	if session.mode == Run.Mode.MAP:
		draw_rect(Rect2(Vector2.ZERO, size), Color("08141df4"))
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
	if session.mobile:
		return
	_dust_gauges(runner)
	var place := _location(runner.position)
	bar(10, 10, 76 + place.length() * 6, 17, Color(DARK, 0.84))
	bar(10, 10, 2, 17, AQUA)
	label(18, 15, "DUST II", PAPER)
	label(66, 15, "/ " + place, AQUA)

func _crosshair(p: Player) -> void:
	if _optic.visible:
		return
	if not _aimed:
		super._crosshair(p)
		return
	# Leave the front post visible. Align the dot to the camera's optical
	# axis even on phones whose logical canvas width is an odd number.
	var point := Vector2(240, 135)
	draw_circle(point, 1.8, DARK, true, -1.0, true)
	draw_circle(point, 0.92, _dot_color, true, -1.0, true)
	var gap := maxf(5.5, _sight) if p.weapon == 2 else maxf(4.0, _sight - 1.0)
	for side: int in [-1, 1]:
		var inner := point + Vector2(gap * side, 0)
		var outer := inner + Vector2(side * 3, 0)
		draw_line(inner, outer, DARK, 2.1, true)
		draw_line(inner, outer, PAPER, 0.87, true)

func _reload_bar() -> void:
	# Keep the gauge clear of the lower reticle arm during a running burst.
	var y := maxi(159, 141 + _sight)
	var half := 54 if _reload_aim else 37
	bar(240 - half, y, half * 2, 20, Color(DARK, 0.88))
	centered(240, y + 4, "ЗАРЯДКА > ПРИЦЕЛ" if _reload_aim else "ПЕРЕЗАРЯДКА", AQUA)
	bar(212, y + 15, RELOAD_WIDTH, 2, Color("40505a"))
	if _reload_width > 0:
		bar(212, y + 15, _reload_width, 2, AQUA)

func _hit_feedback(p: RunnerType) -> void:
	var zone := _hit.x
	var color := CORAL if zone == HitZones.HEAD else (AQUA if zone == HitZones.LEGS else PAPER)
	if p.mark > 0:
		bar(239, 134, 3, 3, DARK)
		bar(240, 135, 1, 1, color)
		for side: int in [-1, 1]:
			for vertical in [-1, 1]:
				# Emphasize the upper or lower arms of the X as well as color.
				var length := 9
				if zone == HitZones.HEAD:
					length = 13 if vertical < 0 else 8
				elif zone == HitZones.LEGS:
					length = 7 if vertical < 0 else 11
				var diagonal := Vector2(side, vertical)
				var start := Vector2(240, 135) + diagonal * 5
				var end := Vector2(240, 135) + diagonal * length
				draw_line(start, end, DARK, 4)
				draw_line(start, end, color, 2)
	else:
		_crosshair(p)
	var text := str(_hit.y)
	var box_w := maxi(46 if _hit_shield else 42, text.length() * 12 + 6)
	var y := 92 + mini(8, _hit.z)
	var alpha := minf(1, _hit.z * 0.4)
	bar(258, y, box_w, 28, Color(DARK, 0.86 * alpha))
	var x := 258 + (box_w >> 1)
	var part := "ГОЛОВА" if zone == HitZones.HEAD else ("НОГИ" if zone == HitZones.LEGS else "ТЕЛО")
	if _hit_shield:
		part = "ПРОБИТ" if _hit_shield == 2 else "ЩИТ"
		color = AQUA
	centered(x, y + 3, part, Color(color, alpha))
	centered(x, y + 12, text, Color(PAPER, alpha), 2)

func _dust_gauges(p: RunnerType) -> void:
	var health := CORAL if p.hp <= 30 else AQUA
	slant(10, 111, 225, 10, 101, 259, DARK)
	bar(10, 225, 2, 35, health)
	bar(19, 236, 13, 5, health)
	bar(23, 232, 5, 13, health)
	label(39, 231, str(p.hp), PAPER, 2)
	if p.armor > 0:
		label(78, 237, "+%d" % p.armor, AQUA)
	for i in 10:
		bar(18 + i * 8, 250, 7, 4, health if i * 10 < p.hp else Color("33404a"))
	var ammo := p.ammo()
	var accent := AQUA if p.reload_ticks > 0 else (CORAL if ammo <= 5 else GOLD)
	slant(357, 469, 225, 347, 469, 259, DARK)
	bar(468, 225, 2, 35, accent)
	label(365, 232, Ballistics.weapon_name(p.weapon), accent)
	label(365, 246, "R ЗАРЯД.", MUTED)
	label(416, 236, "%02d" % ammo, PAPER, 2)
	label(442, 242, "/%d" % Ballistics.MAG_SIZE, MUTED)
	if p.hp > 0 and session.mode == Run.Mode.PLAY:
		bar(321, 10, 149, 17, Color(DARK, 0.9))
		bar(324, 12, 13, 13, AQUA)
		label(328, 15, "B", DARK)
		label(342, 15, "МАГАЗИН", PAPER)
		var balance := "%d ОЧК." % p.credits if session.online else "ТРЕНИРОВКА"
		label(465 - (balance.length() * 6 - 1), 15, balance, GOLD if session.online else MUTED)

func _match_status() -> void:
	if session.connecting:
		banner(45, "ПОДКЛЮЧЕНИЕ К СЕРВЕРУ", GOLD)
	elif session.online:
		_scoreboard()
		if session.runner.hp > 0:
			if session.note_time > 0:
				banner(45, session.note, PAPER)
			elif not session.team_mode and not session.bot_mode and session.peers.size() < 2:
				banner(45, "1 / 2   ОЖИДАНИЕ СОПЕРНИКА", GOLD)
	elif session.note_time > 0:
		banner(45, session.note, GOLD)
		if session.note_time > 110:
			banner(64, "ПАУЗА  /  ВЫБОР МАТЧА" if session.mobile else "F2  ДУЭЛЬ    F4  КОМАНДЫ " + TeamPanel.TEAM_FORMAT, PAPER)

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

func _scoreboard() -> void:
	var teams := session.team_mode
	var top_score := maxi(session.team_scores[0], session.team_scores[1]) if teams else maxi(session.kills, session.rival_kills)
	for side in 2:
		var mine := side == (session.local_team if teams else session.local_slot)
		var present := mine or teams or session.bot_mode or session.peers.size() == 2
		var tint := AQUA if side == 0 else GOLD
		var points := session.kills if mine else session.rival_kills
		var title: String = Run.CALLSIGNS[side]
		if teams:
			tint = TeamPanel.TEAM_COLORS[side]
			points = session.team_scores[side]
			title = Run.TEAM_NAMES[side]
		var x := 170 + side * 71
		var name_x := 191 + side * 97
		var score_x := 223 + side * 34
		bar(x, 9, 69, 26, Color(DARK, 0.90))
		bar(x, 9, 69, 2, tint if present else MUTED)
		var opponent := "БОТ" if session.bot_mode else ("ВРАГ" if present else "---")
		var role := "ВЫ" if mine else opponent
		var count := str(points) if present else "-"
		if top_score > 9999:
			# A 32-bit team score can fill ten glyphs. Give it its own line.
			centered(x + 34, 14, title + " " + role, tint if present else MUTED)
			centered(x + 34, 24, count, PAPER if present else MUTED)
			continue
		centered(name_x, 14, title, tint if present else MUTED)
		centered(name_x, 24, role, PAPER if mine or session.bot_mode else MUTED)
		centered(score_x, 16 if count.length() < 3 else 20, count, PAPER if present else MUTED, 2 if count.length() < 3 else 1)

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
	draw_rect(Rect2(Vector2.ZERO, size), Color("150f1ab0"))
	var x := roundi(size.x * 0.5)
	var y := roundi(size.y * 0.5)
	var recap := not session.defeat_detail.is_empty()
	bar(x - 110, y - 41, 220, 99 if recap else 82, Color(DARK, 0.93))
	bar(x - 110, y - 41, 220, 2, CORAL)
	centered(x, y - 27, "ВЫ ПОГИБЛИ", PAPER, 2)
	centered(x, y - 2, "ВОЗРОЖДЕНИЕ ЧЕРЕЗ %.1f С" % session.respawn, AQUA)
	centered(x, y + 18, "УБИЙСТВ %d    /    СМЕРТЕЙ %d" % [session.kills, session.deaths], MUTED)
	if recap:
		centered(x, y + 36, session.defeat_detail, GOLD)

func _pause() -> void:
	bar(0, 0, 480, 270, Color(DARK, 0.66))
	bar(90, 13, 300, 244, DARK)
	bar(90, 13, 300, 2, GOLD)
	centered(240, 25, "DUST II", PAPER, 3)
	var match_button := "F2  /  ДУЭЛЬ 1 НА 1"
	var details := "ТРЕНИРОВКА"
	if session.online:
		details = "%s   /   УБИЙСТВ %d   СМЕРТЕЙ %d" % [Run.TEAM_LABELS[session.local_team] if session.team_mode else side_name(), session.kills, session.deaths]
		match_button = "L  /  ПОКИНУТЬ МАТЧ"
	elif session.connecting:
		details = "ПОДКЛЮЧЕНИЕ К СЕРВЕРУ"
		match_button = "L  /  ОТМЕНИТЬ ВХОД"
	centered(240, 56, details, TeamPanel.TEAM_COLORS[session.local_team] if session.team_mode else AQUA)
	label(115, 72, "WASD ХОДЬБА  SHIFT БЕГ      ПРОБЕЛ ПРЫЖОК", MUTED)
	label(115, 84, "ЛКМ  ОГОНЬ   R  ПЕРЕЗАРЯДКА C  ПРИСЕСТЬ", MUTED)
	label(115, 96, "1-5  ОРУЖИЕ  ПКМ   ПРИЦЕЛ   B  МАГАЗИН", MUTED)
	label(115, 108, "TAB  КАРТА   Q     СМЕНА    M  ЗВУК", MUTED)
	if session.bot_mode:
		centered(240, 123, "БОЙ С БОТОМ  /  ПАУЗА", GOLD)
	elif session.team_mode and session.online:
		centered(240, 123, "БОЙ " + TeamPanel.TEAM_FORMAT + "  /  " + roster_summary(), GOLD)
	elif session.online:
		centered(240, 123, "БОЙ ПРОДОЛЖАЕТСЯ", GOLD)
	elif not session.connecting:
		label(115, 120, "R    ВОЗРОДИТЬСЯ ВО ВРЕМЯ ПАУЗЫ", MUTED)
	draw_rect(network_button, Color("203440"))
	centered(int(network_button.get_center().x), 146, match_button, PAPER)
	if not session.bot_mode:
		draw_rect(bot_button, GOLD)
		centered(int(bot_button.get_center().x), 146, "F3  /  С БОТОМ", DARK)
	draw_rect(teams_button, Color("203440"))
	bar(107, 166, 4, 24, TeamPanel.TEAM_COLORS[0])
	bar(369, 166, 4, 24, TeamPanel.TEAM_COLORS[1])
	centered(240, 175, "F4  /  КОМАНДНЫЙ БОЙ " + TeamPanel.TEAM_FORMAT, PAPER)
	draw_rect(settings_button, Color("23484f"))
	centered(240, 204, "F1  /  НАСТРОЙКИ", AQUA)
	centered(240, 233, "ESC  ПРОДОЛЖИТЬ     /     Q  ГЛАВНОЕ МЕНЮ", MUTED)

func _location(p: Vector3) -> String:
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
	# tools/dust_survey.gd bakes the floor plan at 3x the HUD resolution.
	return Vector2(256, 195) + Vector2(p.x, p.z) * 1.8

func _site(p: Vector3, code: String) -> void:
	var center := _project(p).round()
	draw_rect(Rect2(center - Vector2(6, 7), Vector2(13, 15)), DARK)
	draw_rect(Rect2(center - Vector2(5, 6), Vector2(11, 13)), GOLD)
	centered(int(center.x), int(center.y) - 3, code, DARK)

func _ally_points() -> PackedVector2Array:
	_track_allies()
	return _allies

func _track_allies() -> bool:
	var count := 0
	var humans := 0
	var changed := false
	if session.team_mode:
		for state: Dictionary in session.peers:
			if state.team != session.local_team or state.slot == session.local_slot or state.hp <= 0:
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

func _team_map() -> void:
	# Keep base labels off the exact spawn so the player arrow stays clear.
	for team in 2:
		var point := _project(Bases.feet(team, 0)).round()
		var color: Color = TeamPanel.TEAM_COLORS[team]
		draw_arc(point, 11, 0, TAU, 28, DARK, 3)
		draw_arc(point, 11, 0, TAU, 28, color, 1)
		var marker := point + Vector2(22 if team == 0 else -23, 0)
		draw_rect(Rect2(marker - Vector2(9, 6), Vector2(18, 12)), DARK)
		centered(int(marker.x), int(marker.y) - 3, "T" if team == 0 else "CT", color)
	for point in _ally_points():
		draw_circle(point, 2.3, DARK)
		draw_circle(point, 1.4, TeamPanel.TEAM_COLORS[session.local_team])
	# Draw friends last so thirty clustered allies cannot bury a real player.
	for point in _human_allies:
		draw_circle(point, 4.1, DARK)
		draw_circle(point, 3.1, TeamPanel.TEAM_COLORS[session.local_team])
		diamond(roundi(point.x), roundi(point.y), 2, Color.WHITE)

func _map(p: Player) -> void:
	bar(0, 0, 480, 270, Color("08141df4"))
	for i in 30:
		bar(i * 16, 0, 1, 270, Color("13252e"))
	for i in 17:
		bar(0, i * 16, 480, 1, Color("13252e"))
	draw_texture_rect(PLAN, Rect2(128, 26, 224, 220), false)
	_site(Vector3(28.8, 2.4, -60.4), "A")
	_site(Vector3(-40, 0, -67.2), "B")
	if session.team_mode:
		_team_map()
	elif not session.online:
		var start := _project(session.spawn.position)
		diamond(roundi(start.x), roundi(start.y), 4, PAPER)
	var pos := _project(p.position)
	var look := Vector2.from_angle(p.yaw)
	var side := look.orthogonal()
	draw_circle(pos, 7.0, DARK)
	for scale_px in [9.0, 7.0]:
		var tip: Vector2 = pos + look * scale_px
		var rear: Vector2 = pos - look * scale_px * 0.6
		var span: Vector2 = side * scale_px * 0.65
		draw_colored_polygon(PackedVector2Array([tip, rear - span, pos - look, rear + span]),
			DARK if scale_px > 7.0 else AQUA)
	bar(0, 0, 480, 22, DARK)
	bar(0, 250, 480, 20, DARK)
	if session.team_mode:
		label(12, 8, "DUST II  /  TEAMS " + TeamPanel.TEAM_FORMAT)
		label(391, 8, "БОЙ ПРОДОЛЖАЕТСЯ", GOLD)
		label(22, 68, side_name(), TeamPanel.TEAM_COLORS[session.local_team], 2)
		label(22, 91, "T", TeamPanel.TEAM_COLORS[0])
		label(52, 91, "RED BASE", PAPER)
		label(22, 108, "CT", TeamPanel.TEAM_COLORS[1])
		label(52, 108, "YELLOW BASE", PAPER)
		draw_circle(Vector2(27, 167), 2, TeamPanel.TEAM_COLORS[session.local_team])
		label(52, 164, "ALLY BOT", PAPER)
		draw_circle(Vector2(27, 186), 4, TeamPanel.TEAM_COLORS[session.local_team])
		diamond(27, 186, 2, Color.WHITE)
		label(52, 183, "ALLY PLAYER", PAPER)
	elif session.online:
		label(12, 8, "DUST II  /  VS BOT" if session.bot_mode else "DUST II  /  DEATHMATCH")
		label(391, 8, "MATCH PAUSED" if session.bot_mode else "БОЙ ПРОДОЛЖАЕТСЯ", GOLD)
		label(22, 107, side_name(), AQUA if session.local_slot == 0 else GOLD)
	else:
		label(12, 8, "DUST II  /  FREE ROAM")
		label(367, 8, "SIMULATION PAUSED", GOLD)
		diamond(26, 110, 4, PAPER)
		label(39, 107, "SPAWN", PAPER)
	label(22, 126, "A B", GOLD)
	label(52, 126, "SITES", PAPER)
	label(22, 145, ">>", AQUA)
	label(52, 145, "ВЫ", PAPER)
	label(12, 257, _location(p.position), AQUA)
	label(379, 257, "TAP TO CLOSE" if session.mobile else "TAB   CLOSE MAP", MUTED)
