extends SceneTree
## Two full mobile clients, one LAN host, real touch actions, no external LAN.
const Host = preload("res://logic/arena_server.gd")
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const Scene := preload("res://scenes/dust_run.tscn")
const PORT := 31828
const DT := 1.0 / 70.0
var host := Host.new()
var red: Run
var yellow: Run
var failed := false
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _world() -> SubViewport:
	var space := SubViewport.new()
	space.own_world_3d = true
	space.size = Vector2i(600, 270)
	space.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(space)
	return space

func _client(view: Viewport) -> Run:
	var player: Run = Scene.instantiate()
	player.automated = true
	view.add_child(player)
	player.reset()
	player.server_address = "127.0.0.1"
	player.server_port = PORT
	return player

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL team client: ", why, " tick ", host.tick)
		failed = true
		quit(1)

func _snap(name: String) -> void:
	if photos.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("teams_" + name + ".png")) == OK, "capture")

func _tap(game: Run, point: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 3
		event.position = point
		event.pressed = down
		game._input(event)

func _choose(game: Run, side: int) -> void:
	_tap(game, game.touch.pause)
	_tap(game, game.touch._area(5).get_center())
	_check(game.duel.visible, "team selector")
	var button := game.duel.team_button(side)
	_tap(game, (game.duel.size * 0.5).round() + button.get_center())

func _advance(count: int, shoot := false) -> void:
	for i in count:
		await physics_frame
		var cmd := red._pending
		red._pending = Command.new()
		if shoot:
			var direction := (yellow.runner.position + Vector3.UP * 1.0 - red.runner.eye()).normalized()
			cmd.look = Vector2(atan2(direction.z, direction.x) - red.runner.yaw, asin(direction.y) - red.runner.pitch)
			cmd.shoot = true
		red.step(cmd, DT)
		yellow.step(Command.new(), DT)

func _run() -> void:
	_world().add_child(host)
	_check(host.listen("127.0.0.1", PORT) == OK, "start")
	host.teams._rng.seed = 3356
	red = _client(root)
	yellow = _client(_world())
	red.begin_match("127.0.0.1", PORT)
	yellow.begin_bot()
	await _advance(32)
	_check(red.online and not red.team_mode and yellow.bot_mode, "previous modes")
	_choose(red, 0)
	await _advance(32)
	_check(red.online and red.team_mode and host.fighters.is_empty(), "exit duel to teams")
	_check(red.local_slot == 0 and red.avatars.size() == 59 and red.hud.side_name() == "RED", "red actors")
	_check(red.hud.roster_summary() == "ИГРОКОВ 1   БОТОВ 59", "single player with bots")
	await _snap("spawn")
	_choose(yellow, 1)
	await _advance(32)
	_check(yellow.online and yellow.local_slot == 30 and not yellow.bot_mode and not yellow.bot_match, "offline to LAN")
	for player: Run in [red, yellow]:
		_check(player.runner.weapon == 5 and player.runner.owned_mask == 16 and player.runner.ammo() == 30,
			"pistol-only team loadout")
		_check(player.hud.roster_summary() == "ИГРОКОВ 2   БОТОВ 58", "human replacement")
		_check(player.avatars.size() == 59 and player._steps.size() == 59 and not player.rival.visible, "59 remote actors")
		_check(player.hud._ally_points().size() == 29, "29 allied icons")
		_check(player.runner.camera == player.get_viewport().get_camera_3d(), "camera ownership")
	_tap(red, red.touch.map.get_center())
	await _advance(4)
	await _snap("map")
	_tap(red, red.touch.map.get_center())
	_tap(red, red.touch.pause)
	var before := host.tick
	await _advance(10)
	_check(red.online and red.mode == Run.Mode.PAUSE and red.arena._server_tick > before, "pause did not keep LAN live")
	await _snap("pause")
	_tap(red, red.touch._area(0).get_center())
	# Stage only the two human fighters. Every other actor keeps its AI.
	host.teams.fighters[red.arena._peer.get_unique_id()].body.position = Vector3(36.5, 0.005, -25)
	host.teams.fighters[yellow.arena._peer.get_unique_id()].body.position = Vector3(36.5, 0.005, -31)
	await _advance(25)
	await _advance(4, true)
	await _snap("shot")
	await _advance(11 * 17, true)
	await _advance(13)
	_check(red.kills == 1 and yellow.deaths == 1 and yellow.runner.hp == 0, "kill between teams")
	_check(red.team_scores == [1, 0] and yellow.team_scores == red.team_scores, "shared score")
	_check(not red.avatars[30].alive and red.combat.hits == 12 and red.runner.ammo() == 18, "high slot damage feedback")
	_check(red.runner.credits == 150 and yellow.runner.credits == 0, "team frag before respawn")
	await _advance(178)
	_check(yellow.runner.hp == 100 and yellow.hud._location(yellow.runner.position) == "CT SPAWN", "CT return")
	_check(yellow.runner.weapon == 5 and yellow.runner.ammo() == 30, "CT pistol respawn")
	_check(yellow.runner.credits == 150 and yellow.income_amount == 150, "CT can now afford a rifle")
	# Nonlethal hits must not add to the first kill reward.
	host.teams.fighters[red.arena._peer.get_unique_id()].body.position = Vector3(36.5, 0.005, -25)
	host.teams.fighters[yellow.arena._peer.get_unique_id()].body.position = Vector3(36.5, 0.005, -31)
	await _advance(23)
	await _advance(5 * 17 + 4, true)
	await _advance(9)
	_check(red.runner.credits == 150 and yellow.runner.hp == 46, "no income from further damage")
	_tap(red, red.touch.armory.get_center())
	_tap(red, (red.armory.size * 0.5).round() + red.armory.weapon_button(3).get_center())
	_check(red.mode == Run.Mode.ARMORY and red._awaiting_weapon == 0, "hits cannot unlock VIPER")
	_tap(red, (red.armory.size * 0.5).round() + red.armory.weapon_button(1).get_center())
	await _advance(28)
	_check(red.runner.weapon == 1 and red.runner.credits == 0 and yellow.avatars[0].weapon == 1, "team buy, wallet and remote model")
	_choose(red, 1)
	await _advance(34)
	_check(red.runner.owned_mask == 16 and red.runner.credits == 0 and red.runner.weapon == 5, "new team starts with a fresh inventory")
	_check(red.local_slot == 31 and red.local_team == 1 and red.avatars[30]._marker.visible, "join friend")
	_check(yellow.avatars[31]._marker.visible and not yellow.avatars[0]._marker, "ally and restored bot")
	_check(red.team_scores == yellow.team_scores and red.team_scores[0] >= 1 and red.kills == 0, "switch score")
	var life := red.life
	_choose(red, 1)
	await _advance(6)
	_check(red.life == life and red.mode == Run.Mode.PLAY, "reselecting current team must not heal")
	await _snap("friends")
	yellow.leave_match()
	await _advance(18)
	_check(red.hud.roster_summary() == "ИГРОКОВ 1   БОТОВ 59" and red.avatars[30]._marker.visible, "friend replaced")
	_tap(red, red.touch.pause)
	_tap(red, red.touch._area(4).get_center())
	await _advance(25)
	_check(host.teams.fighters.is_empty() and not red.team_mode and red.bot_mode and red.rival.visible, "return to VS BOT")
	_check(red.avatars.size() == 1 and red.team_scores == [0, 0] and red._steps.size() == 1, "cleanup")
	red.leave_match()
	await _advance(5)
	if not failed:
		print("PASS: live touch duel and VS BOT into 30v30, teams, LAN kill, ally badges, switching and cleanup")
	quit(1 if failed else 0)
