extends "res://logic/pixel_canvas.gd"
## Each finger keeps the action it started, even when it crosses another button.
const Session = preload("res://logic/first_person.gd")
const Run = preload("res://logic/dust_run.gd")
const TeamPanel = preload("res://logic/duel_panel.gd")
const Command = preload("res://logic/controls.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const TouchLayout = preload("res://logic/touch_layout.gd")
const Mode = Session.Mode
const STICK_RANGE := 28.0
const AIM_SPEEDS := [0.72, 1.0, 1.35, 1.7]
const AIM_NAMES := ["LOW", "NORMAL", "FAST", "MAX"]
const TOUCH_SETTINGS := "user://touch_controls.cfg"
const SCOPE_RADIUS := float(TouchLayout.RADIUS.aim)
const TAP_SLOP := 7.0
const TAP_MSEC := 320
const GLASS := Color("091722a8")
const RIM := Color("e6f4f2aa")
@onready var game: Session = $"../.."
@onready var dust := game as Run
var stick_home := Vector2.ZERO
var fire := Vector2.ZERO
var jump := Vector2.ZERO
var duck := Vector2.ZERO
var pause := Vector2.ZERO
var weapon := Rect2()
var armory := Rect2()
var reload_button := Vector2.ZERO
var aim_button := Vector2.ZERO
var map := Rect2()
var health := Rect2()
var center := Vector2.ZERO
var hud_origin := Vector2.ZERO
var touch_layout := TouchLayout.new()
var _before_edit: TouchLayout
var _was_visible := false
var _stick_id := -1
var _stick_origin := Vector2.ZERO
var _stick := Vector2.ZERO
var _look_delta := Vector2.ZERO
var _look_id := -1
var _fire_id := -1
var _scope_id := -1
var _scope_latched := false
var _scope_drag := false
var _scope_start := 0
var _scope_origin := Vector2.ZERO
var _last: Dictionary[int, Vector2] = {}
var _trigger := false
var _jump := false
var _duck := false
var _swap := false
var _aim_index := 1
var _settings := ConfigFile.new()

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _use_settings():
		_settings.load(TOUCH_SETTINGS)
	var saved: Variant = get_tree().get_meta("touch_aim", _settings.get_value("touch", "look_speed", 1))
	if saved is int and saved >= 0 and saved < AIM_SPEEDS.size():
		_aim_index = saved
	if dust:
		touch_layout.read(get_tree().get_meta("dust_hud", _settings.get_value("hud", "v1", {})))
	resized.connect(layout_controls)

func _use_settings() -> bool:
	return not game.automated and DisplayServer.get_name() != "headless"

func look_index() -> int:
	return _aim_index

func set_look_index(index: int) -> void:
	_aim_index = clampi(index, 0, AIM_SPEEDS.size() - 1)
	get_tree().set_meta("touch_aim", _aim_index)
	_settings.set_value("touch", "look_speed", _aim_index)
	if _use_settings() and _settings.save(TOUCH_SETTINGS) != OK:
		push_warning("Could not save touch sensitivity")
	queue_redraw()

func layout_controls() -> void:
	if not visible or size.x < 1:
		return
	release_all()
	var edge := Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var usable := Rect2(DisplayServer.get_display_safe_area())
		var window_size := Vector2(DisplayServer.window_get_size())
		if usable.has_area() and window_size.x > 0 and window_size.y > 0:
			var ratio := size / window_size
			var safe := Rect2(usable.position * ratio, usable.size * ratio)
			if safe.size.x >= size.x * 0.75 and safe.size.y >= size.y * 0.75:
				edge = edge.intersection(safe)
	center = (size * 0.5).round()
	touch_layout.resize(size, edge)
	sync_controls()

func sync_controls() -> void:
	hud_origin = touch_layout.hud_origin
	stick_home = touch_layout.points.move
	fire = touch_layout.points.fire
	jump = touch_layout.points.jump
	duck = touch_layout.points.crouch
	pause = touch_layout.points.pause
	reload_button = touch_layout.points.reload
	aim_button = touch_layout.points.aim
	health = touch_layout.rect("health")
	weapon = touch_layout.rect("weapon")
	armory = touch_layout.rect("armory")
	map = touch_layout.rect("map")
	queue_redraw()

func begin_layout_edit() -> void:
	# Preview with the actual controls. An interrupted editor can discard
	# its draft without changing a single saved position.
	_before_edit = touch_layout
	touch_layout = TouchLayout.new()
	touch_layout.read(_before_edit.snapshot())
	_was_visible = visible
	show()
	layout_controls()

func end_layout_edit(save: bool) -> bool:
	if not _before_edit:
		return true
	if save:
		var data := touch_layout.snapshot()
		_settings.set_value("hud", "v1", data)
		if _use_settings() and _settings.save(TOUCH_SETTINGS) != OK:
			_settings.set_value("hud", "v1", _before_edit.snapshot())
			return false
		get_tree().set_meta("dust_hud", data)
	else:
		touch_layout = _before_edit
	_before_edit = null
	layout_controls()
	visible = _was_visible
	return true

func release_all() -> void:
	_last.clear()
	_stick_id = -1
	_fire_id = -1
	_look_id = -1
	_scope_id = -1
	_scope_latched = false
	_stick = Vector2.ZERO
	_look_delta = Vector2.ZERO
	_trigger = false
	_jump = false
	_duck = false
	_swap = false
	queue_redraw()

func _aiming() -> bool:
	return _scope_latched or _scope_id >= 0

func aim_requested() -> bool:
	return _aiming()

func restore_aim() -> void:
	if dust and dust.runner.hp > 0 and dust.runner.reload_ticks == 0:
		_scope_latched = true
		queue_redraw()

func cancel_aim() -> void:
	if not _aiming():
		return
	_scope_latched = false
	if _scope_id >= 0:
		# A reload can interrupt a drag. Keep steering but consume its release
		# so it cannot toggle zoom back on after a weapon change.
		if _look_id == -1:
			_look_id = _scope_id
		else:
			_last.erase(_scope_id)
		_scope_id = -1
	queue_redraw()

func handle_touch(event: InputEvent) -> void:
	if _before_edit:
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if game.mode == Mode.PLAY:
				_begin(event.index, event.position)
			else:
				_menu_touch(event.position)
				queue_redraw()
		else:
			_finish(event.index, event.position, event.canceled)
	elif event is InputEventScreenDrag and game.mode == Mode.PLAY:
		_drag(event.index, event.position)

func _begin(id: int, pos: Vector2) -> void:
	if _last.has(id):
		return
	if touch_layout.hit("pause", pos):
		game.change_mode(Mode.PAUSE)
		return
	if dust and dust.online and touch_layout.hit("health", pos):
		dust.options.change(dust, "stats", int(not dust.hud.stats_enabled))
		return
	if dust and dust.runner.hp <= 0:
		return
	if touch_layout.hit("map", pos):
		game.change_mode(Mode.MAP)
		return
	if dust and touch_layout.hit("armory", pos):
		dust.open_armory()
		return
	if dust and touch_layout.hit("reload", pos):
		dust.request_reload()
		return
	# A right-handed movement stick mirrors the two free-drag zones as well.
	var stick_x := pos.x if stick_home.x < center.x else size.x - pos.x
	var can_move := touch_layout.enabled("move")
	if dust and touch_layout.hit("aim", pos):
		if dust.runner.reload_ticks > 0:
			if _scope_latched:
				cancel_aim()
			return
		if _scope_id >= 0:
			return
		_scope_id = id
		_scope_drag = false
		_scope_start = Time.get_ticks_msec()
		_scope_origin = pos
	elif touch_layout.hit("fire", pos) and _fire_id == -1:
		_fire_id = id
		_trigger = true
	elif touch_layout.hit("jump", pos):
		_jump = true
	elif game.combat.practice and touch_layout.hit("crouch", pos):
		_duck = not _duck
	elif touch_layout.hit("weapon", pos):
		_swap = true
	elif can_move and _stick_id == -1 and (stick_x < size.x * 0.44 or touch_layout.hit("move", pos)):
		_stick_id = id
		# Start under the thumb. Tapping the outer edge of the visible pad
		# also engages that direction without a second gesture.
		_stick_origin = stick_home if touch_layout.hit("move", pos) else pos
		_move_stick(pos)
	elif _look_id == -1 and (not can_move or stick_x >= size.x * 0.40):
		_look_id = id
	else:
		return
	_last[id] = pos
	if id != _look_id:
		queue_redraw()

func _move_stick(pos: Vector2) -> void:
	var distance := pos - _stick_origin
	var strength := clampf((distance.length() - 3.0) / (STICK_RANGE - 3.0), 0.0, 1.0)
	_stick = distance.normalized() * strength

func _drag(id: int, pos: Vector2) -> void:
	if not _last.has(id):
		return
	if id == _stick_id:
		var before := _stick
		_move_stick(pos)
		if before != _stick:
			queue_redraw()
	elif id == _look_id or id == _fire_id or id == _scope_id:
		if id == _scope_id and not _scope_drag:
			# Reject jitter on a tap, then allow even subpixel adjustments once
			# held. Remember the last position to avoid a jump at the cutoff.
			if Time.get_ticks_msec() - _scope_start <= TAP_MSEC:
				var offset := pos - _scope_origin
				if offset.length_squared() <= TAP_SLOP * TAP_SLOP:
					_last[id] = pos
					return
				_last[id] = _scope_origin + offset.normalized() * TAP_SLOP
			_scope_drag = true
		# Positions are in logical viewport units, so a swipe over the same
		# fraction of the display turns equally on different screen densities.
		var delta := (pos - _last[id]) * 270.0 / size.y
		_look_delta += Vector2(delta.x, -delta.y * 0.77) * 0.0105 * AIM_SPEEDS[_aim_index]
	_last[id] = pos

func _finish(id: int, pos: Vector2, canceled: bool) -> void:
	if id == _scope_id and _scope_id >= 0:
		# Tap toggles. Holding or dragging gives temporary aim and leaves a
		# previous toggle intact. A canceled gesture always drops the scope.
		_scope_id = -1
		if canceled:
			_scope_latched = false
		elif not _scope_drag and dust.runner.reload_ticks == 0 and Time.get_ticks_msec() - _scope_start <= TAP_MSEC \
				and pos.distance_squared_to(_scope_origin) <= TAP_SLOP * TAP_SLOP:
			_scope_latched = not _scope_latched
		if not _scope_latched:
			queue_redraw()
	_last.erase(id)
	if id == _stick_id:
		_stick_id = -1
		_stick = Vector2.ZERO
		queue_redraw()
	if id == _look_id:
		_look_id = -1
	if id == _fire_id:
		_fire_id = -1
		queue_redraw()

func sample(cmd: Command) -> void:
	if _stick_id >= 0:
		cmd.move = Vector2(-_stick.y, _stick.x)
		cmd.sprint = _stick.length() >= 0.84
	cmd.look += _look_delta
	if dust:
		cmd.aim = aim_requested() and dust.runner.reload_ticks <= 0
	cmd.shoot = cmd.shoot or _trigger or _fire_id >= 0
	if _swap:
		cmd.switch_to = -1
	if game.combat.practice:
		cmd.jump = cmd.jump or _jump
		cmd.crouch = _duck
	else:
		cmd.interact = cmd.interact or _jump
	# Held aim and a stationary thumb reuse the previous draw commands.
	# In the campaign the objective arrow still follows the camera every tick.
	if not dust or _jump or (_trigger and _fire_id < 0):
		queue_redraw()
	_trigger = false
	_jump = false
	_swap = false
	_look_delta = Vector2.ZERO

func _menu_touch(pos: Vector2) -> void:
	var p := pos - center
	match game.mode:
		Mode.MAP:
			game.change_mode(Mode.PLAY)
		Mode.PAUSE:
			if _area(0).has_point(pos):
				game.change_mode(Mode.PLAY)
			elif _area(1).has_point(pos):
				if dust and (dust.connecting or dust.online):
					dust.leave_match()
				else:
					game.reset()
			elif _area(2).has_point(pos):
				game.return_to_title()
			elif _can_join() and _area(3).has_point(pos):
				dust.open_match_panel()
			elif dust and not dust.bot_mode and _area(4).has_point(pos):
				dust.begin_bot()
			elif dust and _area(5).has_point(pos):
				dust.open_team_panel()
			elif dust and settings_button().has_point(pos):
				dust.open_settings()
			elif not dust and _option(0).has_point(pos):
				game.sound.muted = not game.sound.muted
			elif not dust and _option(1).has_point(pos):
				set_look_index((_aim_index + 1) % AIM_SPEEDS.size())
			elif absf(p.x) > 147 or absf(p.y) > 120:
				game.change_mode(Mode.PLAY)
		Mode.DEAD, Mode.WON:
			if _area(1).has_point(pos):
				game.reset()
			elif _area(2).has_point(pos):
				game.return_to_title()

func _can_join() -> bool:
	return dust != null and not (dust.connecting or dust.online)

func _area(i: int) -> Rect2:
	if not dust:
		return Rect2(center + Vector2(-123, -55 + 42 * i), Vector2(246, 36))
	# Resume, match modes, leave / respawn, main menu. Keep the same rows
	# when a connection completes or times out with this panel open.
	var row: int = [0, 2, 3, 2, 1, 1][i]
	var split := (row == 1 and not dust.bot_mode) or (row == 2 and _can_join())
	var box := Rect2(center + Vector2(-123, -60 + 34 * row), Vector2(246, 30))
	if split:
		var width := 148 if row == 1 else 120
		if i in [1, 4]:
			box.position.x += width + 6
			box.size.x = 240 - width
		else:
			box.size.x = width
	return box

func _option(i: int) -> Rect2:
	return Rect2(center + Vector2(-123 + i * 126, 74), Vector2(120, 32))

func settings_button() -> Rect2:
	return Rect2(center + Vector2(-123, 74), Vector2(246, 32))

func _draw() -> void:
	if not game.is_node_ready():
		return
	if _before_edit:
		draw_rect(Rect2(Vector2.ZERO, size), Color("06142284"))
		_controls()
		return
	match game.mode:
		Mode.PLAY:
			_controls()
		Mode.PAUSE, Mode.DEAD, Mode.WON:
			_menu()

func _button(box: Rect2, title: String, color: Color, scale_px := 1) -> void:
	var c := box.get_center()
	var bg := color if color in [AQUA, GOLD] else Color("203440")
	draw_rect(box, bg)
	centered(int(c.x), int(c.y) - 7 * scale_px / 2, title, DARK if bg == color else color, scale_px)

func _teams_button(box: Rect2) -> void:
	_button(box, "БОЙ  " + TeamPanel.TEAM_FORMAT, PAPER, 2)
	draw_rect(Rect2(box.position, Vector2(4, box.size.y)), TeamPanel.TEAM_COLORS[0])
	draw_rect(Rect2(box.end.x - 4, box.position.y, 4, box.size.y), TeamPanel.TEAM_COLORS[1])

func _menu() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("07131b99"))
	var cx := int(center.x)
	var cy := int(center.y)
	bar(cx - 139, cy - 118, 278, 236, DARK)
	bar(cx - 139, cy - 118, 278, 2, AQUA)
	if game.mode == Mode.PAUSE:
		var message := "MOVE LEFT   /   AIM RIGHT   /   HOLD FIRE"
		if dust:
			message = "КАСАНИЕ ПРИЦЕЛА ИЛИ УДЕРЖАНИЕ"
		var action := "ВОЗРОДИТЬСЯ" if dust else "RESTART"
		if dust and dust.team_mode and dust.online:
			centered(cx, cy - 107, TeamPanel.TEAM_FORMAT + "  /  " + Run.TEAM_LABELS[dust.local_team], TeamPanel.TEAM_COLORS[dust.local_team], 2)
			centered(cx, cy - 85, "БОЙ ИДЁТ   /   " + dust.hud.roster_summary(), PAPER)
			centered(cx, cy - 73, "УБИЙСТВ %d   СМЕРТЕЙ %d" % [dust.kills, dust.deaths], MUTED)
		else:
			centered(cx, cy - 102, "DUST II" if game.combat.practice else "THE SPILLWAY", PAPER, 2)
		if dust and dust.bot_mode:
			message = "БОТ   /   УБИЙСТВ %d   СМЕРТЕЙ %d" % [dust.kills, dust.deaths]
			action = "ПОКИНУТЬ МАТЧ"
		elif dust and dust.online:
			message = "" if dust.team_mode else "БОЙ   %s   УБИЙСТВ %d   СМЕРТЕЙ %d" % [dust.hud.side_name(), dust.kills, dust.deaths]
			action = "ПОКИНУТЬ МАТЧ"
		elif dust and dust.connecting:
			message = "ПОДКЛЮЧЕНИЕ К СЕРВЕРУ"
			action = "ОТМЕНИТЬ ПОДКЛЮЧЕНИЕ"
		if not message.is_empty():
			centered(cx, cy - 76, message, MUTED)
		_button(_area(0), "ПРОДОЛЖИТЬ", AQUA, 2)
		if dust:
			_teams_button(_area(5))
			if _can_join():
				_button(_area(3), "ДУЭЛЬ 1 НА 1", PAPER)
			if not dust.bot_mode:
				_button(_area(4), "С БОТОМ", GOLD, 2)
		_button(_area(1), action, PAPER)
		if dust:
			_button(settings_button(), "НАСТРОЙКИ", PAPER, 2)
		else:
			_button(_option(0), "SOUND  OFF" if game.sound.muted else "SOUND  ON", PAPER)
			_button(_option(1), "LOOK  " + AIM_NAMES[_aim_index], PAPER)
	else:
		var won := game.mode == Mode.WON
		centered(cx, cy - 76, "RELAY ONLINE" if won else "SIGNAL LOST", GOLD if won else CORAL, 2)
		centered(cx, cy - 43, "%d SENTRIES    /    %d SECONDS" % [game.combat.kills, int(game.seconds)], MUTED)
		_button(_area(1), "PLAY AGAIN", AQUA)
	_button(_area(2), "ГЛАВНОЕ МЕНЮ", MUTED)

func _controls() -> void:
	if touch_layout.enabled("map"):
		_map_info()
	_disc(pause, 16, RIM)
	bar(int(pause.x) - 5, int(pause.y) - 6, 3, 12, PAPER)
	bar(int(pause.x) + 2, int(pause.y) - 6, 3, 12, PAPER)
	if dust and (dust.online or _before_edit or dust.runner.armor > 0):
		if touch_layout.enabled("health"):
			_vitals()
		if dust.runner.hp <= 0 and not _before_edit:
			return
	if touch_layout.enabled("move"):
		_pad()
	if touch_layout.enabled("fire"):
		_trigger_icon()
	if touch_layout.enabled("jump"):
		_jump_button()
	if game.combat.practice and touch_layout.enabled("crouch"):
		_disc(duck, 19, AQUA if _duck else RIM)
		_crouch_icon(AQUA if _duck else PAPER)
	if dust and touch_layout.enabled("aim"):
		_scope_icon()
	if dust and touch_layout.enabled("reload"):
		_reload_icon()
	if dust and touch_layout.enabled("armory"):
		_armory_button()
	if touch_layout.enabled("weapon"):
		_weapon_button()

func _vitals() -> void:
	var hp := clampi(dust.runner.hp, 0, 100)
	var armor := clampi(dust.runner.armor, 0, 50)
	var color := CORAL if hp <= 30 else AQUA
	var shield := Color("78bcff") if armor > 0 else MUTED
	var x := int(health.position.x)
	var y := int(health.position.y)
	draw_rect(health, Color("08151fe0"))
	bar(x + 5, y + 10, 10, 4, color)
	bar(x + 8, y + 7, 4, 10, color)
	label(x + 18, y + 5, str(hp), PAPER, 2)
	# Shield and health have independent scales (50 and 100).
	bar(x + 56, y + 7, 9, 6, shield)
	slant(x + 56, x + 64, y + 13, x + 60, x + 60, y + 17, shield)
	label(x + 69, y + 9, str(armor), PAPER)
	bar(x + 5, y + 23, 46, 3, Color("33404a"))
	bar(x + 56, y + 23, 24, 3, Color("33404a"))
	if hp:
		bar(x + 5, y + 23, ceili(46.0 * hp / 100), 3, color)
	if armor:
		bar(x + 56, y + 23, ceili(24.0 * armor / 50), 3, shield)

func _jump_button() -> void:
	_disc(jump, 20, AQUA if _jump else RIM)
	if game.combat.practice:
		_line(jump, [Vector2(-8, 0), Vector2(0, -9), Vector2(8, 0)], PAPER, 2.2)
		_line(jump, [Vector2(0, -8), Vector2(0, 6)], PAPER, 2.2)
		_line(jump, [Vector2(-7, 9), Vector2(7, 9)], PAPER, 1.8)
	else:
		centered(int(jump.x), int(jump.y) - 3, "USE", GOLD)

func _map_info() -> void:
	var training := game.combat.practice
	var player := game.player
	var x := int(map.position.x)
	var y := int(map.position.y)
	draw_rect(map, Color("08151fcc"))
	bar(x, y, 2, 31, AQUA)
	_map_icon(map.position + Vector2(17, 15))
	if training:
		label(x + 33, y + 6, "DUST II", AQUA)
		label(x + 33, y + 18, game.hud._location(player.position), PAPER)
	else:
		var mission = game.get("mission")
		label(x + 33, y + 6, mission.objective(), mission.color())
		label(x + 33, y + 18, "+%d  SHIELD %d" % [player.hp, player.armor], PAPER)
		var d: Vector3 = mission.goal() - player.position
		var angle := wrapf(atan2(d.z, d.x) - player.yaw, -PI, PI)
		var dx := clampi(int(center.x + angle * 176), x + 148, int(pause.x) - 35)
		diamond(dx, y + 8, 6, DARK)
		diamond(dx, y + 8, 5, mission.color())

func _pad() -> void:
	var engaged := _stick_id >= 0
	var p := _stick_origin if engaged else stick_home
	var sprint := _stick.length() >= 0.84 and not _duck
	draw_circle(p, 40, Color("08172154"))
	draw_arc(p, 40, 0, TAU, 56, AQUA if sprint else RIM, 1.2, true)
	for i in 4:
		var v := Vector2.UP.rotated(i * PI / 2)
		var w := v.orthogonal()
		draw_polyline(PackedVector2Array([p + v * 31 + w * 4, p + v * 35, p + v * 31 - w * 4]), RIM, 1.5, true)
	var thumb := p + _stick * 26
	draw_circle(thumb, 16.5, Color(AQUA, 0.65) if engaged else Color("ffe6bb62"))
	draw_arc(thumb, 16.5, 0, TAU, 32, AQUA if engaged else PAPER, 1.2, true)
	if sprint:
		centered(roundi(p.x), roundi(p.y - 54), "RUN", AQUA)

func _disc(at: Vector2, radius: float, color: Color) -> void:
	draw_circle(at, radius, GLASS)
	draw_arc(at, radius, 0, TAU, 52, color, 1.35, true)

func _line(at: Vector2, path: PackedVector2Array, color: Color, width := 2.0) -> void:
	for i in path.size():
		path[i] += at
	draw_polyline(path, color, width, true)

func _map_icon(at: Vector2) -> void:
	_line(at, [Vector2(-8, -5), Vector2(-3, -8), Vector2(3, -5), Vector2(8, -8),
		Vector2(8, 5), Vector2(3, 8), Vector2(-3, 5), Vector2(-8, 8), Vector2(-8, -5)], AQUA, 1.4)
	for side in [-1, 1]:
		var sign_x := float(side)
		_line(at, [Vector2(3 * sign_x, -6.5 + 1.5 * sign_x), Vector2(3 * sign_x, 6.5 + 1.5 * sign_x)], AQUA, 1.4)

func _trigger_icon() -> void:
	var active := _fire_id >= 0 or _trigger
	_disc(fire, 28, GOLD)
	if active:
		draw_circle(fire, 27, Color(GOLD, 0.32))
	var ink := PAPER if active else GOLD
	draw_arc(fire, 10.5, 0, TAU, 40, ink, 1.8, true)
	draw_circle(fire, 2.5, ink)
	for i in 4:
		var v := Vector2.UP.rotated(i * PI / 2)
		draw_line(fire + v * 7.0, fire + v * 16.5, ink, 2.1, true)

func _scope_icon() -> void:
	var active := _aiming()
	var ink := AQUA if active else PAPER
	_disc(aim_button, 20, AQUA if active else RIM)
	if active:
		draw_circle(aim_button, 19, Color(AQUA, 0.30))
	# Adjustment knobs and a chevron inside the lens distinguish the scope
	# from the gold fire control with its outward crosshairs.
	var lens := aim_button + Vector2(0, 1)
	var x := int(lens.x)
	var y := int(lens.y)
	bar(x - 4, y - 15, 8, 4, ink)
	bar(x + 11, y - 3, 4, 6, ink)
	draw_circle(lens, 10.5, Color(DARK, 0.58))
	draw_arc(lens, 11, 0, TAU, 40, ink, 1.8, true)
	_line(lens, [Vector2(-5, 3), Vector2(0, -2), Vector2(5, 3)], ink)
	bar(x - 1, y + 3, 2, 6, ink)

func _crouch_icon(c: Color) -> void:
	draw_circle(duck + Vector2(3, -8), 3.1, c)
	_line(duck, [Vector2(-4, 3), Vector2(0, -4), Vector2(5, 0), Vector2(10, -1)], c, 2.5)
	_line(duck, [Vector2(-10, 9), Vector2(-2, 9), Vector2(-4, 3), Vector2(5, 3), Vector2(7, 10)], c, 2.5)

func _reload_icon() -> void:
	var runner := dust.runner
	var refreshing := runner.reload_ticks > 0
	var ink := AQUA if refreshing else (CORAL if runner.ammo() <= 5 else PAPER)
	_disc(reload_button, 20, ink if refreshing or runner.ammo() <= 5 else RIM)
	draw_arc(reload_button, 12, -PI * 0.38, PI * 1.43, 36, ink, 2.0, true)
	_line(reload_button, [Vector2(-7, -13), Vector2(0, -12), Vector2(-4, -7)], ink)
	for i in 3:
		var bx := int(reload_button.x) - 5 + i * 4
		bar(bx, int(reload_button.y) - 2, 3, 7, ink)
		bar(bx + 1, int(reload_button.y) - 4, 1, 2, ink)

func _armory_button() -> void:
	draw_rect(armory, Color("08151fe0"))
	var mid := int(armory.get_center().x)
	var y := int(armory.position.y)
	centered(mid, y + 5, "МАГАЗИН", AQUA)
	centered(mid, y + 17, "%d ОЧК." % dust.runner.credits if dust.online else "ТРЕНИРОВКА", PAPER)
	bar(int(armory.position.x), y + 29, int(armory.size.x), 2, AQUA)

func _weapon_button() -> void:
	var player := game.player
	var x := int(weapon.position.x)
	var y := int(weapon.position.y)
	draw_rect(weapon, Color("08151fe0") if dust else Color("08151fc9"))
	if dust:
		var ammo := dust.runner.ammo()
		var accent := CORAL if ammo <= 5 else GOLD
		bar(x, y + 29, 94, 2, accent)
		label(x + 8, y + 3, Ballistics.weapon_name(player.weapon), accent)
		label(x + 8, y + 12, "%02d" % ammo, PAPER, 2)
		label(x + 34, y + 18, "/%d" % Ballistics.MAG_SIZE, MUTED)
	else:
		bar(x, y + 29, 94, 2, GOLD)
		label(x + 8, y + 5, "PULSE" if player.weapon == 1 else "SHELL", GOLD)
		label(x + 8, y + 17, str(player.ammo()), PAPER)
	var mid := weapon.position + Vector2(73, 15)
	for i in [1.0, -1.0]:
		_line(mid, [Vector2(-9, -4) * i, Vector2(9, -4) * i, Vector2(5, -8) * i], PAPER, 1.7)
