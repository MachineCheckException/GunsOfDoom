extends "res://logic/first_person.gd"
## Practice, duels and two teams share movement and camera code.
## The host owns the match clock, health, score, deaths and spawn locations.
const Trails = preload("res://logic/tracers.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
const ArenaLink = preload("res://logic/arena_link.gd")
const BotMatch = preload("res://logic/bot_match.gd")
const Footsteps = preload("res://logic/footsteps.gd")
const Operator = preload("res://logic/rival.gd")
const HitZones = preload("res://logic/hit_zones.gd")
const Options = preload("res://logic/arena_options.gd")
const SettingsPanel = preload("res://logic/settings_panel.gd")
const HudEditor = preload("res://logic/hud_editor.gd")
const ArmoryPanel = preload("res://logic/armory_panel.gd")
const DuelPanel = preload("res://logic/duel_panel.gd")
const PartyScreen = preload("res://logic/party_screen.gd")
const PartyRules = preload("res://logic/party_rules.gd")
const RoomDirectory = preload("res://logic/room_directory.gd")
const ReturnWindow = preload("res://logic/return_window.gd")
const Layout = preload("res://logic/arena_layout.gd")
const RangeSession = preload("res://logic/range_session.gd")
const FRIEND_SEARCH := -3
const FrontMenu = preload("res://logic/front_menu.gd")
const LanRoom = preload("res://logic/lan_room.gd")
const DEFAULT_HOST := "192.168.0.31"
const DEFAULT_PORT := 31820
const ADDRESS_FILE := "user://deathmatch.cfg"
const CALLSIGNS := ["TIDE", "EMBER"]
const TEAM_NAMES := ["RED", "YELLOW"]
const TEAM_LABELS := ["КРАСНЫЕ", "ЖЁЛТЫЕ"]

@onready var runner: Runner = $Player
@onready var spawn: Marker3D = $Start
@onready var duel: DuelPanel = $Interface/Deathmatch
var arena := ArenaLink.new()
var recovery := ReturnWindow.new()
var directory := RoomDirectory.new()
var invite := ""
var _remote_room := false
var _room_host := ""
var _room_port := 0
var layout := Layout.new()
var range_session := RangeSession.new()
var _equip_on_sync := 0
var ground_view := preload("res://logic/ground_view.gd").new()
var assist := preload("res://logic/trigger_assist.gd").new()
var callouts := preload("res://logic/team_signals.gd").new()
var last_duel := preload("res://logic/last_duel.gd").new()
var highlights := preload("res://logic/highlights.gd").new()
var spectator := preload("res://logic/spectator.gd").new()
var action := preload("res://logic/context_action.gd").new()
var trade_hint := preload("res://logic/trade_hint.gd").new()
var race_step := 0
var race_points := 0
var race_position := 1
var front := FrontMenu.new()
var party := PartyScreen.new()
var friends := false
var _nick := ""
var _board_from := Mode.PLAY
var _lobby := LanRoom.new()
var _title_camera := Camera3D.new()
var _panel_from := Mode.PAUSE
var _finding_side := -2
var _retry_default := false
var _explicit_host := false
var armory := ArmoryPanel.new()
var objective_models := preload("res://logic/objective_models.gd").new()
var control_ring := preload("res://logic/control_ring.gd").new()
var equipment := preload("res://logic/loadout_devices.gd").new()
var options := Options.new()
var settings := SettingsPanel.new()
var editor := HudEditor.new()
var _settings_from := Mode.PAUSE
var _previous_fps := 0
var _previous_scale := 1.0
var _previous_msaa := Viewport.MSAA_DISABLED
var hit_zone := HitZones.BODY
var hit_damage := 0
var hit_shield := 0
var restore_aim := true
var ads_sensitivity := 1.0
var show_damage := true
var show_direction := true
var hit_time := 0
var income_ticks := 0
var income_reason := -1
var income_amount := 0
var frag_label := ""
var _right_held := false
var incoming := Vector2.ZERO
var incoming_ticks := 0
var scope_range := 0
var defeat_detail := ""
var review := preload("res://logic/death_review.gd").new()
var _shot_weapon := PackedByteArray()
var _awaiting_weapon := 0
var _buy_deadline := 0
var _buy_confirmed := false
var trails := Trails.new()
var _barrels: Array[Dictionary] = []
var avatars: Dictionary[int, Operator] = {}
var _steps: Dictionary[int, Footsteps] = {}
var rival
var hands
var connecting := false
var online := false
var bot_mode := false
var bot_match: BotMatch
var local_team := -1
var team_mode: bool:
	get:
		return local_team >= 0
var team_scores: Array[int] = [0, 0]
var local_slot := -1
var peers: Array = []
var life := -1
var respawn := 0.0
var kills := 0
var deaths := 0
var rival_kills := 0
var server_address := DEFAULT_HOST
var server_port := DEFAULT_PORT
var _scale_mode: Window.ContentScaleMode
var _window_title: String
var _save_address := false

func _ready() -> void:
	_previous_fps = Engine.max_fps
	_previous_scale = get_viewport().scaling_3d_scale
	_previous_msaa = get_viewport().msaa_3d
	configure()
	_shot_weapon.resize(ArenaLink.Wire.TEAM_SLOTS)
	_window_title = get_window().title
	get_window().title = "Dusk Relay  /  Dust II"
	_scale_mode = get_window().content_scale_mode
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_viewport().audio_listener_enable_3d = true
	add_child(layout)
	runner.mantle.blocked = _mantle_blocked
	add_child(range_session)
	range_session.armory_requested.connect(open_armory)
	range_session.impact.connect(_range_impact)
	add_child(objective_models)
	add_child(control_ring)
	add_child(ground_view)
	arena.ground_list.connect(ground_view.refresh)
	arena.equipped.connect(func(which: int): _equip_on_sync = which)
	action.mobile = mobile
	$Interface.add_child(action)
	spectator.name = "Spectator"
	$Interface.add_child(spectator)
	add_child(last_duel)
	$Interface.add_child(highlights)
	highlights.bind(self)
	$Interface.add_child(callouts)
	callouts.bind(self)
	callouts.requested.connect(arena.mark)
	arena.mark_received.connect(callouts.receive)
	action.use.connect(_use_context)
	arena.trade_received.connect(trade_hint.receive)
	arena.name = "Arena"
	add_child(arena)
	arena.joined.connect(_joined)
	arena.lost.connect(_lost)
	arena.snapshot.connect(_snapshot)
	arena.volley.connect(_volley)
	trails.name = "Tracers"
	add_child(trails)
	arena.impact.connect(_hurt)
	arena.receipt.connect(_receipt)
	arena.income.connect(_income)
	equipment.bind(self, $Interface)
	armory.name = "Armory"
	armory.hide()
	$Interface.add_child(armory)
	armory.selected.connect(select_weapon)
	armory.canceled.connect(_close_armory)
	settings.name = "Settings"
	settings.hide()
	$Interface.add_child(settings)
	settings.closed.connect(_close_settings)
	settings.edit_hud.connect(edit_controls)
	editor.name = "HudEditor"
	editor.hide()
	$Interface.add_child(editor)
	editor.closed.connect(_finish_edit)
	options.bind(self)
	front.name = "FrontMenu"
	front.hide()
	$Interface.add_child(front)
	front.chosen.connect(_menu_choice)
	party.name = "Friends"
	party.hide()
	$Interface.add_child(party)
	add_child(directory)
	directory.allocated.connect(_allocated)
	directory.refused.connect(_internet_error)
	party.gate.internet.connect(_request_room)
	party.requested.connect(_find_friends)
	party.action.connect(_room_action)
	arena.room_updated.connect(_room_updated)
	arena.room_notice.connect(func(message: String):
		if online and friends and mode == Mode.PLAY:
			toast(message, 65)
		else:
			party.notice(message))
	arena.awaiting_host.connect(func(): party.wait_for("Ожидаем решения ведущего…"))
	arena.applications.connect(party.lobby.set_requests)
	_title_camera.name = "TitleView"
	_title_camera.fov = 59.0
	add_child(_title_camera)
	_title_camera.position = Vector3(36.5, 6.1, -22.0)
	_title_camera.look_at(Vector3(29.5, 2.5, -42.0))
	_lobby.name = "LanRoom"
	add_child(_lobby)
	_lobby.found.connect(_room_found)
	duel.team_requested.connect(_request_team)
	duel.canceled.connect(_close_panel)
	rival = Operator.new()
	rival.name = "Rival"
	add_child(rival)
	rival.clear()
	hands = load("res://logic/view_weapon.gd").new()
	hands.name = "Hands"
	runner.camera.add_child(hands)
	hands.bind_collection(highlights.personal)
	front.begin()
	reset(Mode.TITLE)
	if automated:
		return
	var config := ConfigFile.new()
	if DisplayServer.get_name() != "headless" and config.load(ADDRESS_FILE) == OK:
		var saved := str(config.get_value("match", "address", ""))
		var port: Variant = config.get_value("match", "port", DEFAULT_PORT)
		if saved.count(".") == 3 and saved.is_valid_ip_address():
			server_address = saved
			server_port = port if port is int and port > 0 and port <= 65535 else DEFAULT_PORT
	# Explicit developer launch flags apply once. Returning from a campaign
	# or opening the app normally always lands on the same three buttons.
	if get_tree().has_meta("dust_started"):
		return
	get_tree().set_meta("dust_started", true)
	var args := OS.get_cmdline_user_args()
	var at := args.find("--connect")
	var index := args.find("--port")
	if index >= 0 and index + 1 < args.size():
		server_port = int(args[index + 1])
		_explicit_host = true
	if at >= 0 and at + 1 < args.size():
		server_address = args[at + 1]
		_explicit_host = true
	var team_arg := args.find("--team")
	if "--bot" in args:
		begin_bot()
	elif team_arg >= 0:
		var choice := args[team_arg + 1].to_upper() if team_arg + 1 < args.size() else ""
		open_team_panel()
		if choice in TEAM_NAMES:
			_request_team(TEAM_NAMES.find(choice))
	elif at >= 0:
		begin_match(server_address, server_port)
	elif "--range" in args:
		begin_range()
	elif "--dust" in args or "--solo" in args:
		reset()
	elif "--play" in args:
		_menu_choice("campaign")

func _exit_tree() -> void:
	if is_instance_valid(get_window()):
		get_window().content_scale_mode = _scale_mode
		get_window().title = _window_title
		if not automated and DisplayServer.get_name() != "headless":
			Engine.max_fps = _previous_fps
		get_viewport().scaling_3d_scale = _previous_scale
		get_viewport().msaa_3d = _previous_msaa

func set_quality(level: int) -> void:
	layout.set_quality(level)
	range_session.set_quality(level)
	get_viewport().msaa_3d = Viewport.MSAA_2X if level == Options.Quality.HIGH else Viewport.MSAA_DISABLED
	equipment.view.quality = level
	trails.quality = level
	for actor: Operator in avatars.values():
		actor.quality = level

func set_intense_flash(enabled: bool) -> void:
	runner.soft_flash = not enabled
	equipment.view.soft_flash = runner.soft_flash
	if is_instance_valid(range_session.projectiles):
		range_session.projectiles.soft_flash = runner.soft_flash
	for actor: Operator in avatars.values():
		actor.soft_flash = runner.soft_flash

func change_mode(next: Mode) -> void:
	assist.reset()
	equipment.slot.present(0)
	if _finding_side == -1 and next != Mode.PAUSE:
		_cancel_search()
	_right_held = false
	scope_range = 0
	if runner.aim_blend > 0.0:
		runner.clear_aim()
		_refresh_camera()
	super.change_mode(next)
	range_session.set_playing(next == Mode.PLAY)
	if next != Mode.PLAY:
		last_duel.stop()
		if friends:
			arena.hold(false)
		action.dismiss(true)
	var title_view := next in [Mode.TITLE, Mode.FRIENDS] or (next == Mode.NETWORK and _panel_from == Mode.TITLE) \
			or (next in [Mode.SETTINGS, Mode.HUD_EDIT] and _settings_from == Mode.TITLE)
	if title_view:
		_title_camera.make_current()
	elif _title_camera.current:
		runner.camera.make_current()
	if hands:
		hands.visible = not title_view and _show_hands()
	front.visible = next == Mode.TITLE
	party.visible = next in [Mode.FRIENDS, Mode.STANDINGS]
	duel.visible = next == Mode.NETWORK
	armory.visible = next == Mode.ARMORY
	editor.visible = next == Mode.HUD_EDIT
	settings.visible = next == Mode.SETTINGS
	if mobile:
		touch.modulate.a = Options.OPACITY[options.values.opacity] if next == Mode.PLAY else 1.0
	if bot_mode:
		rival.set_process(next == Mode.PLAY)
	spectator.sync(self, _eliminated())
	highlights.sync()
	callouts.sync()

func reset(next := Mode.PLAY) -> void:
	# Restart belongs to solo only. A pause-menu key cannot heal a client.
	if online or connecting:
		return
	ticks = 0
	callouts.reset()
	seconds = 0
	note_time = 0
	income_ticks = 0
	frag_label = ""
	rng.seed = 124679
	sound.stop_all()
	combat.reset()
	trails.reset()
	_barrels.clear()
	_clear_feedback()
	defeat_detail = ""
	_shot_weapon.fill(0)
	if range_session.active and next == Mode.PLAY:
		equipment.reset_treatment()
		range_session.restart()
		_refresh_camera()
		change_mode(next)
		return
	_stop_range()
	runner.reset_inventory(true)
	runner.reset(spawn.position)
	runner.yaw = wrapf(-spawn.rotation.y - PI / 2, -PI, PI)
	runner.pitch = spawn.rotation.x
	_refresh_camera()
	change_mode(next)

func _show_hands() -> bool:
	return runner.hp > 0 and not (friends and local_slot >= 0 and arena.room_state.get("objective", {}).get("wounded", 0) & (1 << local_slot))

func _refresh_camera() -> void:
	runner.update_camera()
	if hands:
		hands.visible = _show_hands()
		if hands.visible:
			hands.pose(runner, seconds, maxi(0, local_slot), local_team)

func scope_active() -> bool:
	return mode == Mode.PLAY and runner.hp > 0 and runner.weapon == 4 and runner.aim_blend >= Ballistics.SCOPE_IN

func _rangefinder() -> void:
	if not scope_active():
		scope_range = 0
		return
	if scope_range and ticks % 7 != 0:
		return
	# Measure the visible line through the glass at 10 Hz. A nearer wall
	# stops the reading. This never contributes damage or moves the aim.
	var origin := runner.camera.global_position
	var ray := -runner.camera.global_transform.basis.z
	var reach := Ballistics.shot_range(4)
	var contact := trace(origin, origin + ray * reach)
	var nearest := reach if contact.is_empty() else origin.distance_to(contact.position)
	if range_session.active:
		nearest = range_session.distance(origin, ray, nearest)
	for other: Operator in avatars.values():
		if not other.alive or (team_mode and other.team == local_team):
			continue
		var pos := other.global_position
		var height := Runner.CROUCHED if other.is_crouched() else Runner.STANDING
		var hit := HitZones.intersect(origin, ray, Vector4(pos.x, pos.y, pos.z, height), other.peek_shift())
		if hit.x >= 0.0:
			nearest = minf(nearest, hit.x)
	scope_range = maxi(1, roundi(nearest)) if nearest < reach else -1

func _menu_choice(action: String) -> void:
	match action:
		"settings": open_settings()
		"exit": _request_exit()
		"friends": open_friends()
		"duel":
			reset()
			open_match_panel()
		"teams": open_team_panel()
		"roam": reset()
		"range": begin_range()
		"bot": begin_bot()
		"campaign": switch_scene("res://scenes/main.tscn")

func begin_range() -> void:
	if online or connecting or friends:
		return
	_clear_round()
	reset()
	$DustII.visible = false
	range_session.start(runner, $Interface)
	equipment.practice()
	_refresh_camera()
	hud.queue_redraw()
	touch.queue_redraw()

func _stop_range() -> void:
	if range_session.active:
		equipment.clear()
		range_session.stop()
		$DustII.visible = true

func _range_impact(amount: int, zone: int, shield: int, lethal: bool) -> void:
	runner.mark = 1.0
	hit_zone = zone
	hit_damage = amount
	hit_shield = shield
	hit_time = 32
	combat.hits += 1
	sound.confirm_hit(zone == HitZones.HEAD, shield == ArenaLink.Wire.SHIELD_BROKEN, lethal)

func return_to_title() -> void:
	_cancel_search()
	if online or connecting or friends:
		arena.leave()
		_clear_match()
	front.begin()
	reset(Mode.TITLE)

func _use_context(kind: StringName, id: int) -> void:
	if kind == &"knife":
		equipment.collect_knife(id)
		return
	if mode != Mode.PLAY or not online or runner.hp <= 0 or connecting:
		return
	if kind == &"objective":
		arena.hold(true)
	elif kind in [&"trade", &"accept"]:
		trade_hint.use(self, kind, id)
	elif kind == &"pickup" and ground_view.items.has(id):
		var gun: int = ground_view.items[id].weapon
		arena.take_from_ground(id, runner.replacement(gun))

func _mantle_blocked(point: Vector3) -> bool:
	for state: Dictionary in peers:
		if state.slot != local_slot and state.hp > 0 and runner.mantle.overlaps(point, state.position):
			return true
	return false

func _nearby() -> void:
	if online and mode == Mode.PLAY and not connecting and runner.hp > 0:
		if friends and preload("res://logic/objective_action.gd").prompt(self, action):
			return
		if trade_hint.prompt(self, action) or equipment.knife_prompt(action) or ground_view.prompt(runner, arena._server_tick, action):
			return
	elif range_session.active and equipment.knife_prompt(action):
		return
	action.dismiss()

func _gamepad_layer() -> Gamepad.Layer:
	if mode == Mode.PLAY:
		if spectator.active or last_duel.active or runner.hp <= 0 or connecting:
			return Gamepad.Layer.WATCH
		if friends:
			return Gamepad.Layer.FRIENDS_PLAY
	if mode == Mode.FRIENDS and party.gate.visible:
		return Gamepad.Layer.ENTRY
	return super._gamepad_layer()

func _route_input(event: InputEvent) -> void:
	if last_duel.handle(event):
		return
	if mode == Mode.PLAY and equipment.slot.handle(event):
		return
	if range_session.handle(event):
		return
	if spectator.handle(event):
		return
	if mode == Mode.PLAY and action.handle(event):
		return
	if callouts.handle(event):
		return
	if friends and _friend_controls(event):
		return
	if mode == Mode.TITLE:
		if event is InputEventKey and event.pressed and not event.echo and KEY_F1 in [event.keycode, event.physical_keycode]:
			open_settings()
		else:
			front.handle(event)
		return
	if mode == Mode.SETTINGS:
		settings.handle(event)
		return
	if mode == Mode.HUD_EDIT:
		editor.handle(event)
		return
	# Block the campaign's right-click weapon cycling in every arena menu.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_right_held = event.pressed and not mobile and mode == Mode.PLAY and not connecting and runner.can_aim()
		return
	if mode == Mode.ARMORY:
		armory.handle(event)
		return
	if mode == Mode.NETWORK:
		duel.handle(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if mode == Mode.PLAY and code == KEY_Q:
			previous_weapon()
			return
		if mode == Mode.PLAY and code >= KEY_1 and code <= KEY_9:
			select_weapon(code - KEY_1 + 1)
			return
		if mode == Mode.PLAY and code == KEY_0:
			select_weapon(10)
			return
		if code == KEY_F1:
			open_settings()
			return
		if code == KEY_M:
			options.change(self, "sound", int(sound.muted))
			return
		if code == KEY_P:
			options.change(self, "palette", int(not indexed))
			return
		if code == KEY_F11 and not mobile:
			options.change(self, "fullscreen", int(DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN))
			return
		if code == KEY_F6:
			options.change(self, "stats", int(not hud.stats_enabled))
			return
		if code == KEY_F4:
			open_team_panel()
			return
		if code == KEY_F3 and not bot_mode:
			begin_bot()
			return
		if code == KEY_F2 and not online and not connecting:
			open_match_panel()
			return
		if mode == Mode.PAUSE and code == KEY_L and (online or connecting):
			leave_match()
			return
	if not mobile and mode == Mode.PAUSE and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		if hud.settings_button.has_point(event.position):
			open_settings()
			return
		if hud.teams_button.has_point(event.position):
			if friends:
				standings()
			else:
				open_team_panel()
			return
		if not bot_mode and not friends and hud.bot_button.has_point(event.position):
			begin_bot()
			return
		if hud.network_button.has_point(event.position):
			if online or connecting:
				leave_match()
			else:
				open_match_panel()
			return
	super._route_input(event)

func take_command(delta := 1.0 / 70.0) -> Command:
	var cmd := super.take_command(delta)
	if runner.one_round and runner.weapon == Ballistics.PISTOL and not runner.ammo():
		cmd.switch_to = Ballistics.BLADE
	# Retain a held button / mobile toggle locally while reloading. The
	# host only sees aim after the magazine is ready. A release always wins.
	cmd.aim = (cmd.aim or _right_held) and runner.reload_ticks == 0
	if options.values.peek and cmd.aim:
		cmd.peek = mobile or Input.is_key_pressed(KEY_ALT)
		if cmd.peek and not mobile:
			cmd.move.y *= 0.4
	# Keep the same screen-space sensitivity through the entire focus pull.
	# Server, replay and AI commands already carry the final view angles.
	cmd.look *= lerpf(1.0, ads_sensitivity, runner.aim_blend) / runner.magnification()
	if mobile:
		cmd.look += touch.gyro_look(cmd.aim) / runner.magnification()
	return cmd

func _focus_lost() -> void:
	if friends:
		arena.hold(false)
	action.dismiss(true)
	if mode in [Mode.HUD_EDIT, Mode.SETTINGS]:
		change_mode(Mode.TITLE if _settings_from == Mode.TITLE else Mode.PAUSE)
	elif mode == Mode.TITLE:
		front.begin(front.modes)
	elif mode == Mode.NETWORK:
		duel.edit(duel.message)
	else:
		super._focus_lost()

func navigate_back() -> void:
	if mode in [Mode.FRIENDS, Mode.STANDINGS]:
		party.back(mode == Mode.STANDINGS)
	elif mode == Mode.TITLE and front.modes:
		front.begin()
	elif mode == Mode.SETTINGS:
		if not settings.collection.back():
			_close_settings()
	elif mode == Mode.HUD_EDIT:
		editor.cancel()
	elif mode == Mode.ARMORY:
		if not armory.cancel_replacement():
			_close_armory()
	elif mode == Mode.NETWORK:
		_close_panel()
	else:
		super.navigate_back()

func play_key(key: int) -> void:
	if key == KEY_SPACE:
		_pending.jump = true
	elif key == KEY_R:
		request_reload()
	elif key == KEY_B:
		open_armory()


func request_reload() -> void:
	if mode == Mode.PLAY and runner.hp > 0 and not connecting and not runner.one_round:
		_pending.reload = true

func _sync_armory() -> void:
	armory.free_roam = not online
	armory.allowed_mask = PartyRules.available(arena.room_state.get("rules", {})) if friends else Ballistics.SHOP_MASK
	armory.free_prices = friends and PartyRules.training(arena.room_state.get("rules", {}))
	armory.shields = not friends or arena.room_state.get("rules", {}).get("shields", true)
	armory.single_primary = friends and PartyRules.single_primary(arena.room_state.get("rules", {}))
	runner.single_primary = armory.single_primary
	armory.left_handed = mobile and touch.stick_home.x >= touch.center.x
	armory.current_weapon = runner.weapon
	armory.credits = runner.credits
	armory.owned_mask = runner.owned_mask
	armory.armor = runner.armor
	equipment.menu()

func open_settings() -> void:
	if mode not in [Mode.TITLE, Mode.PLAY, Mode.PAUSE]:
		return
	_settings_from = mode
	options.values.stats = int(hud.stats_enabled)
	settings.begin(self)
	change_mode(Mode.SETTINGS)

func _close_settings() -> void:
	change_mode(_settings_from)

func edit_controls() -> void:
	if mode == Mode.SETTINGS:
		change_mode(Mode.HUD_EDIT)
		editor.begin(touch)

func _finish_edit() -> void:
	change_mode(Mode.SETTINGS)

func shop_enabled() -> bool:
	if not friends:
		return true
	var rules: Dictionary = arena.room_state.get("rules", {})
	if PartyRules.charge(rules):
		var objective: Dictionary = arena.room_state.get("objective", {})
		return objective.get("stage", -1) == 0 and objective.get("until", 0) > arena._server_tick
	if PartyRules.scenario(rules) == PartyRules.SURVIVAL:
		var task: Dictionary = arena.room_state.get("objective", {})
		return task.get("total", -1) == 0 and task.get("until", 0) > arena._server_tick
	return PartyRules.shop_enabled(rules)

func open_armory() -> void:
	if mode != Mode.PLAY or runner.hp <= 0 or connecting or _awaiting_weapon or not shop_enabled():
		return
	_sync_armory()
	change_mode(Mode.ARMORY)

func _close_armory() -> void:
	if mode == Mode.ARMORY:
		change_mode(Mode.PLAY)

func previous_weapon() -> void:
	if mode == Mode.PLAY and not connecting and runner.hp > 0 and not _awaiting_weapon:
		var which := runner.previous_weapon()
		if which:
			select_weapon(which)

func select_weapon(which: int) -> void:
	if mode not in [Mode.PLAY, Mode.ARMORY] or runner.hp <= 0 or connecting or not Ballistics.valid_item(which):
		return
	if runner.has_weapon(which):
		_close_armory()
		_pending.switch_to = which
		return
	if not shop_enabled():
		return
	if mode != Mode.ARMORY:
		# A shortcut for a locked gun brings up the price. It never spends.
		open_armory()
		if mode == Mode.ARMORY:
			armory.focus_weapon(which)
		return
	if not online:
		if runner.purchase(which, true):
			_close_armory()
			toast("Вы взяли " + _item_title(which), 65)
		return
	if _awaiting_weapon or (not armory.free_prices and runner.credits < Ballistics.price(which)):
		return
	var replacing := runner.replacement(which) if armory.single_primary else -1
	var sent := bot_match.buy(bot_match.fighters[1], ArenaLink.Wire.buy(life, which)) if bot_mode else arena.buy_weapon(which, replacing)
	_close_armory()
	if sent:
		_awaiting_weapon = which
		_buy_confirmed = false
		_buy_deadline = ticks + 140
		toast("Покупка…", 140)
		if bot_mode:
			_receipt(which, true)
	else:
		toast("Покупка отклонена", 90)

func _item_title(which: int) -> String:
	return Ballistics.weapon_name(which) if Ballistics.valid_weapon(which) else Ballistics.item_name(which).to_lower()

func _income(reason: int, amount: int) -> void:
	# Presentation only. Inventory reconciliation is the sole source of
	# money for purchases, even if a receipt beats its snapshot.
	if not online:
		return
	income_amount = amount
	income_reason = reason
	income_ticks = 91

func _receipt(item: int, granted: bool) -> void:
	# Reliable replies are ordered. A rejected duplicate may arrive before
	# the first inventory snapshot, but cannot undo the successful order.
	if _awaiting_weapon != item or _buy_confirmed:
		return
	_buy_confirmed = granted
	if not granted:
		_awaiting_weapon = 0
		toast("Покупка отклонена", 90)
	elif Ballistics.shield_capacity(item) > 0:
		_awaiting_weapon = 0
		toast("Вы купили " + _item_title(item), 65)
	# Equip weapons only when the authoritative inventory arrives.

func _release_aim() -> void:
	_right_held = false
	gamepad.aiming = false
	if mobile:
		touch.cancel_aim()

func waiting_for_aim() -> bool:
	return restore_aim and runner.reload_ticks > 0 and (_right_held or gamepad.aiming or (mobile and touch.aim_requested()))

func _clear_feedback() -> void:
	_equip_on_sync = 0
	_right_held = false
	incoming = Vector2.ZERO
	incoming_ticks = 0
	scope_range = 0
	_awaiting_weapon = 0
	hit_zone = HitZones.BODY
	hit_damage = 0
	hit_shield = 0
	hit_time = 0
	frag_label = ""

func open_friends() -> void:
	if online or connecting:
		return
	friends = true
	party.entry(not automated and DisplayServer.get_name() != "headless")
	change_mode(Mode.FRIENDS)

func _request_room(nick: String, code: String) -> void:
	if not friends or connecting or not arena.room_state.is_empty():
		return
	_cancel_search()
	_remote_room = true
	_save_address = false
	connecting = true
	_nick = nick
	party.wait_for("Создаём комнату…" if code.is_empty() else "Ищем комнату…")
	directory.open(RoomDirectory.ENDPOINT, code)

func _allocated(code: String, host: String, port: int, ticket: PackedByteArray) -> void:
	if not _remote_room or not connecting:
		return
	invite = code
	party.lobby.set_invite(code)
	_room_host = host
	_room_port = port
	party.wait_for("Подключаемся к комнате…")
	if arena.join_friends(host, port, _nick, ticket) != OK:
		_internet_error("unavailable")

func _internet_error(reason: String) -> void:
	if not _remote_room:
		return
	_clear_match()
	friends = true
	reset(Mode.FRIENDS)
	party._show_page(party.gate)
	party.gate.internet_error(reason)

func _find_friends(nick: String) -> void:
	if not friends or connecting or not arena.room_state.is_empty():
		return
	_nick = nick
	connecting = true
	_finding_side = FRIEND_SEARCH
	party.wait_for("Поиск сервера…")
	if automated or _explicit_host:
		_room_found(server_address, server_port)
	else:
		_lobby.locate(server_address, server_port)

func _join_friends(host: String, port: int) -> void:
	server_address = host
	server_port = port
	connecting = true
	party.wait_for("Подключение к серверу…")
	if arena.join_friends(host, port, _nick) != OK:
		_lost("SERVER UNAVAILABLE")

func _room_action(what: String, args: Dictionary) -> void:
	if not friends:
		return
	match what:
		"leave":
			leave_friends()
		"close":
			if mode == Mode.STANDINGS:
				change_mode(_board_from)
		_:
			if not arena.room_action(what, args):
				party.notice("Проверьте правила матча")

func leave_friends() -> void:
	arena.leave()
	_clear_match()
	front.begin(true)
	reset(Mode.TITLE)

func standings() -> void:
	if friends and online and mode in [Mode.PLAY, Mode.PAUSE]:
		_board_from = mode
		party.show_room(arena.room_state, true)
		change_mode(Mode.STANDINGS)

func _room_updated(state: Dictionary) -> void:
	if not friends:
		return
	recovery.clear()
	if state.phase == PartyRules.LIVE:
		local_team = arena._team
	callouts.sync()
	if state.phase == PartyRules.LIVE:
		if state.get("objective", {}).get("sides", false):
			for member: Dictionary in peers:
				member.team = int(bool(state.objective.yellow & (1 << member.slot)))
		race_step = PartyRules.race_step(state.rules)
		if race_step:
			race_points = PartyRules.player(state, arena._member).get("progress", 0)
			race_position = 1
			for member: Dictionary in state.players:
				race_position += int(member.progress > race_points)
		if online:
			if not shop_enabled():
				_close_armory()
			if state.has("bracket"):
				party.board.bracket.watch(self,state)
			spectator.sync(self, _eliminated())
			if mode == Mode.STANDINGS:
				party.show_room(state, true)
			hud.queue_redraw()
			return
		var region := PartyRules.arena(state.rules)
		if layout.arena != region:
			$DustII.visible = not Layout.original(region)
			layout.configure(region, true)
			runner.world_mask(Layout.mask(region))
		equipment.field.join(self, state.rules, equipment.slot)
		local_team = arena._team
		connecting = true
	elif online:
		_clear_round()
		reset(Mode.FRIENDS)
	else:
		connecting = false
	party.show_room(state, false)
	if mode != Mode.FRIENDS:
		change_mode(Mode.FRIENDS)
	if state.phase == PartyRules.COUNTDOWN and state.rules.mode == PartyRules.TEAMS:
		Operator.prepare_teams()

func _wait_to_return(now: int) -> void:
	var remaining := recovery.remaining(now)
	if remaining <= 0:
		arena.leave()
		_room_failed("RETURN EXPIRED")
		return
	if recovery.shown != remaining:
		recovery.shown = remaining
		party.wait_for("Восстанавливаем связь · %d с" % remaining)
	if arena._peer == null and recovery.due(now):
		var endpoint := _room_host if _remote_room else server_address
		var port := _room_port if _remote_room else server_port
		arena.resume_friends(endpoint, port, _nick, recovery.packet)

func _interrupted() -> void:
	var now := Time.get_ticks_msec()
	if not recovery.active():
		_clear_round()
		_release_aim()
		touch.release_all()
		reset(Mode.FRIENDS)
		_retry_default = false
		connecting = true
	recovery.start(arena.interrupted, now)
	_wait_to_return(now)

func _room_failed(reason: String) -> void:
	if _remote_room:
		var message := {"MATCH IN PROGRESS": "busy", "LOBBY FULL": "full", "BAD TICKET": "closed",
			"VERSION MISMATCH": "Обновите игру и сервер", "RETURN EXPIRED": "Время возврата истекло",
			"DENIED": "Ведущий отклонил заявку", "BAD NAME": "Проверьте ник"}
		_internet_error(message.get(reason, "unavailable"))
		return
	var retry := _retry_default and connecting and reason in ["NO CONNECTION", "SERVER TIMED OUT", "SERVER UNAVAILABLE"]
	_clear_match()
	friends = true
	reset(Mode.FRIENDS)
	if retry:
		_save_address = true
		_join_friends(DEFAULT_HOST, DEFAULT_PORT)
		return
	var errors := {"MATCH IN PROGRESS": "Матч уже идёт. Дождитесь лобби",
			"LOBBY FULL": "В лобби нет мест", "VERSION MISMATCH": "Обновите игру и сервер",
			"RETURN EXPIRED": "Время возврата истекло. Войдите в лобби заново",
			"BAD NAME": "Проверьте ник", "SERVER DISCONNECTED": "Связь с сервером потеряна"}
	party.entry(not automated and DisplayServer.get_name() != "headless", errors.get(reason, "Сервер недоступен. Проверьте Wi-Fi"))

func _friend_controls(event: InputEvent) -> bool:
	if mode in [Mode.FRIENDS, Mode.STANDINGS]:
		if mode == Mode.STANDINGS and event is InputEventKey and event.pressed and not event.echo \
				and KEY_TAB in [event.keycode, event.physical_keycode]:
			_room_action("close", {})
		else:
			party.handle(event)
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code in [KEY_F3, KEY_F4]:
			return true
		if code == KEY_T and mode == Mode.PLAY and arena.room_state.has("bracket"):
			standings()
			party.board.bracket.open()
			return true
		if code == KEY_TAB and mode in [Mode.PAUSE, Mode.PLAY]:
			standings()
			return true
		if code == KEY_G and mode in [Mode.PLAY, Mode.MAP]:
			change_mode(Mode.MAP if mode == Mode.PLAY else Mode.PLAY)
			return true
	return false

func open_match_panel() -> void:
	if not online and not connecting:
		_request_team(-1)

func open_team_panel() -> void:
	_panel_from = Mode.TITLE if mode == Mode.TITLE else Mode.PAUSE
	duel.edit()
	change_mode(Mode.NETWORK)

func net_stats() -> Dictionary:
	return arena.net_stats()

func _cancel_search() -> void:
	_finding_side = -2
	_lobby.stop()
	_retry_default = false

func _close_panel() -> void:
	_cancel_search()
	if connecting and _save_address:
		arena.leave()
		_clear_match()
	change_mode(_panel_from)

func _request_team(team: int) -> void:
	if _finding_side != -2 or team not in [-1, 0, 1]:
		return
	if connecting and _save_address:
		return
	if online and not bot_mode and local_team == team:
		change_mode(Mode.PLAY)
		return
	if online or connecting:
		leave_match()
	_finding_side = team
	if automated or _explicit_host:
		_room_found(server_address, server_port)
		return
	if team >= 0:
		change_mode(Mode.NETWORK)
		duel.edit(DuelPanel.SEARCHING)
	else:
		change_mode(Mode.PAUSE)
	_lobby.locate(server_address, server_port)

func _room_found(host: String, port: int) -> void:
	if _finding_side == -2:
		return
	var team := _finding_side
	_finding_side = -2
	_retry_default = not automated and not _explicit_host and (host != DEFAULT_HOST or port != DEFAULT_PORT)
	_save_address = true
	if team == FRIEND_SEARCH:
		_join_friends(host, port)
	else:
		begin_match(host, port, team)

func begin_bot() -> void:
	if bot_mode:
		return
	if online or connecting:
		leave_match()
	_stop_range()
	reset()
	bot_mode = true
	connecting = true
	bot_match = BotMatch.new()
	bot_match.name = "PracticeMatch"
	add_child(bot_match)
	bot_match.packet.connect(arena._receive)
	bot_match.start()
	runner.camera.make_current()

func begin_match(host: String, port := DEFAULT_PORT, team := -1) -> Error:
	if online or connecting:
		return ERR_ALREADY_IN_USE
	if team not in [-1, 0, 1]:
		return ERR_INVALID_PARAMETER
	if range_session.active:
		_stop_range()
		reset(mode)
	if team >= 0:
		Operator.prepare_teams()
	server_address = host
	server_port = port
	local_team = team
	connecting = true
	note_time = 0
	if mode == Mode.NETWORK and _save_address and not automated:
		duel.edit(DuelPanel.CONNECTING)
	else:
		change_mode(Mode.PLAY)
	print("Deathmatch joining ", host, ":", port, " team=", team)
	var error := arena.join_server(host, port, team)
	if error != OK and connecting:
		_lost("SERVER UNAVAILABLE")
	return error

func _joined(slot: int) -> void:
	if connecting:
		local_slot = slot

func _lost(reason: String) -> void:
	if friends:
		if (recovery.active() or not arena.interrupted.is_empty()) and reason in ["SERVER DISCONNECTED", "SERVER TIMED OUT", "NO CONNECTION"]:
			_interrupted()
			return
		_room_failed(reason)
		return
	if not (online or connecting):
		return
	print("Deathmatch disconnected: ", reason)
	var retry := _retry_default and connecting and reason in ["NO CONNECTION", "SERVER TIMED OUT", "SERVER UNAVAILABLE"]
	var in_menu := mode == Mode.NETWORK and _save_address
	var side := local_team
	_clear_match()
	if retry:
		_retry_default = false
		_save_address = true
		begin_match(DEFAULT_HOST, DEFAULT_PORT, side)
	else:
		var errors := {"TEAM FULL": "Команда заполнена", "ROOM FULL": "Оба места в дуэли заняты",
			"VERSION MISMATCH": "Обновите игру и сервер", "SERVER DISCONNECTED": "Связь с сервером потеряна"}
		var message: String = errors.get(reason, "Сервер недоступен")
		if in_menu:
			duel.edit(message)
		else:
			toast(message, 280)

func leave_match() -> void:
	if friends:
		leave_friends()
		return
	if not (online or connecting):
		return
	arena.leave()
	_clear_match()
	change_mode(Mode.PLAY)
	toast("Свободная игра", 80)

func _clear_match() -> void:
	directory.cancel()
	if _remote_room:
		party.lobby.set_invite("")
		_remote_room = false
		invite = ""
		_room_host = ""
		_room_port = 0
	recovery.clear()
	_cancel_search()
	var was_online := online
	var in_party := friends
	friends = false
	_clear_round()
	if was_online and not in_party:
		reset(mode if mode in [Mode.PLAY, Mode.NETWORK] else Mode.PAUSE)

func trace(a: Vector3, b: Vector3) -> Dictionary:
	var mask := RangeSession.MASK if range_session.active else equipment.field.mask(layout.arena)
	return world.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, mask))

func _clear_round() -> void:
	objective_models.clear()
	control_ring.hide()
	equipment.clear()
	assist.reset()
	_stop_range()
	trade_hint.clear()
	highlights.reset()
	callouts.reset()
	review.reset()
	spectator.stop()
	action.dismiss(true)
	ground_view.clear()
	runner.single_primary = false
	race_step = 0
	race_points = 0
	race_position = 1
	if layout.arena != Layout.FULL:
		layout.configure(Layout.FULL, false)
		$DustII.visible = true
		runner.world_mask(Layout.mask(Layout.FULL))
	if mode == Mode.HUD_EDIT:
		editor.cancel()
	if bot_match:
		bot_match.packet.disconnect(arena._receive)
		bot_match.queue_free()
		bot_match = null
	bot_mode = false
	sound.team_mix = false
	online = false
	connecting = false
	_save_address = false
	local_slot = -1
	local_team = -1
	runner.steps.heavy = false
	team_scores.fill(0)
	life = -1
	respawn = 0
	income_ticks = 0
	frag_label = ""
	kills = 0
	deaths = 0
	rival_kills = 0
	peers = []
	for actor: Operator in avatars.values():
		if actor != rival:
			actor.clear()
			actor.queue_free()
	avatars.clear()
	_steps.clear()
	rival.clear()
	touch.queue_redraw()
	hud.queue_redraw()

func _eliminated() -> bool:
	if friends and local_slot >= 0 and arena.room_state.get("objective", {}).get("out", 0) & (1 << local_slot):
		return true
	return friends and runner.hp <= 0 and deaths >= PartyRules.LIVES \
			and PartyRules.chamber(arena.room_state.get("rules", {}))

func _snapshot(states: Array) -> void:
	if local_slot < 0:
		return
	var current: Dictionary = {}
	for state: Dictionary in states:
		if state.slot == local_slot:
			current = state
			break
	if current.is_empty():
		return
	var first := not online
	var had_opponent := peers.size() == 2
	peers = states
	if team_mode:
		team_scores.assign(arena.team_scores)
	if first:
		online = true
		callouts.sync()
		_retry_default = false
		if friends or (_save_address and mode == Mode.NETWORK):
			change_mode(Mode.PLAY)
		sound.team_mix = team_mode or friends
		connecting = false
		combat.reset()
		trails.reset()
		if friends:
			print("FRIENDS PLAY slot=", local_slot, " roster=", peers.size())
			var rules: Dictionary = arena.room_state.rules
			var scenario := PartyRules.scenario(rules)
			if race_step:
				toast("Mid   ·   %s на оружие" % ("1 убийство" if race_step == 1 else "2 убийства"), 148)
			elif scenario:
				toast(PartyRules.title(scenario) + ("   ·   до %d" % rules.limit if rules.limit else ""), 148)
			else:
				toast("Таблица по нажатию на счёт" if mobile else "Tab    Таблица       G    Карта", 119)
		elif bot_mode:
			print("Practice duel ready / VS BOT")
		elif team_mode:
			print("Teams joined ", TEAM_NAMES[local_team], " slot=", local_slot, " roster=", peers.size())
			toast("Вы играете за красных" if local_team == 0 else "Вы играете за жёлтых", 82)
		else:
			print("Deathmatch joined ", CALLSIGNS[local_slot], " on ", server_address, ":", server_port)
		if _save_address and not automated and DisplayServer.get_name() != "headless":
			var config := ConfigFile.new()
			config.set_value("match", "address", server_address)
			config.set_value("match", "port", server_port)
			config.save(ADDRESS_FILE)
		_save_address = false
	if friends:
		var active := 0
		rival_kills = 0
		for state: Dictionary in states:
			active |= 1 << state.slot
			if state.slot != local_slot:
				rival_kills = maxi(rival_kills, state.kills)
		if avatars.size() >= states.size():
			for slot: int in avatars.keys():
				if not (active & (1 << slot)):
					avatars[slot].clear()
					avatars[slot].queue_free()
					avatars.erase(slot)
					_steps.erase(slot)
	elif not team_mode:
		if had_opponent and peers.size() < 2:
			rival.clear()
			avatars.clear()
			_steps.clear()
			rival_kills = 0
			toast("Соперник вышел", 125)
	kills = current.kills
	deaths = current.deaths
	combat.kills = kills
	respawn = current.respawn
	var refresh: bool = life != current.life or (runner.hp > 0 and current.hp <= 0)
	if refresh:
		gamepad.release_all()
		action.dismiss(true)
		equipment.slot.cancel()
		callouts.picker.cancel()
	if life != current.life:
		last_duel.stop()
		runner.single_primary = friends and PartyRules.single_primary(arena.room_state.get("rules", {}))
		runner.previous = 0
		_clear_feedback()
		defeat_detail = ""
		review.reset(current.hp)
		_barrels.clear()
		life = current.life
		_pending = Command.new()
		if mobile:
			touch.release_all()
		runner.reset(current.position)
		runner.yaw = current.yaw
		runner.pitch = current.pitch
		runner.weapon = current.weapon
		runner.velocity = current.velocity
		if not first:
			note_time = 0
	elif current.hp > 0 and bot_mode:
		# The local match uses the same tick without transport latency.
		runner.position = current.position
		runner.velocity = current.velocity
	elif current.hp > 0:
		arena.reconcile(runner, current)
	elif runner.hp > 0:
		_pending = Command.new()
		if mobile:
			touch.release_all()
		runner.muzzle = 0
		note_time = 0
		sound.play("blast")
	runner.hp = current.hp
	runner.steps.heavy = _is_heavy(local_slot)
	if friends:
		runner.movement_scale = 1.15 / 1.08 if arena.room_state.get("objective", {}).get("melee", 0) & (1 << local_slot) else 1.0
	if runner.hp <= 0:
		runner.clear_aim()
	var previous_gun := runner.weapon
	arena.reconcile_gear(runner, current)
	if runner.weapon != previous_gun or (not restore_aim and runner.reload_ticks > 0):
		_release_aim()
		runner.clear_aim()
	if runner.hp <= 0:
		_close_armory()
		_clear_feedback()
	elif _equip_on_sync and runner.has_weapon(_equip_on_sync):
		# The acknowledgement and snapshot travel on different channels.
		# Supersede any equip command sent while the pickup was in flight.
		if mode == Mode.PLAY:
			_pending.switch_to = _equip_on_sync
		toast("Получено " + Ballistics.weapon_name(_equip_on_sync), 65)
		_equip_on_sync = 0
	elif _awaiting_weapon and runner.has_weapon(_awaiting_weapon):
		if mode == Mode.PLAY:
			_pending.switch_to = _awaiting_weapon
		toast("Вы купили " + Ballistics.weapon_name(_awaiting_weapon), 65)
		_awaiting_weapon = 0
	if mode == Mode.ARMORY:
		_sync_armory()
	if refresh:
		_refresh_camera()
	if hands:
		hands.visible = _show_hands()
	# Pick the correct rig and footsteps relative to the new spawn immediately.
	for state: Dictionary in states:
		if state.slot != local_slot:
			_sync_remote(state)
	if mode == Mode.MAP and _eliminated():
		change_mode(Mode.PLAY)
	else:
		spectator.sync(self, _eliminated())

func _is_heavy(slot: int) -> bool:
	if not friends or not PartyRules.jugger(arena.room_state.get("rules", {})):
		return false
	var role: Dictionary = arena.room_state.get("objective", {})
	return role.get("star", -1) == slot and not role.get("frozen", 0)

func _sync_remote(state: Dictionary) -> void:
	var slot: int = state.slot
	if not avatars.has(slot):
		var model: Operator = rival
		if team_mode or friends:
			model = Operator.new()
			model.name = "Operator%d" % slot
			add_child(model)
		model.quality = options.values.quality
		model.soft_flash = runner.soft_flash
		avatars[slot] = model
		_steps[slot] = Footsteps.new()
	var actor := avatars[slot]
	var track := _steps[slot]
	track.heavy = _is_heavy(slot)
	state.heavy = track.heavy
	state.wounded = friends and bool(arena.room_state.get("objective", {}).get("wounded", 0) & (1 << slot))
	track.gain_db = -8.0 if team_mode and state.team == local_team else 0.0
	var audible: bool = state.hp > 0 and not sound.muted
	if audible and (team_mode or friends):
		var distance := 16.0 if team_mode and state.team == local_team else 30.0
		var listener := spectator.camera.global_position if spectator.active else runner.position
		audible = (not spectator.active or spectator.target >= 0) and listener.distance_squared_to(state.position) < distance * distance
	if actor.life != state.life or not audible:
		track.reset()
	if audible:
		track.sample(ArenaLink.Wire.STATE_TICKS / ArenaLink.Wire.HZ, state.position, state.velocity,
				state.grounded, state.crouched, sound, true)
	actor.sync(state, local_team, runner.collision_mask)
	if not team_mode and not friends:
		rival_kills = state.kills

func discharge() -> void:
	# Use the actual muzzle transform before the viewmodel recoils. In a match
	# only the server resolves the destination, including interceptions.
	var origin := runner.shot_origin()
	var muzzle: Vector3 = hands.muzzle_position(runner.ammo())
	if online:
		_barrels.append({"at": muzzle, "time": seconds, "weapon": runner.weapon})
		if _barrels.size() > 5:
			_barrels.pop_front()
	else:
		var ends := PackedVector3Array()
		var rays := runner.shot_directions()
		if range_session.active:
			ends = range_session.fire(origin, rays)
		elif Ballistics.in_flight(runner.weapon):
			equipment.roam.launch(runner.weapon, 0, origin, rays[0])
		else:
			var reach := Ballistics.shot_range(runner.weapon)
			for direction in rays:
				var target := origin + direction * reach
				var contact := trace(origin, target)
				ends.append(target if contact.is_empty() else contact.position)
		if runner.weapon not in [Ballistics.BLADE, Ballistics.BOLT, Ballistics.HAMMER]:
			trails.launch(muzzle, origin, ends, runner.weapon, true)
	runner.kick_weapon()

func _volley(slot: int, origin: Vector3, ends: PackedVector3Array, weapon: int, parity := -1) -> void:
	if not online:
		return
	_shot_weapon[slot] = weapon
	var own := slot == local_slot
	var muzzle: Vector3
	if own:
		muzzle = hands.muzzle_position(parity)
		while not _barrels.is_empty():
			var pending: Dictionary = _barrels.pop_front()
			if pending.weapon == weapon and seconds - pending.time < 0.30:
				if muzzle.distance_to(pending.at) < 0.35:
					muzzle = pending.at
				break
	else:
		var shooter: Operator = avatars.get(slot, rival)
		muzzle = shooter.muzzle_position(parity) if shooter.visible else origin
		shooter.fire(parity)
		if spectator.active and spectator.target < 0:
			return
		var gain_db := 0.0
		if team_mode:
			gain_db = -7.0 if shooter.team == local_team else -2.0
		sound.gun(weapon, origin, gain_db)
	if weapon == Ballistics.BLADE or Ballistics.in_flight(weapon):
		return
	if friends and layout.wood:
		layout.wood.sound = sound
		layout.wood.volley(origin, ends, weapon)
	if muzzle.distance_to(origin) > 2.5:
		muzzle = origin
	var eye := spectator.camera.global_position if spectator.active else runner.camera.global_position
	trails.launch(muzzle, origin, ends, weapon, own, eye if team_mode or friends else Vector3.INF)

func _hurt(victim: int, attacker: int, amount: int, source: Vector3, zone := HitZones.BODY, lethal := false, shield := 0, relation := -1) -> void:
	if not online:
		return
	var ally := review.hit(self, victim, attacker, amount, source, zone, lethal, relation)
	if attacker == local_slot and ally:
		# The server sends a friendly-fire warning. No hit reward or kill toast.
		return
	if _shot_weapon[attacker] == Ballistics.BLADE and (victim == local_slot or attacker == local_slot):
		sound.impact(Ballistics.BLADE)
	if victim == local_slot:
		# HP comes exclusively from snapshots. This event only drives feedback.
		runner.hurt = minf(1, runner.hurt + 0.65)
		var to_source := source - runner.eye()
		incoming = Vector2(to_source.x, to_source.z).normalized()
		incoming_ticks = 52
		runner.hit_side = threat_direction().x
		if shield == ArenaLink.Wire.SHIELD_BROKEN and not lethal:
			toast("Щит пробит", 65)
		if lethal:
			# SHOT and HURT are ordered together on the reliable channel.
			var gun := _shot_weapon[attacker]
			var label := Ballistics.weapon_name(gun) if Ballistics.valid_weapon(gun) else "HIT"
			var part := "В голову" if zone == HitZones.HEAD else ("В ноги" if zone == HitZones.LEGS else "В корпус")
			defeat_detail = "%s     %s с %d м" % [label, part, roundi(to_source.length())]
			if friends:
				var killer: String = PartyRules.by_slot(arena.room_state, attacker).get("name", "")
				defeat_detail = "%s    %s    %d м" % [killer, label, roundi(to_source.length())]
			hud.queue_redraw()
		sound.play("hurt")
	elif attacker == local_slot:
		runner.mark = 1.0
		hit_zone = zone
		hit_damage = amount
		hit_shield = shield
		hit_time = 32
		if lethal:
			frag_label = "В голову" if zone == HitZones.HEAD else "Убийство"
			if friends:
				var nick: String = PartyRules.by_slot(arena.room_state, victim).get("name", "")
				if not nick.is_empty():
					frag_label += "    " + nick
			toast(frag_label, 91)
		combat.hits += 1
		var target: Operator = avatars.get(victim, rival)
		target.hit()
		sound.confirm_hit(zone == HitZones.HEAD, shield == ArenaLink.Wire.SHIELD_BROKEN, lethal)

# A world direction sampled once at impact. Turning rotates the indicator,
# without tracking a moving opponent behind cover.
func threat_direction() -> Vector2:
	var ahead := Vector2.from_angle(runner.yaw)
	return Vector2(ahead.cross(incoming), -ahead.dot(incoming))

func _physics_process(delta: float) -> void:
	if recovery.active():
		_wait_to_return(Time.get_ticks_msec())
		return
	if mode != Mode.PLAY and (not online or bot_mode):
		return
	var cmd := Command.new()
	if mode == Mode.PLAY and runner.hp > 0:
		cmd = take_command(delta)
		cmd.crouch = cmd.crouch or Input.is_physical_key_pressed(KEY_C)
		if cmd.crouch and Input.is_physical_key_pressed(KEY_ALT):
			cmd.move = cmd.move.limit_length(0.48)
			cmd.sprint = false
	step(cmd, delta)

func step(cmd: Command, delta: float) -> void:
	if mode != Mode.PLAY:
		if not online or bot_mode:
			return
		# A live match keeps running while the map or pause menu is open.
		cmd = Command.new()
	ticks += 1
	seconds += delta
	equipment.tick(delta)
	_nearby()
	if friends:
		control_ring.sync(arena.room_state)
		objective_models.sync(self)
		arena.hold(action.kind == &"objective" and action.held)
	note_time = maxi(0, note_time - 1)
	hit_time = maxi(0, hit_time - 1)
	incoming_ticks = maxi(0, incoming_ticks - 1)
	income_ticks = maxi(0, income_ticks - 1)
	if _awaiting_weapon and ticks >= _buy_deadline:
		_awaiting_weapon = 0
		toast("Сервер не подтвердил покупку", 90)
	if online and runner.hp <= 0:
		if bot_mode:
			bot_match.step(Command.new(), delta)
			if runner.hp > 0:
				return
		respawn = maxf(0, respawn - delta)
		runner.camera.position.y = move_toward(runner.camera.position.y, 0.43, delta * 3.2)
		runner.camera.rotation.z = move_toward(runner.camera.rotation.z, 0.16, delta)
		combat.tick(delta)
		trails.tick(delta, spectator.camera if spectator.active else runner.camera)
		return
	if friends and local_slot >= 0 and arena.room_state.get("objective", {}).get("frozen", 0) & (1 << local_slot):
		runner.velocity = Vector3.ZERO
		runner.clear_aim()
		if arena.room_state.objective.wounded & (1 << local_slot):
			runner.camera.position.y = move_toward(runner.camera.position.y, 0.77, delta * 3.2)
		arena.submit(Command.new(), runner)
		trails.tick(delta, runner.camera)
		return
	runner.aim_rules = not online or bot_mode or arena.aim_enabled
	if cmd.aim:
		cmd.sprint = false
	# Locally withhold shots during promotion. The server still receives
	# the physical button state, so silence can't fake a trigger release.
	if mode == Mode.PLAY and options.values.assist:
		assist.apply(self, cmd)
	if action.held and action.kind == &"objective":
		cmd.shoot = false
		cmd.aim = false
		cmd.reload = false
		cmd.switch_to = 0
	if equipment.blocks_trigger():
		cmd.shoot = false
	var pressed := cmd.shoot
	if friends and PartyRules.infection(arena.room_state.get("rules", {})) and arena.room_state.get("objective", {}).get("frozen", 0):
		pressed = false
		cmd.shoot = false
	if friends and arena.release_required:
		arena.release_required = pressed
		cmd.shoot = false
	var previous_gun := runner.weapon
	runner.run_tick(cmd, delta, sound)
	if range_session.active:
		range_session.tick(delta)
	if not online and runner.position.y < -8.0:
		reset()
		return
	_refresh_camera()
	equipment.preview()
	if runner.wants_shot(cmd.shoot):
		combat.shoot()
		_refresh_camera()
	_rangefinder()
	if runner.weapon != previous_gun or (runner.reload_ticks > 0 and not restore_aim):
		_release_aim()
	if bot_mode:
		bot_match.step(cmd, delta)
	elif online:
		cmd.shoot = pressed
		arena.submit(cmd, runner)
	combat.tick(delta)
	trails.tick(delta, runner.camera)
