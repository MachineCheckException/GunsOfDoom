extends SceneTree
## Two complete clients on loopback. No grants: all money in this test
## comes from confirmed hits on the other client. Optional GPU captures.
const Host = preload("res://logic/arena_server.gd")
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const Hit = preload("res://logic/hit_zones.gd")
const Scene := preload("res://scenes/dust_run.tscn")
const PORT := 31847
const DT := 1.0 / Host.Wire.HZ
var host := Host.new()
var a: Run
var b: Run
var failed := false
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _world() -> SubViewport:
	var world := SubViewport.new()
	world.own_world_3d = true
	world.size = Vector2i(585, 270)
	world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(world)
	return world

func _client(view: Viewport) -> Run:
	var player: Run = Scene.instantiate()
	player.automated = true
	view.add_child(player)
	_check(player.begin_match("127.0.0.1", PORT) == OK, "connect")
	return player

func _check(ok: bool, why: String) -> void:
	if not ok:
		if not failed:
			printerr("FAIL armory LAN: ", why, " tick ", host.tick)
		failed = true
		quit(1)

func _capture(name: String) -> void:
	if photos.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("loadout_" + name + ".png")) == OK, "screenshot")

func _tap(point: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 3
		event.position = point
		event.pressed = down
		a._input(event)

func _step(count: int, shooter: Run = null, height := 1.60, hold := false) -> void:
	for tick in count:
		await physics_frame
		for game: Run in [a, b]:
			var cmd := game.take_command()
			if game == shooter:
				var target := b if shooter == a else a
				var direction := (target.runner.position + Vector3.UP * height - game.runner.eye()).normalized()
				cmd.look = Vector2(atan2(direction.z, direction.x) - game.runner.yaw, asin(direction.y) - game.runner.pitch)
				cmd.shoot = tick == 0 or hold
			game.step(cmd, DT)

func _stage() -> void:
	# Two ends of a clear stretch of Long A. Move only authoritative bodies.
	var first := host.fighters[a.arena._peer.get_unique_id()]
	var second := host.fighters[b.arena._peer.get_unique_id()]
	first.body.position = Vector3(36.5, 0.005, -25)
	second.body.position = Vector3(36.5, 0.005, -34)
	first.body.velocity = Vector3.ZERO
	second.body.velocity = Vector3.ZERO
	await _step(24)
	_check(a.runner.hp == 100 and b.runner.hp == 100, "fresh duelists")
	_check(a.runner.position.distance_to(first.body.position) < 0.03 and b.runner.position.distance_to(second.body.position) < 0.03, "positions settled")

func _buy(weapon: int, before: int, after: int) -> void:
	_tap(a.touch.armory.get_center())
	_check(a.mode == Run.Mode.ARMORY and a.armory.credits == before, "shop opened at authoritative balance")
	await _step(3)
	await _capture("store_%d" % weapon)
	_tap((a.armory.size * 0.5).round() + a.armory.weapon_button(weapon).get_center())
	_check(a.mode == Run.Mode.PLAY and not a.runner.has_weapon(weapon) and a.runner.credits == before, "no local grant")
	# Simulate a duplicate tap in transit, still one purchase.
	_check(a.arena.buy_weapon(weapon), "duplicate request sent")
	await _step(31)
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	_check(a.runner.has_weapon(weapon) and a.runner.weapon == weapon and a.runner.credits == after and auth.credits == after, "single debit and equip")
	_check(b.rival.weapon == weapon and auth.weapon == weapon and b.runner.credits == 0, "observer sees equipped weapon")
	await _capture("equipped_%d" % weapon)

func _run() -> void:
	_world().add_child(host)
	host._rng.seed = 7115
	_check(host.listen("127.0.0.1", PORT) == OK, "server listen")
	a = _client(root)
	b = _client(_world())
	await _step(40)
	_check(a.online and b.online and a.arena._packed and b.arena._packed, "both clients ready")
	_check(a.arena.aim_enabled and b.arena.aim_enabled, "both clients negotiated aim")
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	_check(a.runner.owned_mask == 3 and a.runner.credits == 0 and b.runner.owned_mask == 3, "new wallets")
	_check(a.arena.buy_weapon(4), "unfunded request sent")
	await _stage()
	_check(not a.runner.has_weapon(4) and not auth.has_weapon(4), "server refused unfunded order")
	for n in 3:
		if n:
			await _stage()
		await _step(12, a)
		_check(b.runner.hp == 45 and a.hit_zone == Hit.HEAD and a.hit_damage == 55 and a.hit_time > 0, "head damage feedback")
		if n == 0:
			await _capture("headshot")
		await _step(12, a)
		_check(b.runner.hp == 0 and a.hit_zone == Hit.HEAD and a.hit_damage == 45 and a.note.begins_with("HEADSHOT"), "head kill")
		_check(a.runner.credits == (n + 1) * 150 and auth.credits == a.runner.credits, "actual damage and kill reward")
		await _step(181)
	await _stage()
	_check(a.runner.ammo() == 24 and auth.ammo() == 24, "no magazine reset on opponent respawn")
	_tap(a.touch.reload_button)
	await _step(50, a, 1.12, true)
	_check(a.runner.reload_ticks > 0 and auth.reload_ticks > 0 and b.rival._reload_ticks > 0 and b.runner.hp == 100, "reload shown to both peers, firing locked")
	await _capture("reload")
	await _step(85)
	_check(a.runner.ammo() == 30 and auth.ammo() == 30, "manual reload replicated")
	await _buy(4, 450, 100)
	a.runner.yaw = -PI * 0.5
	a.runner.pitch = 0.0
	_tap(a.touch.aim_button)
	await _step(27)
	_check(a.scope_active() and is_equal_approx(auth.aim_blend, 1.0), "PIKE raised by tap on client and server")
	_check(a.scope_range == 9, "range to opponent before the wall")
	if not photos.is_empty():
		await _step(a.note_time + 2)
	await _capture("sight")
	await _step(12, a)
	_check(b.runner.hp == 0 and a.runner.credits == 250 and a.hit_damage == 100, "marksman headshot")
	_check(b.defeat_detail == "PIKE  /  HEADSHOT  /  9 M", "replicated weapon, zone and distance")
	await _buy(3, 250, 50)
	_check(not a.touch._aiming() and auth.aim_blend == 0.0 and a.runner.aim_blend == 0.0, "shop drops aim on both sides")
	await _step(155)
	await _stage()
	_check(b.defeat_detail.is_empty(), "old defeat details cleared on respawn")
	await _step(9, a, 0.42)
	_check(b.runner.hp == 90 and a.hit_zone == Hit.LEGS and a.hit_damage == 10, "SMG leg hit")
	await _step(11, a, 1.12)
	_check(b.runner.hp == 76 and a.hit_zone == Hit.BODY and a.hit_damage == 14, "SMG chest hit")
	await _step(32)
	# Empty the SMG into the sky, then continue holding through the reload.
	var fired := a.combat.shots
	await _step(155, a, 90.0, true)
	_check(a.combat.shots == fired + 28 and a.runner.ammo() == 0 and auth.ammo() == 0 and a.runner.reload_ticks > 0, "exact 30-round clip including first two hits")
	await _step(93, a, 90.0, true)
	await _step(12)
	_check(a.runner.ammo() > 0 and a.runner.ammo() < 30 and auth.ammo() == a.runner.ammo(), "auto reload and resume on held trigger")
	var life := a.life
	a.runner.yaw = -PI * 0.5 + 0.25
	a.runner.pitch = -0.07
	_tap(a.touch.aim_button)
	await _step(15)
	await _step(12, b)
	_check(a.incoming_ticks > 0 and a.incoming.is_equal_approx(Vector2.UP), "incoming fire points to shooter")
	await _capture("threat")
	await _step(12, b)
	_check(a.runner.hp == 0 and b.runner.credits == 150, "other player earned separate wallet")
	_check(a.runner.aim_blend == 0.0 and not a.touch._aiming(), "death clears the lens and touch latch")
	await _capture("defeat")
	await _step(181)
	_check(a.life != life and a.runner.hp == 100 and a.runner.weapon == 3 and a.runner.ammo() == 30 and a.runner.credits == 74 and a.runner.owned_mask == 15, "respawn keeps wallet and purchases")
	a.leave_match()
	await _step(22)
	_check(a.begin_match("127.0.0.1", PORT) == OK, "rejoin")
	await _step(34)
	_check(a.online and a.runner.owned_mask == 3 and a.runner.credits == 0 and a.runner.weapon == 1, "new session resets purchase state")
	a.leave_match()
	b.leave_match()
	await _step(8)
	if not failed:
		print("PASS: real ENet shop, four kills, head/body/leg feedback, replicated reloads, purchases, death and reconnect")
	quit(1 if failed else 0)
