extends "res://logic/combat_canvas.gd"
## Each finger keeps the action it started, even when it crosses another button.
const Session = preload("res://logic/first_person.gd")
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const TouchLayout = preload("res://logic/touch_layout.gd")
const WeaponSelector = preload("res://logic/weapon_selector.gd")
const Armory = preload("res://logic/armory_panel.gd")
const Gyro = preload("res://logic/gyro_aim.gd")
const Mode = Session.Mode
const Hint = preload("res://logic/mission.gd").Hint
const STICK_RANGE := 28.0
const PITCH_SCALE := 0.77
const AIM_SPEEDS := [0.72, 1.0, 1.35, 1.7]
const AIM_NAMES := ["медленный", "обычный", "быстрый", "макс."]
const TOUCH_SETTINGS := "user://touch_controls.cfg"
const SCOPE_RADIUS := float(TouchLayout.RADIUS.aim)
const TAP_SLOP := 7.0
const TAP_MSEC := 320
@onready var game: Session = $"../.."
@onready var dust := game as Run
const Campaign = preload("res://logic/game.gd")
@onready var campaign := game as Campaign
var move_sensitivity := 1.0
var fire_sensitivity := 1.0
var fire_direction := Vector2.ONE
var gyro := Gyro.new()
var _display: Object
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
var _fire_delta := Vector2.ZERO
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
var _selector := WeaponSelector.new()
var _aim_index := 1
var _settings := ConfigFile.new()

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if _use_settings():
		_settings.load(TOUCH_SETTINGS)
	var saved: Variant = get_tree().get_meta("touch_aim", _settings.get_value("touch", "look_speed", 1))
	if saved is int and saved >= 0 and saved < AIM_SPEEDS.size():
		_aim_index = saved
	if dust:
		touch_layout.read(get_tree().get_meta("dust_hud", _settings.get_value("hud", "v1", {})))
		_detect_gyro()
	resized.connect(layout_controls)

func _detect_gyro() -> void:
	# A stationary sensor can legitimately read zero. Ask Android about the
	# hardware once instead of guessing its presence from the latest sample.
	if not OS.has_feature("android") or not ProjectSettings.get_setting("input_devices/sensors/enable_gyroscope", false) \
			or not Engine.has_singleton("AndroidRuntime"):
		return
	var activity = Engine.get_singleton("AndroidRuntime").getActivity()
	if activity and activity.getPackageManager().hasSystemFeature("android.hardware.sensor.gyroscope"):
		gyro.available = true
		_display = activity.getWindowManager().getDefaultDisplay()

func _gyro_rotation() -> int:
	# Android Surface.ROTATION_* values are quarter turns, not degrees.
	return _display.getRotation() if _display else 0

func gyro_look(aiming: bool) -> Vector2:
	if not gyro.available or gyro.mode == Gyro.OFF:
		return Vector2.ZERO
	var playing := game.mode == Mode.PLAY and dust != null and dust.runner.hp > 0
	var scoped := playing and aiming and dust.runner.can_aim()
	return gyro.turn(Input.get_gyroscope(), _gyro_rotation(), Time.get_ticks_usec(), scoped, playing)

func measure_gyro(delta: float) -> bool:
	return gyro.measure(Input.get_gyroscope(), _gyro_rotation(), delta)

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
	gyro.cancel_calibration()
	_last.clear()
	_stick_id = -1
	_fire_id = -1
	_fire_delta = Vector2.ZERO
	_look_id = -1
	_scope_id = -1
	_scope_latched = false
	_stick = Vector2.ZERO
	_look_delta = Vector2.ZERO
	_trigger = false
	_jump = false
	_duck = false
	_swap = false
	_selector.clear()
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
	if _last.has(id) or (_selector.panel.has_area() and _selector.panel.grow(3).has_point(pos)):
		return
	if touch_layout.hit("pause", pos):
		game.change_mode(Mode.PAUSE)
		return
	if dust and dust.online and touch_layout.hit("health", pos):
		dust.options.change(dust, "stats", int(not dust.hud.stats_enabled))
		return
	if dust and dust.friends and dust.online and touch_layout.toolbar.has_point(pos):
		dust.standings()
		return
	if dust and dust.runner.hp <= 0:
		return
	if touch_layout.hit("map", pos):
		game.change_mode(Mode.MAP)
		return
	if dust and dust.shop_enabled() and touch_layout.hit("armory", pos):
		dust.open_armory()
		return
	if dust and not dust.runner.one_round and dust.runner.weapon != GunsHUD.BLADE and touch_layout.hit("reload", pos):
		dust.request_reload()
		return
	# A right-handed movement stick mirrors the two free-drag zones as well.
	var stick_x := pos.x if stick_home.x < center.x else size.x - pos.x
	var can_move := touch_layout.enabled("move")
	if dust and GunsHUD.supports_aim(dust.runner.weapon) and touch_layout.hit("aim", pos):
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
	elif touch_layout.hit("fire", pos):
		if _fire_id >= 0:
			return
		_fire_id = id
		# Capture this finger until up or cancellation, even across other controls.
		_trigger = true
	elif touch_layout.hit("jump", pos):
		_jump = true
	elif game.combat.practice and touch_layout.hit("crouch", pos):
		_duck = not _duck
	elif touch_layout.hit("weapon", pos):
		if not dust:
			_swap = true
		elif _selector.pointer >= 0 or dust.connecting:
			return
		else:
			var owned := dust.runner.owned_mask & GunsHUD.ALL_WEAPONS
			if owned == 0:
				return
			_selector.begin(id, pos, owned, dust.runner.weapon, dust.life, Time.get_ticks_msec())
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

func _axis(offset: Vector2, dead_zone: float, travel: float) -> Vector2:
	var distance := offset.length()
	if distance <= dead_zone:
		return Vector2.ZERO
	return offset / distance * minf(1.0, (distance - dead_zone) / (travel - dead_zone))

func _move_stick(pos: Vector2) -> void:
	# Full travel spans 38..18 units. Even the slowest setting reaches
	# full sprint at the visible rim, with the original 28 at 100%.
	var travel := STICK_RANGE + 20.0 * (1.0 - clampf(move_sensitivity, 0.5, 1.5))
	_stick = _axis(pos - _stick_origin, 3.0, travel)

func _drag(id: int, pos: Vector2) -> void:
	if not _last.has(id):
		return
	if id == _selector.pointer:
		_track_selector(pos)
	elif id == _stick_id:
		var before := _stick
		_move_stick(pos)
		if before != _stick:
			queue_redraw()
	elif id == _look_id or id == _scope_id or id == _fire_id:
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
		var turn: Vector2 = Vector2(delta.x, -delta.y * PITCH_SCALE) * 0.0105 * AIM_SPEEDS[_aim_index]
		if id == _fire_id:
			# Keep its unconsumed motion separate so an OS cancel only
			# discards the canceled finger, never a simultaneous free swipe.
			_fire_delta += turn * fire_direction * fire_sensitivity
		else:
			_look_delta += turn
	_last[id] = pos

func _finish(id: int, pos: Vector2, canceled: bool) -> void:
	if id == _selector.pointer and id >= 0:
		var valid := not canceled and _selector_valid()
		var tapped := _selector.tapped(pos, Time.get_ticks_msec()) and touch_layout.hit("weapon", pos)
		var which := _selector.hit(pos)
		_selector.clear()
		queue_redraw()
		if valid and tapped:
			dust.previous_weapon()
		elif valid and which != dust.runner.weapon and dust.runner.has_weapon(which):
			dust.select_weapon(which)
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
		if canceled:
			_fire_delta = Vector2.ZERO
			_trigger = false
		queue_redraw()

func _selector_valid() -> bool:
	return game.mode == Mode.PLAY and touch_layout.enabled("weapon") and not dust.connecting \
			and dust.runner.hp > 0 and dust.life == _selector.life and dust.runner.weapon == _selector.equipped \
			and (dust.runner.owned_mask & GunsHUD.ALL_WEAPONS) == _selector.mask

func _track_selector(pos: Vector2) -> void:
	if not _selector_valid():
		_selector.clear()
		queue_redraw()
	elif _selector.track(pos, Time.get_ticks_msec(), weapon, touch_layout.safe):
		queue_redraw()

func sample(cmd: Command) -> void:
	if _selector.pointer >= 0:
		_track_selector(_last[_selector.pointer])
	if _stick_id >= 0:
		cmd.move = Vector2(-_stick.y, _stick.x)
		cmd.sprint = _stick.length() >= 0.84
	cmd.look += _look_delta + _fire_delta
	_fire_delta = Vector2.ZERO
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
			elif campaign and campaign.unlocked > 0 and _chapter_arrow(-1).has_point(pos):
				campaign.choose_chapter(-1)
			elif campaign and campaign.unlocked > 0 and _chapter_arrow(1).has_point(pos):
				campaign.choose_chapter(1)
			elif _area(1).has_point(pos):
				if dust and (dust.connecting or dust.online):
					dust.leave_match()
				else:
					game.restart_selection()
			elif _area(2).has_point(pos):
				game.return_to_title()
			elif _can_join() and _area(3).has_point(pos):
				dust.open_match_panel()
			elif dust and not dust.bot_mode and not dust.friends and _area(4).has_point(pos):
				dust.begin_bot()
			elif dust and _area(5).has_point(pos):
				if dust.friends:
					dust.standings()
				else:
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
				game.continue_round()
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
	var split := (row == 1 and not dust.bot_mode and not dust.friends) or (row == 2 and _can_join())
	var box := Rect2(center + Vector2(-123, -60 + 34 * row), Vector2(246, 30))
	if split:
		var width := 148 if row == 1 else 120
		if i in [1, 4]:
			box.position.x += width + 6
			box.size.x = 240 - width
		else:
			box.size.x = width
	return box

func _chapter_arrow(side: int) -> Rect2:
	var row := _area(1)
	return Rect2(Vector2(row.position.x if side < 0 else row.end.x - 42, row.position.y), Vector2(42, row.size.y))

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
			if dust and dust.spectator.active:
				return
			_controls()
			if not _selector.cells.is_empty():
				_weapon_choices()
		Mode.PAUSE, Mode.DEAD, Mode.WON:
			_menu()

func _menu() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0d111680"))
	var cx := center.x
	var cy := center.y
	draw_rect(Rect2(cx - 135, cy - 118, 270, 236), Color("14181cf9"))
	var live: bool = dust and dust.online and not dust.bot_mode
	var playing: bool = dust and dust.online
	var title := "Бой продолжается" if live else "Пауза"
	var hint := "Dust II"
	if campaign:
		hint = "Глава %d    %s" % [campaign.chapter + 1, campaign.CHAPTERS[campaign.chapter].name]
	if playing:
		var team: String = Run.TEAM_LABELS[dust.local_team].capitalize() if dust.team_mode else ("С ботом" if dust.bot_mode else "Дуэль")
		if dust.friends and not dust.team_mode:
			team = "Каждый за себя"
		hint = "%s        Убийства   %d       Смерти   %d" % [team, dust.kills, dust.deaths]
	elif dust and dust.connecting:
		hint = "Подключаемся к серверу…"
	if game.mode == Mode.PAUSE:
		if playing and dust.team_mode:
			caption(cx, cy - 105, title, 15, CHALK, MID, true)
			caption(cx, cy - 87, hint, 11, ORANGE, MID)
			caption(cx, cy - 71, dust.hud.roster_summary().capitalize(), 10, LIGHT, MID)
		else:
			caption(cx, cy - 99, title, 18, CHALK, MID, true)
			caption(cx, cy - 77, hint, 11, LIGHT, MID)
		panel_button(_area(0), "Продолжить", true)
		var action := "Начать заново"
		if dust:
			panel_button(_area(5), "Таблица матча" if dust.friends else "Командный бой", false, false, 13)
			if _can_join():
				panel_button(_area(3), "Дуэль")
			if not dust.bot_mode and not dust.friends:
				panel_button(_area(4), "С ботом")
			action = "Покинуть матч" if playing else ("Отменить вход" if dust.connecting else "Возродиться")
			panel_button(settings_button(), "Настройки")
		else:
			panel_button(_option(0), "Включить звук" if game.sound.muted else "Выключить звук", false, false, 12)
			panel_button(_option(1), "Обзор   " + AIM_NAMES[_aim_index], false, false, 12)
		var row := _area(1)
		if campaign and campaign.unlocked > 0:
			panel_button(_chapter_arrow(-1), "‹")
			panel_button(_chapter_arrow(1), "›")
			row = row.grow_individual(-47, 0, -47, 0)
			action = "Заново" if campaign.selected == campaign.chapter else "%d. %s" % [campaign.selected + 1, campaign.CHAPTERS[campaign.selected].name]
		panel_button(row, action, false, false, 13)
	else:
		var won := game.mode == Mode.WON
		var more := won and campaign and campaign.has_next()
		var result := "Глава пройдена" if more else "Кампания пройдена"
		caption(cx, cy - 76, result if won else "Сигнал потерян", 18, ORANGE if won else DANGER, MID, true)
		caption(cx, cy - 43, "Часовые   %d       Время   %d с" % [game.combat.kills, int(game.seconds)], 12, LIGHT, MID)
		var next := "Повторить главу"
		if won:
			next = "Дальше    " + str(campaign.CHAPTERS[campaign.chapter + 1].name) if more else "Начать с первой главы"
		panel_button(_area(1), next, true)
	panel_button(_area(2), "Главное меню")

func _controls() -> void:
	if touch_layout.enabled("map"):
		_map_info()
	_disc(pause, 14)
	for i in [-1, 1]:
		var line := pause + Vector2(2.6 * i, 0)
		draw_line(line + Vector2.UP * 5, line + Vector2.DOWN * 5, CHALK, 2.8, true)
	if dust and (dust.online or _before_edit or dust.runner.armor > 0):
		if touch_layout.enabled("health"):
			health_readout(health.position + Vector2(0, 2), dust.runner.hp, dust.runner.armor)
		if dust.runner.hp <= 0 and not _before_edit:
			return
	if touch_layout.enabled("move"):
		_pad()
	if touch_layout.enabled("fire"):
		_trigger_icon()
	if touch_layout.enabled("jump"):
		_jump_button()
	if game.combat.practice and touch_layout.enabled("crouch"):
		_crouch_icon()
	if dust and GunsHUD.supports_aim(dust.runner.weapon) and touch_layout.enabled("aim"):
		_scope_icon()
	if dust and not dust.runner.one_round and dust.runner.weapon != GunsHUD.BLADE and touch_layout.enabled("reload"):
		_reload_icon()
	if dust and dust.shop_enabled() and touch_layout.enabled("armory"):
		credits_readout(armory.position + Vector2(0, 3), dust.runner.credits, dust.online, true)
	if touch_layout.enabled("weapon") and _selector.cells.is_empty():
		if dust:
			var p := dust.runner
			var rounds := p.ammo()
			ammo_readout(weapon.position + Vector2(0, 3), p.weapon, rounds, p.reload_ticks > 0, true, p.one_round, weapon_hint(p, rounds))
		else:
			var c := weapon.get_center()
			cut(weapon.grow(-2))
			caption(c.x - 35, c.y, "PULSE" if game.player.weapon == 1 else "SHELL", 11, CHALK, LEFT, true)
			caption(c.x + 34, c.y, str(game.player.ammo()), 16, ORANGE, RIGHT, true)

func _weapon_choices() -> void:
	draw_rect(_selector.panel.grow(3), COAL)
	for which: int in _selector.cells:
		var box := _selector.cells[which]
		var current := which == _selector.equipped
		var focused := which == _selector.hovered
		draw_rect(box, PRESSED if focused else PLATE)
		var texture: Texture2D = Armory.PROFILES[which - 1]
		var bounds := box.size - Vector2(8, 18)
		var scale_factor := minf(bounds.x / texture.get_width(), bounds.y / texture.get_height())
		var span := texture.get_size() * scale_factor
		var center_icon := box.get_center() + Vector2.UP * 7
		draw_texture_rect(texture, Rect2(center_icon - span * 0.5, span), false)
		var color := ORANGE if current or focused else CHALK
		var label := GunsHUD.weapon_name(which)
		var rounds := str(dust.runner.magazines[which - 1]) if GunsHUD.slot(which) != 2 else ""
		var font_size := 11
		while font_size > 8 and measure(label + "  " + rounds, font_size, true) > box.size.x - 12:
			font_size -= 1
		var y := box.end.y - 9
		if rounds.is_empty() or measure(label + "  " + rounds, font_size, true) > box.size.x - 12:
			caption(box.get_center().x, y, label, font_size, color, MID, true)
		else:
			caption(box.position.x + 6, y, label, font_size, color, LEFT, true)
			caption(box.end.x - 6, y, rounds, font_size, LIGHT, RIGHT, true)
		if current:
			draw_rect(Rect2(box.position, Vector2(box.size.x, 2)), ORANGE)
		if focused:
			draw_rect(box.grow(-1), ORANGE, false, 2)
	cut(weapon.grow(-2), COAL)
	caption(weapon.get_center().x, weapon.get_center().y, "Отмена", 12, LIGHT, MID, true)

func _map_info() -> void:
	var player := game.player
	if dust:
		if not dust.callouts.mini.available():
			location_readout(map.position + Vector2(0, 3), dust.hud._location(player.position), true)
		return
	var mission = game.get("mission")
	cut(map)
	caption(map.position.x + 9, map.position.y + 9, mission.objective(), 10, mission.color(), LEFT, true)
	caption(map.position.x + 9, map.position.y + 21, "Здоровье  %d     Щит  %d" % [player.hp, player.armor], 10)
	var d: Vector3 = mission.goal() - player.position
	var angle := wrapf(atan2(d.z, d.x) - player.yaw, -PI, PI)
	var dx := clampi(int(center.x + angle * 176), roundi(map.end.x + 15), int(pause.x) - 35)
	diamond(dx, int(map.position.y) + 8, 6, DARK)
	diamond(dx, int(map.position.y) + 8, 5, mission.color())

func _pad() -> void:
	var engaged := _stick_id >= 0
	var p := _stick_origin if engaged else stick_home
	var sprint := _stick.length() >= 0.84 and not _duck
	var thumb := p + _stick * 26
	var ink := ORANGE if sprint else CHALK
	draw_circle(p, 38, Color(COAL, 0.24), true, -1.0, true)
	draw_arc(p, 38, 0, TAU, 64, Color(ink, 0.86 if engaged else 0.58), 0.95, true)
	if engaged:
		draw_line(p, thumb, Color(ink, 0.25), 19, true)
	draw_circle(thumb, 15, Color(SHADE, 0.58), true, -1.0, true)
	draw_circle(thumb, 14, Color(ink, 0.95 if engaged else 0.72), true, -1.0, true)
	if sprint:
		for i in 2:
			stroke(p + Vector2(0, -44 - 5 * i), [Vector2(-6, 2), Vector2(0, -1), Vector2(6, 2)], ORANGE, 2.0)

func _disc(at: Vector2, radius: float, down := false, primary := false) -> Color:
	var fill := ORANGE if down else Color(COAL, 0.64 if primary else 0.55)
	draw_circle(at, radius, fill, true, -1.0, true)
	if not down:
		draw_arc(at, radius, 0, TAU, 52, ORANGE if primary else Color(CHALK, 0.49), 1.15 if primary else 0.73, true)
	return COAL if down else (ORANGE if primary else CHALK)

func _trigger_icon() -> void:
	var color := _disc(fire, 26.0, _fire_id >= 0 or _trigger, true)
	# A tilted round, visually different from the sight's four fine ticks.
	var path := PackedVector2Array([Vector2(-4, 7), Vector2(-4, -3), Vector2(-3, -5),
		Vector2(-3, -8), Vector2(-1.6, -11), Vector2(0, -13), Vector2(1.6,-11),
		Vector2(3, -8), Vector2(3, -5), Vector2(4, -3), Vector2(4, 7)])
	for i in path.size():
		path[i] = fire + path[i].rotated(PI / 4.0) * 0.88
	draw_colored_polygon(path, color)
	for i in 2:
		var base := fire + Vector2(-1, 1) * (5.8 + i * 1.9)
		draw_line(base - Vector2(2.6, 2.6), base + Vector2(2.6, 2.6), color, 1.45, true)

func _scope_icon() -> void:
	var color := _disc(aim_button, 18, _aiming())
	draw_arc(aim_button, 7.7, 0, TAU, 36, color, 1.65, true)
	draw_circle(aim_button, 1.1, color, true, -1.0, true)
	for i in 4:
		var dir := Vector2.RIGHT.rotated(i * PI / 2)
		draw_line(aim_button + dir * 4.0, aim_button + dir * 11.6, color, 1.7, true)

func _interact_button(hint: int) -> void:
	# Campaign items are collected automatically. Only doors, grilles and
	# consoles need a press. Light the control when the action is in reach.
	var ink := _disc(jump, 18, _jump, hint in [Hint.DOOR, Hint.GRATE, Hint.SWITCH])
	match hint:
		Hint.LOCKED:
			draw_arc(jump - Vector2(0, 3), 5, PI, TAU, 20, ink, 1.8, true)
			draw_rect(Rect2(jump - Vector2(7, 3), Vector2(14, 11)), ink, false, 1.7, true)
			draw_line(jump + Vector2(0, 1), jump + Vector2(0, 5), ink, 2, true)
		Hint.SWITCH:
			draw_arc(jump + Vector2(0, 1), 8, -PI * 0.32, PI * 1.32, 26, ink, 2.1, true)
			draw_line(jump - Vector2(0, 10), jump, ink, 2.1, true)
		Hint.DOOR:
			stroke(jump, [Vector2(-7, 9), Vector2(-7, -9), Vector2(7, -9), Vector2(7, 9)], ink)
			stroke(jump, [Vector2(-7, -9), Vector2(2, -5), Vector2(2, 10), Vector2(-7, 9)], ink)
			draw_circle(jump + Vector2(-1, 2), 1.3, ink, true, -1, true)
		Hint.GRATE:
			draw_rect(Rect2(jump - Vector2(8, 8), Vector2(16, 16)), ink, false, 1.6, true)
			for x in [-4, 0, 4]:
				draw_line(jump + Vector2(x, -7), jump + Vector2(x, 7), ink, 1.5, true)
		_:
			# Pointing hand, muted until the player faces a nearby control.
			ink.a *= 0.72
			stroke(jump, [Vector2(-5, 9), Vector2(-10, 1), Vector2(-8, -1), Vector2(-4, 2),
					Vector2(-4, -9), Vector2(-2, -11), Vector2(0, -9), Vector2(0, -3),
					Vector2(7, -1), Vector2(9, 2), Vector2(7, 9), Vector2(-5, 9)], ink, 1.6)

func _jump_button() -> void:
	if not game.combat.practice:
		_interact_button(game.get("mission").hint)
		return
	var ink := _disc(jump, 18, _jump)
	stroke(jump, [Vector2(-7, -1), Vector2(0, -8), Vector2(7, -1)], ink, 2.4)
	draw_line(jump + Vector2(0, -7), jump + Vector2(0, 5), ink, 2.6, true)
	draw_line(jump + Vector2(-7, 8), jump + Vector2(7, 8), ink, 1.65, true)

func _crouch_icon() -> void:
	var ink := _disc(duck, 18, _duck)
	draw_circle(duck + Vector2(2.7, -7.6), 2.9, ink, true, -1.0, true)
	stroke(duck, [Vector2(-4, 4), Vector2(0, -4)], ink, 4.0)
	stroke(duck, [Vector2(0,-3), Vector2(4,0), Vector2(9,-1)], ink, 2.0)
	stroke(duck, [Vector2(-10, 8), Vector2(-2, 8), Vector2(-4, 3), Vector2(5, 3), Vector2(7, 9)], ink, 2.45)

func _reload_icon() -> void:
	var runner := dust.runner
	var ink := _disc(reload_button, 18, runner.reload_ticks > 0)
	if runner.ammo() <= GunsHUD.capacity(runner.weapon) / 6 and not runner.reload_ticks:
		ink = DANGER
	draw_arc(reload_button, 8.3, PI * 0.08, PI * 1.76, 36, ink, 2.35, true)
	var tip := reload_button + Vector2(8.9, -2.6)
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7.2, -1.5), tip + Vector2(-1, -7.3)]), ink)
