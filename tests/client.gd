extends SceneTree
## Two independent client scenes and an authoritative server exchange real ENet
## packets over loopback. Only this test controls the server's target placement.
const Host = preload("res://logic/arena_server.gd")
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const Sound = preload("res://logic/sound.gd")
const DUEL := preload("res://scenes/dust_run.tscn")
const LOOPBACK := "127.0.0.1"
const PORT := 31824
const DT := 1.0 / 70.0
var host: Host
var a: Run
var b: Run
var failed := false
var captures := ""
var enemy_steps := 0
var enemy_shots := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(captures)
	_run.call_deferred()

func _world() -> SubViewport:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(480, 270)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	return view

func _client(parent: Viewport) -> Run:
	var run: Run = DUEL.instantiate()
	run.automated = true
	parent.add_child(run)
	run.change_mode(Run.Mode.PLAY)
	return run

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL client: ", message, " server tick ", host.tick)
		failed = true
		quit(1)

func _key(game: Run, code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._input(event)

func _tap(game: Run, pos: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 9
	event.position = pos
	event.pressed = true
	game._input(event)
	event.pressed = false
	game._input(event)

func _snap(id: String) -> void:
	if captures.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(captures.path_join("duel_" + id + ".png")) == OK, "capture " + id)

func _advance(count: int) -> void:
	for i in count:
		await physics_frame
		a.step(Command.new(), DT)
		b.step(Command.new(), DT)

func _heard(voice: Node) -> void:
	if voice is AudioStreamPlayer3D:
		if voice.stream in Sound.STEPS:
			enemy_steps += 1
		elif voice.stream in Sound.GUNS:
			enemy_shots += 1

func _run() -> void:
	host = Host.new()
	_world().add_child(host)
	_check(host.listen(LOOPBACK, PORT) == OK, "cannot listen on test port")
	a = _client(root)
	b = _client(_world())
	await _advance(3)
	# Exercise the address keypad. It must not depend on a software keyboard.
	_key(a, KEY_F2)
	_check(a.mode == Run.Mode.NETWORK and a.duel.visible, "F2 network setup")
	await _snap("address")
	_key(a, KEY_DELETE)
	_key(a, KEY_ENTER)
	_check(a.mode == Run.Mode.NETWORK and not a.connecting, "invalid address accepted")
	var center := (a.duel.size * 0.5).round()
	for digit in LOOPBACK:
		var index := a.duel.KEYS.find(digit)
		_tap(a, center + a.duel._key_rect(index).get_center())
	_check(a.duel.address == LOOPBACK, "numeric entry")
	a.navigate_back()
	_check(a.mode == Run.Mode.PAUSE, "Android back from keypad")
	if a.mobile:
		_tap(a, a.touch._area(3).get_center())
		_check(a.mode == Run.Mode.NETWORK, "touch network setup")
		a.navigate_back()
	_check(a.begin_match("invalid", PORT) != OK and not a.online and not a.connecting, "bad server")
	_check(a.begin_match(LOOPBACK, PORT) == OK, "first join failed")
	await _advance(30)
	_check(a.online and a.peers.size() == 1, "first client waiting for opponent")
	await _snap("waiting")
	_check(b.begin_match(LOOPBACK, PORT) == OK, "second join failed")
	await _advance(40)
	_check(a.online and b.online and a.peers.size() == 2 and b.peers.size() == 2, "roster")
	_check(a.local_slot == 0 and b.local_slot == 1, "distinct slots")
	_check(a.runner.position.distance_to(b.runner.position) > 40.0, "spawn separation")
	var third := _client(_world())
	third.begin_match(LOOPBACK, PORT)
	await _advance(45)
	_check(not third.online and not third.connecting and third.note.contains("FULL"), "room full")
	third.queue_free()
	# Reset keys and both map/menu overlays must not grant free movement or HP.
	var start := a.runner.position
	_key(a, KEY_R)
	_key(a, KEY_TAB)
	for i in 12:
		await physics_frame
		var cmd := Command.new()
		cmd.move.x = 1.0
		cmd.shoot = true
		a.step(cmd, DT)
		b.step(Command.new(), DT)
	_check(a.runner.position.distance_to(start) < 0.1 and a.combat.shots == 0, "map input leak")
	await _snap("map")
	_key(a, KEY_TAB)
	_key(a, KEY_ESCAPE)
	_key(a, KEY_R)
	_check(a.online and a.mode == Run.Mode.PAUSE, "pause respawn exploit")
	await _snap("pause")
	_key(a, KEY_ESCAPE)
	# Put both players at opposite ends of a straight part of Long A on the
	# server only. Clients learn the positions over ENet via reconciliation.
	for fighter: Host.Fighter in host.fighters.values():
		fighter.body.position = Vector3(36.5, 0.005, -25.0 - 12.0 * fighter.slot)
	await _advance(24)
	_check(absf(a.runner.position.x - 36.5) < 0.1 and absf(b.runner.position.x - 36.5) < 0.1, "reconciliation")
	await _face(a, b)
	await _face(b, a)
	await _advance(10)
	# Only B moves and shoots. A must hear both events from the ENet stream.
	a.sound.child_entered_tree.connect(_heard)
	a.sound.muted = false
	for tick in 32:
		await physics_frame
		var run := Command.new()
		run.move.x = 1.0
		run.sprint = true
		b.step(run, DT)
		a.step(Command.new(), DT)
	await _advance(16)
	_check(enemy_steps > 0 and enemy_shots == 0, "missing or incorrect opponent footsteps")
	await _face(a, b)
	await _snap("opponent")
	var old_life := a.life
	var old_pos := a.runner.position
	await _fire(b, a, 1)
	await _advance(15)
	_check(enemy_shots == 1, "opponent rifle sound missing or duplicated")
	a.sound.muted = true
	print("PASS: LAN opponent footsteps=", enemy_steps, " rifle=", enemy_shots)
	_check(a.runner.hp > 0 and a.runner.hp < 100 and b.combat.hits == 1, "HP and hit confirmation")
	await _snap("damage")
	var damaged := a.runner.hp
	_key(a, KEY_R)
	_check(a.runner.hp == damaged, "R restored HP")
	# Let the player settle between shots, aiming at the chest. Wait for
	# confirmed damage instead of assuming every round hits after recoil.
	for burst in 10:
		if a.runner.hp <= 0:
			break
		await _fire(b, a, 4)
		await _advance(22)
	await _advance(12)
	_check(a.runner.hp == 0 and a.respawn > 1.0, "automatic respawn countdown")
	_check(a.deaths == 1 and b.kills == 1 and a.rival_kills == 1, "score")
	_check(not a.hands or not a.hands.visible, "weapon visible after death")
	await _snap("death")
	await _advance(195)
	_check(a.runner.hp == 100 and a.life != old_life and a.deaths == 1, "new life")
	_check(a.runner.position.distance_to(old_pos) > 9.0, "same spawn")
	_check(a.runner.position.distance_to(b.runner.position) > 40.0, "unsafe respawn")
	_check(not a.hands or a.hands.visible, "missing weapon after respawn")
	await _snap("respawn")
	b.leave_match()
	await _advance(18)
	_check(a.peers.size() == 1 and not b.online and not a.rival.visible, "opponent departure")
	b.begin_match(LOOPBACK, PORT)
	await _advance(32)
	_check(a.peers.size() == 2 and b.online and a.online, "rejoin")
	_key(a, KEY_ESCAPE)
	if a.mobile:
		_tap(a, a.touch._area(1).get_center())
	else:
		_key(a, KEY_L)
	_check(not a.online and a.mode == Run.Mode.PLAY and a.local_slot == -1, "leave to free roam")
	b.leave_match()
	await _advance(10)
	_check(host.fighters.is_empty(), "server did not release slots")
	if not failed:
		print("PASS: deathmatch clients, lobby, live pause, health, kill, respawn, full room and rejoin")
	quit(1 if failed else 0)

func _aim(game: Run, target: Run) -> Vector2:
	var dir := target.runner.position + Vector3.UP * 1.15 - game.runner.eye()
	return Vector2(atan2(dir.z, dir.x) - game.runner.yaw, asin(dir.normalized().y) - game.runner.pitch)

func _face(game: Run, target: Run) -> void:
	await physics_frame
	var cmd := Command.new()
	cmd.look = _aim(game, target)
	game.step(cmd, DT)
	target.step(Command.new(), DT)

func _fire(game: Run, target: Run, steps: int) -> void:
	for i in steps:
		await physics_frame
		var cmd := Command.new()
		cmd.look = _aim(game, target)
		cmd.shoot = true
		game.step(cmd, DT)
		target.step(Command.new(), DT)
