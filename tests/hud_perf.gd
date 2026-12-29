extends SceneTree
## Count actual CanvasItem draws after warmup. No sockets or OS input are used.
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const Wire = preload("res://logic/net_wire.gd")
const DT := 1.0 / 70.0
const FRAMES := 140
var run: Run
var draws := Vector2i.ZERO
var stats_draws := 0
var failed := false

func _initialize() -> void:
	_drive.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL hud: ", why)

func _expect(why: String, hud: bool, pad: bool) -> void:
	await process_frame
	await process_frame
	var expected := Vector2i(int(hud), int(pad and run.mobile))
	_check(draws == expected, "%s expected %s, got %s" % [why, expected, draws])
	draws = Vector2i.ZERO

func _touch(at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = at
	event.pressed = down
	run._input(event)

func _drag(at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = at
	run._input(event)

func _toggle() -> void:
	if run.mobile:
		var at: Vector2 = run.touch.health.get_center()
		_touch(at, true)
		_touch(at, false)
	else:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F6
		key.pressed = true
		run._input(key)

func _gestures() -> void:
	var pad = run.touch
	var look: Vector2 = pad.center + Vector2(26, 0)
	_touch(look, true)
	_drag(look + Vector2(22, 10))
	_touch(look, false)
	var cmd := Command.new()
	pad.sample(cmd)
	_check(not cmd.look.is_zero_approx(), "look lost")
	await _expect("look does not repaint static controls", false, false)
	var stick: Vector2 = pad.stick_home + Vector2.UP * 30
	_touch(stick, true)
	await _expect("stick engaged", false, true)
	for i in 12:
		_drag(stick)
		pad.sample(cmd)
		await process_frame
	_check(cmd.sprint, "held stick no longer runs")
	await _expect("held stick", false, false)
	_touch(stick, false)
	await _expect("stick released", false, true)

func _drive() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.change_mode(Run.Mode.PLAY)
	run.hud.draw.connect(func(): draws.x += 1)
	run.touch.draw.connect(func(): draws.y += 1)
	run.online = true
	run.local_slot = 0
	run.life = 1
	var p := run.runner
	var states := [{"slot": 0, "life": 1, "hp": 100, "kills": 0, "deaths": 0, "respawn": 0.0,
		"position": p.position, "velocity": Vector3.ZERO, "ack": 0, "weapon": 1, "yaw": p.yaw, "pitch": 0.0}]
	for i in 12:
		run._snapshot(states)
		run.step(run.take_command(), DT)
		await process_frame
	draws = Vector2i.ZERO
	for i in FRAMES:
		if i % 2 == 0:
			run._snapshot(states)
		run.step(run.take_command(), DT)
		await process_frame
	print("HUD idle: frames=", FRAMES, " snapshots=", FRAMES / 2, " draws=", draws, " mobile=", run.mobile)
	await _expect("stationary snapshots", false, false)
	p.recoil = 0.001
	await _expect("subpixel recoil", false, false)
	p.recoil = 1.0
	await _expect("recoil", true, false)
	p.mark = 1
	await _expect("hit", true, false)
	p.mark = 0.5
	await _expect("same hit marker", false, false)
	p.mark = 0
	p.recoil = 0
	await _expect("reticle restored", true, false)
	states[0].hp = 75
	run._snapshot(states)
	await _expect("health", not run.mobile, true)
	p.weapon = 2
	await _expect("weapon", true, true)
	p.position = Vector3(36, 0, -25)
	await _expect("new area", not run.mobile, true)
	p.position.x += 0.2
	await _expect("same area", false, false)
	p.hurt = 0.4
	await _expect("damage", true, false)
	p.hurt = 0
	await _expect("damage cleared", true, false)
	run.incoming = Vector2.RIGHT
	run.incoming_ticks = 52
	await _expect("incoming fire leaves the pad cached", true, false)
	run.incoming_ticks = 21
	await _expect("threat fading", true, false)
	p.yaw += PI * 0.5
	await _expect("threat rotates with view", true, false)
	run.incoming_ticks = 0
	await _expect("threat cleared", true, false)
	p.aim_blend = 1.0
	await _expect("sights raised", true, false)
	p.clear_aim()
	await _expect("sights lowered", true, false)
	run.toast("TEST", 2)
	await _expect("notice", true, false)
	run.note_time = 0
	await _expect("notice cleared", true, false)
	p.hp = 0
	run.respawn = 2.0
	await _expect("death", true, true)
	run.respawn = 1.99
	await _expect("same tenth", false, false)
	run.respawn = 1.89
	await _expect("new tenth", true, false)
	p.hp = 100
	await _expect("respawn", true, true)
	if run.mobile:
		await _gestures()
	run.local_team = 1
	run.local_slot = Wire.TEAM_SLOTS - 1
	run.peers = [{"slot": 0, "team": 0, "bot": true, "hp": 100, "position": Vector3.ZERO},
		{"slot": Wire.TEAM_SIZE, "team": 1, "bot": true, "hp": 100, "position": Vector3.ONE}]
	run.change_mode(Run.Mode.MAP)
	await _expect("map", true, true)
	run.peers[0].position.x += 5.0
	await _expect("enemy hidden", false, false)
	run.peers[1].position.x += 5.0
	await _expect("ally moved", true, false)
	run.peers[1].bot = false
	await _expect("ally bot replaced by human", true, false)
	run.peers[1].bot = true
	await _expect("ally human replaced by bot", true, false)
	run.change_mode(Run.Mode.PAUSE)
	await _expect("pause", true, true)
	run.peers[1].bot = false
	await _expect("pause roster", not run.mobile, true)
	run.change_mode(Run.Mode.PLAY)
	await _expect("resume", true, true)
	run.team_scores[1] += 1
	await _expect("team score", true, false)
	_check(not run.hud.stats_enabled, "statistics default on")
	_toggle()
	await _expect("independent stats layer", false, false)
	_check(run.hud.stats_enabled and run.hud._stats.visible and run.hud._readings.size() == 4, "missing statistics")
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		var folder := ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(folder)
		await create_timer(0.55).timeout
		await RenderingServer.frame_post_draw
		var file := "stats_mobile.png" if run.mobile else "stats_desktop.png"
		_check(root.get_texture().get_image().save_png(folder.path_join(file)) == OK, "photo")
	# Use a controlled interval so this check works with or without --fixed-fps.
	run.hud.set_process(false)
	run.hud._elapsed = 0.0
	run.hud._stats.draw.connect(func(): stats_draws += 1)
	for i in 10:
		run.hud._tick_stats(0.1)
		await process_frame
	_check(stats_draws == 2, "diagnostics should refresh twice per second")
	run.hud.set_process(true)
	await _expect("stats refresh kept the field intact", false, false)
	_toggle()
	await _expect("hide stats", false, false)
	_check(not run.hud.stats_enabled and not run.hud._stats.visible, "statistics still visible")
	if not failed:
		print("PASS: cached field, reticle, HP, gestures, score, roster, ally map and diagnostics")
	quit(1 if failed else 0)
