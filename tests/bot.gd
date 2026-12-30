extends SceneTree
## Exercise the same pause button and local match transitions as on Android.
const Run = preload("res://logic/dust_run.gd")
const Sound = preload("res://logic/sound.gd")
const DT := 1.0 / 70.0
var level: Run
var failed := false
var captures := ""
var heard_steps := 0
var heard_shots := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(captures)
	level = load("res://scenes/dust_run.tscn").instantiate()
	level.automated = true
	root.add_child(level)
	_run.call_deferred()

func _check(value: bool, message: String) -> void:
	if not value:
		printerr("FAIL bot: ", message, " tick ", level.ticks)
		failed = true

func _capture(id: String) -> void:
	if not captures.is_empty():
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		_check(frame.save_png(captures.path_join("bot_" + id + ".png")) == OK, "photo")

func _tap(point: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = point
		event.pressed = down
		level._input(event)

func _advance(count: int, fire := false) -> void:
	for i in count:
		await physics_frame
		var cmd := level.take_command()
		cmd.shoot = fire
		if fire:
			var bot := level.bot_match.fighters[2].body
			var head := (bot.eye() - level.runner.eye()).normalized()
			cmd.look = Vector2(atan2(head.z, head.x) - level.runner.yaw, asin(head.y) - level.runner.pitch)
		level.step(cmd, DT)

func _heard(voice: Node) -> void:
	if voice is AudioStreamPlayer3D:
		if voice.stream in Sound.GUNS:
			heard_shots += 1
		elif voice.stream in Sound.STEPS:
			heard_steps += 1

func _run() -> void:
	await physics_frame
	level.reset()
	_check(level.mobile, "use --touch")
	var pad = level.touch
	_tap(pad.pause)
	await _capture("menu")
	_tap(pad._area(4).get_center())
	_check(level.bot_mode and level.online and not level.arena._peer and level.peers.size() == 2, "offline start")
	if failed:
		quit(1)
		return
	_check(level.runner.camera == root.get_camera_3d() and level.rival.visible, "listener and opponent")
	await _advance(20)
	await _capture("start")
	_tap(pad.pause)
	var frozen := level.bot_match.tick
	await _advance(12)
	await _capture("pause")
	_check(level.mode == Run.Mode.PAUSE and level.bot_match.tick == frozen and not level.rival.is_processing(), "freeze")
	_tap(pad._area(0).get_center())
	_tap(pad.map.get_center())
	await _advance(10)
	_check(level.mode == Run.Mode.MAP and level.bot_match.tick == frozen, "map freeze")
	_tap(pad.map.get_center())
	var old_life: int = level.rival.life
	# Stage a close duel on Long A. The target still moves and shoots
	# through its normal AI after the opening reaction delay.
	var opponent := level.bot_match.fighters[2].body
	opponent.position = level.runner.position + Vector3.FORWARD * 4.0
	level.bot_match._brain._rng.seed = 7519
	_check(level.runner.weapon == 5 and opponent.weapon == 5 and level.runner.ammo() == 30, "pistol start")
	_tap(pad.aim_button)
	await _advance(15)
	_check(level.runner.aim_blend == 1.0 and level.bot_match.fighters[1].body.aim_blend == 1.0, "offline aim prediction")
	await _advance(3, true)
	await _capture("shot")
	await _advance(67, true) # Five shots by the end of the first second.
	_check(opponent.hp == 15 and level.combat.hits == 5 and level.runner.credits == 0 and level.income_ticks == 0, "five pistol headshots")
	await _advance(17, true)
	_check(level.kills == 1 and not level.rival.alive and level.runner.hp == 100, "player shot bot")
	_check(level.combat.hits == 6 and level.runner.ammo() == 24 and level.runner.credits == 150 and level.income_amount == 150,
		"lethal headshot and reward")
	await _advance(185)
	_check(level.rival.alive and level.rival.life != old_life, "bot respawn")
	_tap(pad.pause)
	_tap(pad._area(1).get_center())
	await _advance(3)
	_check(not level.bot_mode and not level.online and level.bot_match == null and not level.rival.visible, "back to free roam")
	level.begin_match("127.0.0.1", 31827)
	_tap(pad.pause)
	_tap(pad._area(4).get_center())
	_check(not level.arena._peer and level.bot_mode, "cancel pending connection")
	level.bot_match._brain._rng.seed = 7519
	level.sound.child_entered_tree.connect(_heard)
	level.sound.muted = false
	var spawn := level.runner.position
	for i in 840:
		await _advance(1)
		if heard_shots == 1 and not captures.is_empty() and level.rival._shot > 0.9:
			await _capture("incoming")
		if level.runner.hp == 0:
			break
	_check(heard_shots > 0 and heard_steps > 0, "missing opponent sounds")
	_check(level.runner.hp == 0 and level.rival_kills == 1 and level.deaths == 1, "bot shot player")
	_check(not level.defeat_detail.is_empty() and not level.defeat_detail.begins_with("HIT"), "local bot shot attribution")
	await _capture("death")
	level.sound.muted = true
	level.sound.stop_all()
	await _advance(194)
	_check(level.runner.hp == 100 and level.runner.position.distance_to(spawn) >= 10, "new position after death")
	_check(level.runner.credits == 150 and level.income_ticks > 0 and level.income_reason == Run.Ballistics.Income.RESPAWN,
		"bot match pays only the player for respawning")
	_check(level.runner.weapon == 5 and level.runner.ammo() == 30 and level.runner.owned_mask == 16,
		"pistol-only respawn")
	level.leave_match()
	await _advance(3)
	_check(level.get_node_or_null("PracticeMatch") == null and level.runner.is_on_floor(), "session cleanup")
	if not failed:
		print("PASS: VS BOT offline join, pause, map, kills both ways, respawns, remote steps=", heard_steps, " shots=", heard_shots)
	quit(1 if failed else 0)
