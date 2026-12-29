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
const ArmoryPanel = preload("res://logic/armory_panel.gd")
const DuelPanel = preload("res://logic/duel_panel.gd")
const DEFAULT_HOST := "192.168.0.31"
const DEFAULT_PORT := 31820
const ADDRESS_FILE := "user://deathmatch.cfg"
const CALLSIGNS := ["TIDE", "EMBER"]
const TEAM_NAMES := ["RED", "YELLOW"]

@onready var runner: Runner = $Player
@onready var spawn: Marker3D = $Start
@onready var duel: DuelPanel = $Interface/Deathmatch
var arena := ArenaLink.new()
var armory := ArmoryPanel.new()
var hit_zone := HitZones.BODY
var hit_damage := 0
var hit_time := 0
var _headshot_ticks := 0
var _right_held := false
var incoming := Vector2.ZERO
var incoming_ticks := 0
var scope_range := 0
var defeat_detail := ""
var _shot_weapon := PackedByteArray()
var _awaiting_weapon := 0
var _buy_deadline := 0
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
	configure()
	_shot_weapon.resize(ArenaLink.Wire.TEAM_SLOTS)
	_window_title = get_window().title
	get_window().title = "Dusk Relay  /  Dust II"
	_scale_mode = get_window().content_scale_mode
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_viewport().audio_listener_enable_3d = true
	arena.name = "Arena"
	add_child(arena)
	arena.joined.connect(_joined)
	arena.lost.connect(_lost)
	arena.snapshot.connect(_snapshot)
	arena.volley.connect(_volley)
	trails.name = "Tracers"
	add_child(trails)
	arena.impact.connect(_hurt)
	armory.name = "Armory"
	armory.hide()
	$Interface.add_child(armory)
	armory.selected.connect(select_weapon)
	armory.canceled.connect(_close_armory)
	duel.requested.connect(_request_match)
	duel.team_requested.connect(_request_team)
	duel.canceled.connect(_close_panel)
	rival = Operator.new()
	rival.name = "Rival"
	add_child(rival)
	rival.clear()
	hands = load("res://logic/view_weapon.gd").new()
	hands.name = "Hands"
	runner.camera.add_child(hands)
	var direct: bool = get_tree().get_meta("deploy_dust", false)
	var menu_join: bool = get_tree().get_meta("join_dust", false)
	var select_teams: bool = get_tree().get_meta("teams_dust", false)
	get_tree().set_meta("teams_dust", false)
	var vs_bot: bool = get_tree().get_meta("bot_dust", false)
	get_tree().set_meta("bot_dust", false)
	get_tree().set_meta("deploy_dust", false)
	get_tree().set_meta("join_dust", false)
	var args := OS.get_cmdline_user_args()
	reset(Mode.PLAY if direct or mobile or "--play" in args else Mode.TITLE)
	if automated:
		return
	print("Dust II ready  /  Free roam")
	var config := ConfigFile.new()
	if config.load(ADDRESS_FILE) == OK:
		var saved := str(config.get_value("match", "address", ""))
		if saved.count(".") == 3 and saved.is_valid_ip_address():
			server_address = saved
	if vs_bot:
		begin_bot()
	elif select_teams:
		open_team_panel()
	elif menu_join:
		open_match_panel()
	elif not get_tree().has_meta("dust_autojoined"):
		get_tree().set_meta("dust_autojoined", true)
		var at := args.find("--connect")
		var index := args.find("--port")
		if index >= 0 and index + 1 < args.size():
			server_port = int(args[index + 1])
		var team_arg := args.find("--team")
		var host := args[at + 1] if at >= 0 and at + 1 < args.size() else server_address
		if team_arg >= 0:
			var choice := args[team_arg + 1].to_upper() if team_arg + 1 < args.size() else ""
			if choice in TEAM_NAMES:
				begin_match(host, server_port, TEAM_NAMES.find(choice))
			else:
				server_address = host
				open_team_panel()
		elif at >= 0 and at + 1 < args.size():
			begin_match(host, server_port)
		elif OS.has_feature("android") and "--touch" not in args and "--solo" not in args:
			if config.get_value("match", "teams", false):
				open_team_panel()
			else:
				begin_match(server_address, server_port)

func _exit_tree() -> void:
	if is_instance_valid(get_window()):
		get_window().content_scale_mode = _scale_mode
		get_window().title = _window_title

func change_mode(next: Mode) -> void:
	_right_held = false
	scope_range = 0
	if runner.aim_blend > 0.0:
		runner.clear_aim()
		_refresh_camera()
	super.change_mode(next)
	duel.visible = next == Mode.NETWORK
	armory.visible = next == Mode.ARMORY
	if bot_mode:
		rival.set_process(next == Mode.PLAY)

func reset(next := Mode.PLAY) -> void:
	# Restart belongs to solo only. A pause-menu key cannot heal a client.
	if online or connecting:
		return
	ticks = 0
	seconds = 0
	note_time = 0
	rng.seed = 124679
	sound.stop_all()
	combat.reset()
	trails.reset()
	_barrels.clear()
	_clear_feedback()
	defeat_detail = ""
	_shot_weapon.fill(0)
	runner.reset_inventory(true)
	runner.reset(spawn.position)
	runner.yaw = wrapf(-spawn.rotation.y - PI / 2, -PI, PI)
	runner.pitch = spawn.rotation.x
	_refresh_camera()
	change_mode(next)

func _refresh_camera() -> void:
	runner.update_camera()
	if hands:
		hands.visible = runner.hp > 0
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
	for other: Operator in avatars.values():
		if not other.alive or (team_mode and other.team == local_team):
			continue
		var pos := other.global_position
		var height := Runner.CROUCHED if other.is_crouched() else Runner.STANDING
		var hit := HitZones.intersect(origin, ray, Vector4(pos.x, pos.y, pos.z, height))
		if hit.x >= 0.0:
			nearest = minf(nearest, hit.x)
	scope_range = maxi(1, roundi(nearest)) if nearest < reach else -1

func title_input(key: int, left: bool, accept: bool, _event: InputEvent) -> void:
	if key == KEY_ESCAPE:
		return_to_title()
	elif accept or left or key in [KEY_SPACE, KEY_W, KEY_A, KEY_S, KEY_D]:
		change_mode(Mode.PLAY)

func return_to_title() -> void:
	if online or connecting:
		arena.leave()
	switch_scene("res://scenes/main.tscn")

func _input(event: InputEvent) -> void:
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
		if code == KEY_F6:
			hud.toggle_stats()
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
		if hud.teams_button.has_point(event.position):
			open_team_panel()
			return
		if not bot_mode and hud.bot_button.has_point(event.position):
			begin_bot()
			return
		if hud.network_button.has_point(event.position):
			if online or connecting:
				leave_match()
			else:
				open_match_panel()
			return
	super._input(event)

func take_command() -> Command:
	var cmd := super.take_command()
	cmd.aim = cmd.aim or _right_held
	# Keep the same screen-space sensitivity through the entire focus pull.
	# Server, replay and AI commands already carry the final view angles.
	cmd.look /= runner.magnification()
	return cmd

func navigate_back() -> void:
	if mode == Mode.ARMORY:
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
	elif key in [KEY_3, KEY_4]:
		select_weapon(3 if key == KEY_3 else 4)

func request_reload() -> void:
	if mode == Mode.PLAY and runner.hp > 0 and not connecting:
		_pending.reload = true

func _sync_armory() -> void:
	armory.free_roam = not online
	armory.current_weapon = runner.weapon
	armory.credits = runner.credits
	armory.owned_mask = runner.owned_mask

func open_armory() -> void:
	if mode != Mode.PLAY or runner.hp <= 0 or connecting or _awaiting_weapon:
		return
	_sync_armory()
	change_mode(Mode.ARMORY)

func _close_armory() -> void:
	if mode == Mode.ARMORY:
		change_mode(Mode.PLAY)

func select_weapon(which: int) -> void:
	if mode not in [Mode.PLAY, Mode.ARMORY] or runner.hp <= 0 or connecting or not Ballistics.valid_weapon(which):
		return
	if runner.has_weapon(which):
		_close_armory()
		_pending.switch_to = which
		return
	if mode != Mode.ARMORY:
		# A shortcut for a locked gun brings up the price. It never spends.
		open_armory()
		return
	if not online or _awaiting_weapon or runner.credits < Ballistics.price(which):
		return
	var sent := bot_match.buy(bot_match.fighters[1], ArenaLink.Wire.buy(life, which)) if bot_mode else arena.buy_weapon(which)
	_close_armory()
	if sent:
		_awaiting_weapon = which
		_buy_deadline = ticks + 140
		toast("BUYING  /  " + Ballistics.weapon_name(which), 140)
	else:
		toast("PURCHASE FAILED", 90)

func _clear_feedback() -> void:
	_right_held = false
	incoming = Vector2.ZERO
	incoming_ticks = 0
	scope_range = 0
	_awaiting_weapon = 0
	hit_zone = HitZones.BODY
	hit_damage = 0
	hit_time = 0
	_headshot_ticks = 0

func open_match_panel() -> void:
	if online or connecting:
		return
	duel.edit(server_address)
	change_mode(Mode.NETWORK)

func open_team_panel() -> void:
	duel.edit(server_address, true)
	change_mode(Mode.NETWORK)

func net_stats() -> Dictionary:
	return arena.net_stats()

func _close_panel() -> void:
	change_mode(Mode.PAUSE)

func _request_match(address: String) -> void:
	_save_address = true
	begin_match(address, server_port)

func _request_team(address: String, team: int) -> void:
	if (online or connecting) and local_team == team and address == server_address:
		change_mode(Mode.PLAY)
		return
	if online or connecting:
		leave_match()
	_save_address = true
	begin_match(address, server_port, team)

func begin_bot() -> void:
	if bot_mode:
		return
	if online or connecting:
		leave_match()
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
	if team >= 0:
		Operator.prepare_teams()
	server_address = host
	server_port = port
	local_team = team
	connecting = true
	note_time = 0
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
	if not (online or connecting):
		return
	print("Deathmatch disconnected: ", reason)
	_clear_match()
	toast(reason.to_upper().left(34) + "  /  FREE ROAM", 280)

func leave_match() -> void:
	if not (online or connecting):
		return
	arena.leave()
	_clear_match()
	change_mode(Mode.PLAY)
	toast("FREE ROAM", 100)

func _clear_match() -> void:
	var was_online := online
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
	team_scores.fill(0)
	life = -1
	respawn = 0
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
	if was_online:
		reset(mode if mode in [Mode.PLAY, Mode.NETWORK] else Mode.PAUSE)
	touch.queue_redraw()
	hud.queue_redraw()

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
		sound.team_mix = team_mode
		connecting = false
		combat.reset()
		trails.reset()
		if bot_mode:
			print("Practice duel ready / VS BOT")
		elif team_mode:
			print("Teams joined ", TEAM_NAMES[local_team], " slot=", local_slot, " roster=", peers.size())
			toast(DuelPanel.TEAM_FORMAT + "  /  YOU ARE " + TEAM_NAMES[local_team], 120)
		else:
			print("Deathmatch joined ", CALLSIGNS[local_slot], " on ", server_address, ":", server_port)
		if _save_address and not automated and DisplayServer.get_name() != "headless":
			var config := ConfigFile.new()
			config.set_value("match", "address", server_address)
			config.set_value("match", "teams", team_mode)
			config.save(ADDRESS_FILE)
		_save_address = false
	if not team_mode:
		if had_opponent and peers.size() < 2:
			rival.clear()
			avatars.clear()
			_steps.clear()
			rival_kills = 0
			toast("OPPONENT LEFT", 125)
		elif not had_opponent and peers.size() == 2:
			toast("VS BOT  /  LONG A" if bot_mode else "FIGHT  /  YOU ARE " + CALLSIGNS[local_slot], 105)
	if not first and current.kills > kills and _headshot_ticks == 0:
		var foe: String = TEAM_NAMES[1 - local_team] if team_mode else CALLSIGNS[1 - local_slot]
		toast(foe + " ELIMINATED  +1", 90)
	kills = current.kills
	deaths = current.deaths
	combat.kills = kills
	respawn = current.respawn
	var refresh: bool = life != current.life or (runner.hp > 0 and current.hp <= 0)
	if life != current.life:
		_clear_feedback()
		defeat_detail = ""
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
			toast("BACK IN PLAY", 72)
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
	if runner.hp <= 0:
		runner.clear_aim()
	arena.reconcile_gear(runner, current)
	if runner.hp <= 0:
		_close_armory()
		_clear_feedback()
	elif _awaiting_weapon and runner.has_weapon(_awaiting_weapon):
		if mode == Mode.PLAY:
			_pending.switch_to = _awaiting_weapon
		toast(Ballistics.weapon_name(_awaiting_weapon) + "  /  UNLOCKED", 90)
		_awaiting_weapon = 0
	if mode == Mode.ARMORY:
		_sync_armory()
	if refresh:
		_refresh_camera()
	if hands:
		hands.visible = runner.hp > 0
	# Pick the correct rig and footsteps relative to the new spawn immediately.
	for state: Dictionary in states:
		if state.slot != local_slot:
			_sync_remote(state)

func _sync_remote(state: Dictionary) -> void:
	var slot: int = state.slot
	if not avatars.has(slot):
		var model: Operator = rival
		if team_mode:
			model = Operator.new()
			model.name = "Operator%d" % slot
			add_child(model)
		avatars[slot] = model
		_steps[slot] = Footsteps.new()
		if team_mode and state.team == local_team:
			_steps[slot].gain_db = -8.0
	var actor := avatars[slot]
	var track := _steps[slot]
	var audible: bool = state.hp > 0 and not sound.muted
	if audible and team_mode:
		var distance := 16.0 if state.team == local_team else 30.0
		audible = runner.position.distance_squared_to(state.position) < distance * distance
	if actor.life != state.life or not audible:
		track.reset()
	if audible:
		track.sample(ArenaLink.Wire.STATE_TICKS / ArenaLink.Wire.HZ, state.position, state.velocity,
				state.grounded, state.crouched, sound, true)
	actor.sync(state, local_team)
	if not team_mode:
		rival_kills = state.kills

func discharge() -> void:
	# Use the actual muzzle transform before the viewmodel recoils. In a match
	# only the server resolves the destination, including interceptions.
	var origin := runner.camera.global_position
	var muzzle: Vector3 = hands.muzzle_position()
	if online:
		_barrels.append({"at": muzzle, "time": seconds, "weapon": runner.weapon})
		if _barrels.size() > 5:
			_barrels.pop_front()
	else:
		var ends := PackedVector3Array()
		var reach := Ballistics.shot_range(runner.weapon)
		for direction in runner.shot_directions():
			var target := origin + direction * reach
			var contact := trace(origin, target)
			ends.append(target if contact.is_empty() else contact.position)
		trails.launch(muzzle, origin, ends, runner.weapon, true)
	runner.kick_weapon()

func _volley(slot: int, origin: Vector3, ends: PackedVector3Array, weapon: int) -> void:
	if not online:
		return
	_shot_weapon[slot] = weapon
	var own := slot == local_slot
	var muzzle: Vector3
	if own:
		muzzle = hands.muzzle_position()
		while not _barrels.is_empty():
			var pending: Dictionary = _barrels.pop_front()
			if pending.weapon == weapon and seconds - pending.time < 0.30:
				if muzzle.distance_to(pending.at) < 0.35:
					muzzle = pending.at
				break
	else:
		var shooter: Operator = avatars.get(slot, rival)
		muzzle = shooter.muzzle_position() if shooter.visible else origin
		shooter.fire()
		var gain_db := 0.0
		if team_mode:
			gain_db = -7.0 if shooter.team == local_team else -2.0
		sound.gun(weapon, origin, gain_db)
	if muzzle.distance_to(origin) > 2.5:
		muzzle = origin
	trails.launch(muzzle, origin, ends, weapon, own, runner.camera.global_position if team_mode else Vector3.INF)

func _hurt(victim: int, attacker: int, amount: int, source: Vector3, zone := HitZones.BODY, lethal := false) -> void:
	if not online:
		return
	if victim == local_slot:
		# HP comes exclusively from snapshots. This event only drives feedback.
		runner.hurt = minf(1, runner.hurt + 0.65)
		var to_source := source - runner.eye()
		incoming = Vector2(to_source.x, to_source.z).normalized()
		incoming_ticks = 52
		runner.hit_side = threat_direction().x
		if lethal:
			# SHOT and HURT are ordered together on the reliable channel.
			var gun := _shot_weapon[attacker]
			var label := Ballistics.weapon_name(gun) if Ballistics.valid_weapon(gun) else "HIT"
			var part := "HEADSHOT" if zone == HitZones.HEAD else ("LEGS" if zone == HitZones.LEGS else "BODY")
			defeat_detail = "%s  /  %s  /  %d M" % [label, part, roundi(to_source.length())]
			hud.queue_redraw()
		sound.play("hurt")
	elif attacker == local_slot:
		runner.mark = 1.0
		hit_zone = zone
		hit_damage = amount
		hit_time = 32
		if zone == HitZones.HEAD and lethal:
			_headshot_ticks = 60
			toast("HEADSHOT  +1", 90)
		combat.hits += 1
		var target: Operator = avatars.get(victim, rival)
		target.hit()
		sound.play("head" if zone == HitZones.HEAD else "hit")

# A world direction sampled once at impact. Turning rotates the indicator,
# without tracking a moving opponent behind cover.
func threat_direction() -> Vector2:
	var ahead := Vector2.from_angle(runner.yaw)
	return Vector2(ahead.cross(incoming), -ahead.dot(incoming))

func _physics_process(delta: float) -> void:
	if mode != Mode.PLAY and (not online or bot_mode):
		return
	var cmd := Command.new()
	if mode == Mode.PLAY and runner.hp > 0:
		cmd = take_command()
		cmd.crouch = cmd.crouch or Input.is_physical_key_pressed(KEY_C)
	step(cmd, delta)

func step(cmd: Command, delta: float) -> void:
	if mode != Mode.PLAY:
		if not online or bot_mode:
			return
		# A live match keeps running while the map or pause menu is open.
		cmd = Command.new()
	ticks += 1
	seconds += delta
	note_time = maxi(0, note_time - 1)
	hit_time = maxi(0, hit_time - 1)
	incoming_ticks = maxi(0, incoming_ticks - 1)
	_headshot_ticks = maxi(0, _headshot_ticks - 1)
	if _awaiting_weapon and ticks >= _buy_deadline:
		_awaiting_weapon = 0
		toast("PURCHASE NOT CONFIRMED", 90)
	if online and runner.hp <= 0:
		if bot_mode:
			bot_match.step(Command.new(), delta)
			if runner.hp > 0:
				return
		respawn = maxf(0, respawn - delta)
		runner.camera.position.y = move_toward(runner.camera.position.y, 0.43, delta * 3.2)
		runner.camera.rotation.z = move_toward(runner.camera.rotation.z, 0.16, delta)
		combat.tick(delta)
		trails.tick(delta, runner.camera)
		return
	runner.aim_rules = not online or bot_mode or arena.aim_enabled
	if cmd.aim:
		cmd.sprint = false
	var previous_gun := runner.weapon
	runner.run_tick(cmd, delta, sound)
	if not online and runner.position.y < -8.0:
		reset()
		return
	_refresh_camera()
	if cmd.shoot and runner.can_fire():
		combat.shoot()
		_refresh_camera()
	_rangefinder()
	if runner.weapon != previous_gun or runner.reload_ticks > 0:
		_right_held = false
		if mobile:
			touch.cancel_aim()
	if bot_mode:
		bot_match.step(cmd, delta)
	elif online:
		arena.submit(cmd, runner)
	combat.tick(delta)
	trails.tick(delta, runner.camera)
