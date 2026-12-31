extends SceneTree
## Three actual menu/arena scenes, one listening host, isolated worlds, one
## LAN discovery endpoint. No test writes to the player's nickname or address.
const Run = preload("res://logic/dust_run.gd")
const Server = preload("res://logic/arena_server.gd")
const Discovery = preload("res://logic/lan_room.gd")
const Rules = preload("res://logic/party_rules.gd")
const Scene = preload("res://scenes/dust_run.tscn")
const HOST := "127.0.0.1"
# Parallel worktrees and GPU captures must not share a discovery responder.
var PORT := 33000 + 2 * (OS.get_process_id() % 7500)
var DISCOVERY := PORT + 1
var server := Server.new()
var finder := Discovery.new()
var a: Run
var b: Run
var c: Run
var failed := false
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	set_meta("dust_started", true)
	_run.call_deferred()

func _space() -> SubViewport:
	var space := SubViewport.new()
	space.size = Vector2i(480, 270)
	space.own_world_3d = true
	space.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(space)
	return space

func _client(primary := false, directory: Run.RoomDirectory = null) -> Run:
	var view: Viewport = root if primary else _space()
	var client: Run = Scene.instantiate()
	if directory:
		client.directory.free()
		client.directory = directory
	client.automated = true
	view.add_child(client)
	client.set_physics_process(true)
	client.server_address = HOST
	client.server_port = PORT
	client._lobby.destination = HOST
	client._lobby.destination_port = DISCOVERY
	return client

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL friends UI ", why, " at ", server.tick)
		quit(1)

func _wait(count := 16) -> void:
	for i in count:
		await physics_frame

func _capture(label: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	_check(root.get_texture().get_image().save_png(photos.path_join(label + ".png")) == OK, "photo")

func _tap(client: Run, box: Rect2) -> void:
	_check(box.has_area(), "missing button")
	var ev: InputEvent = InputEventScreenTouch.new() if client.mobile else InputEventMouseButton.new()
	if not client.mobile:
		ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = box.get_center()
	ev.pressed = true
	client._input(ev)
	ev.pressed = false
	client._input(ev)

func _key(client: Run, code: Key) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = true
	client._input(key)

func _enter(client: Run, nick: String, first := false) -> void:
	_tap(client, client.front.button("play"))
	if first:
		await _capture("modes")
	_tap(client, client.front.button("friends"))
	var entry := client.party.gate
	_tap(client, entry.button("nearby"))
	_check(client.mode == Run.Mode.FRIENDS and entry.is_visible_in_tree() and not client.connecting, "name page")
	if first:
		entry.input.text = ""
		_tap(client, entry.button("join"))
		_check(not client.connecting and not entry._message.is_empty(), "refuse blank name")
		_tap(client, entry.button("back"))
		_check(client.mode == Run.Mode.TITLE and client.front.modes, "back to modes")
		_tap(client, client.front.button("friends"))
		_tap(client, entry.button("nearby"))
		entry.input.text = nick
		await _capture("entry")
		# Cancel discovery before ever sending a network packet.
		client.automated = false
		client.server_port = PORT + 1
		_tap(client, entry.button("join"))
		_check(client.connecting and client._lobby.is_processing(), "discovery started")
		_tap(client, entry.button("back"))
		client.automated = true
		_check(not client.connecting and not client._lobby.is_processing() and client.front.modes, "cancel discovery")
		_tap(client, client.front.button("friends"))
		_tap(client, entry.button("nearby"))
		client.automated = false
	entry.input.text = nick
	_tap(client, entry.button("join"))
	client.automated = true
	for i in 130:
		await physics_frame
		if client.party.lobby.is_visible_in_tree():
			break
	_check(client.party.lobby.is_visible_in_tree() and client.server_port == PORT, "discovered lobby")
	_check(Rules.player(client.arena.room_state, client.arena._member).name == nick, "identity " + nick)

func _lobby(client: Run, key: String) -> void:
	_tap(client, client.party.lobby.button(key))
	await _wait(10)

func _card(client: Run, which: int) -> void:
	var lobby := client.party.lobby
	await _lobby(client, "presets")
	var index := lobby._catalog.find(which)
	_check(index >= 0, "registered card %d" % which)
	var page := int(index / lobby.CHOICES.size())
	for i in absi(page - lobby._preset_page):
		await _lobby(client, "next" if page > lobby._preset_page else "prev")
	await _lobby(client, "choice%d" % (index % lobby.CHOICES.size()))
	_check(Rules.scenario(client.arena.room_state.rules) == which, "selected card %d" % which)

func _board(client: Run, key: String) -> void:
	_tap(client, client.party.board.button(key))
	await _wait(10)

func _score(client: Run) -> void:
	if client.mobile:
		_tap(client, client.touch.touch_layout.toolbar)
	else:
		_key(client, KEY_TAB)
	_check(client.mode == Run.Mode.STANDINGS and client.party.board.visible, "standings shortcut")

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	await _wait(4)
	await _enter(a, "Волк", true)
	if failed:
		return
	b = _client()
	c = _client()
	await _enter(b, "Стриж")
	await _enter(c, "Беркут")
	await _wait()
	_check(a.arena.room_state.players.size() == 3 and a.arena._member == a.arena.room_state.host, "host roster")
	await _lobby(c, "yellow")
	_check(Rules.player(a.arena.room_state, c.arena._member).slot == 31, "guest side change")
	await _lobby(a, "cash")
	await _lobby(a, "cash")
	_check(b.arena.room_state.rules.cash == 400, "start credits control")
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	_check(a.arena.room_state.can_start, "everyone ready")
	await _capture("lobby")
	await _lobby(a, "mode")
	_check(c.arena.room_state.rules.mode == Rules.FFA and not a.arena.room_state.can_start, "new rules require new votes")
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _capture("ffa_lobby")
	await _lobby(a, "primary")
	_check(a.party.gate.is_visible_in_tree() and not a.online and a.arena.room_state.phase == Rules.COUNTDOWN, "count-in")
	await _capture("countdown")
	await _wait(227)
	for client: Run in [a, b, c]:
		_check(client.online and client.mode == Run.Mode.PLAY and client.runner.camera.current, "first person")
		_check(not client.team_mode and client.friends and client.peers.size() == 3 and client.avatars.size() == 2, "three humans with separate rigs")
		_check(client.runner.credits == 400 and client.runner.hp == 100, "loadout")
	if failed:
		return
	var initial := a.life
	a.open_armory()
	a.select_weapon(Run.Ballistics.RIVET)
	await _wait(37)
	_check(a.runner.weapon == Run.Ballistics.RIVET and a.runner.credits == 0, "RIVET purchase")
	await _wait(80)
	await _capture("ffa")
	_score(a)
	var clock := a.ticks
	await _wait(6)
	_check(a.ticks > clock, "world advances under scoreboard")
	await _capture("live")
	await _board(a, "close")
	_check(a.mode == Run.Mode.PLAY, "close scoreboard")
	a.change_mode(Run.Mode.PAUSE)
	if a.mobile:
		_tap(a, a.touch._area(5))
	else:
		_tap(a, a.hud.teams_button)
	_check(a.mode == Run.Mode.STANDINGS, "pause scoreboard")
	a.navigate_back()
	_check(a.mode == Run.Mode.PAUSE, "back to pause")
	a.navigate_back()
	_check(a.mode == Run.Mode.PLAY, "resume")
	# Place the server one kill from the limit. The party_net test separately
	# exercises a real kill, final volley, purchase and damage accounting.
	var room := server.party
	room.fighters[a.arena._peer.get_unique_id()].kills = room.rules.limit
	await _wait()
	_check(not a.online and a.party.board.is_visible_in_tree() and a.arena.room_state.phase == Rules.RESULTS, "results")
	_check(a.avatars.is_empty() and not a.hands.visible and a._title_camera.current, "frozen cleanup")
	await _board(b, "again")
	await _board(c, "again")
	_check(a.party.board.available("again"), "rematch available")
	await _capture("results")
	await _board(a, "again")
	await _wait(236)
	_check(a.online and b.online and c.online and a.life > initial and a.kills == 0 and a.runner.credits == 400, "rematch clean")
	_check(a.runner.weapon == Run.Ballistics.PISTOL and not a.runner.has_weapon(Run.Ballistics.RIVET), "reset purchase")
	c.leave_match()
	await _wait()
	_check(a.avatars.size() == 1 and a.peers.size() == 2 and a.online, "departed actor removed")
	a.open_settings()
	b.leave_match()
	await _wait()
	_check(a.party.board.is_visible_in_tree() and not a.settings.visible and a.arena.room_state.reason == Rules.LEFT, "finish over settings")
	await _board(a, "lobby")
	_check(a.party.lobby.is_visible_in_tree(), "same lobby")
	await _lobby(a, "mode")
	await _lobby(a, "bots")
	_check(a.arena.room_state.rules.bots and a.arena.room_state.rules.mode == Rules.TEAMS, "back to teams")
	await _lobby(a, "primary")
	await _wait(225)
	_check(a.team_mode and a.peers.size() == 6 and a.avatars.size() == 5, "friends plus bots")
	await _capture("teams")
	a.open_settings()
	a.edit_controls()
	room.scores[1] = room.rules.limit
	await _wait()
	_check(a.party.board.visible and not a.editor.visible and a.arena.room_state.winner == 1, "end over HUD editor")
	await _capture("team_results")
	await _board(a, "leave")
	_check(a.mode == Run.Mode.TITLE and a.front.modes and not a.friends and server.party.members.is_empty(), "return to modes")
	_tap(a, a.front.button("duel"))
	await _wait(24)
	_check(a.online and not a.friends and not a.team_mode and server.fighters.size() == 1, "direct quick duel")
	a.return_to_title()
	await _wait()
	if not failed:
		print("PASS: LAN lobby, nicknames, team pick, FFA with 3 game scenes, real shop, standings, rematch, settings exit and quick duel, touch=", a.mobile)
	quit(int(failed))
