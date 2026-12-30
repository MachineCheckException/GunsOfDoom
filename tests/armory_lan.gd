extends SceneTree
## Two complete clients on loopback. All spending comes from server-confirmed
## kills and respawns, including the first rifle after losing a duel.
const Host = preload("res://logic/arena_server.gd")
const Run = preload("res://logic/dust_run.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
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

func _starter(body: Runner, balance: int) -> bool:
	return body.owned_mask == 16 and body.weapon == 5 and body.ammo() == 30 \
		and body.armor == 0 and body.reload_ticks == 0 and body.credits == balance

func _buy(item: int, before: int, after: int, shield := 0) -> void:
	var equipped := a.runner.weapon
	var old_shield := a.runner.armor
	var other_balance := b.runner.credits
	var other_life := b.life
	_tap(a.touch.armory.get_center())
	_check(a.mode == Run.Mode.ARMORY and a.armory.credits == before and a.armory.armor == old_shield, "shop opened at authoritative balance")
	await _step(3)
	await _capture("store_%d" % item)
	_tap((a.armory.size * 0.5).round() + a.armory.weapon_button(item).get_center())
	_check(a.mode == Run.Mode.PLAY and not a.runner.has_weapon(item) and a.runner.armor == old_shield and a.runner.credits == before, "no local grant")
	# Simulate a duplicate tap in transit, still one purchase.
	_check(a.arena.buy_weapon(item), "duplicate request sent")
	await _step(31)
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	_check(a.runner.credits == after and auth.credits == after and a.hud._inventory.x == after, "single debit %d" % item)
	if shield:
		_check(a.runner.armor == shield and auth.armor == shield and a.hud._vitals.z == shield, "shield equipped and shown")
	else:
		equipped = item
		_check(a.runner.has_weapon(item) and auth.has_weapon(item) and a.runner.armor == old_shield, "purchased weapon keeps shield")
	if b.life != other_life:
		other_balance = Ballistics.respawn_credits(other_balance)
	_check(a.runner.weapon == equipped and b.rival.weapon == equipped and auth.weapon == equipped and b.runner.credits == other_balance, "equipped weapon %d replicated" % item)
	await _capture("equipped_%d" % item)

func _earn_pike() -> void:
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	for n in 3:
		if n:
			await _stage()
		if n == 2:
			await _step(20, a, 1.12)
			_check(b.runner.hp == 91 and a.hit_zone == Hit.BODY and a.hit_damage == 9, "DART body")
			await _step(20, a, 0.42)
			_check(b.runner.hp == 85 and a.hit_zone == Hit.LEGS and a.hit_damage == 6, "DART legs")
		# Six headshots cost exactly six rounds. Only the remaining 15 HP
		# count on the last hit. In round three 9 + 6 + 5 * 17 = 100.
		var remaining := b.runner.hp
		while remaining > 0:
			var damage := mini(17, remaining)
			if n == 0:
				var rounds := a.runner.ammo()
				await _step(17, a, 1.60, true)
				_check(a.runner.ammo() == rounds - 1 and auth.ammo() == rounds - 1, "one held DART shot every 17 ticks")
			else:
				await _step(20, a)
			remaining -= damage
			_check(b.runner.hp == remaining and a.hit_zone == Hit.HEAD and a.hit_damage == damage and a.hit_time > 0, "DART head feedback at %d HP" % remaining)
			var wallet := (n + int(remaining == 0)) * Ballistics.KILL_REWARD
			_check(a.runner.credits == wallet and auth.credits == wallet, "only the lethal shot pays")
			if n == 0 and remaining == 83:
				await _capture("headshot")
		_check(a.note.begins_with("В голову") and a.kills == n + 1, "DART head kill")
		_check(a.income_reason == Ballistics.Income.KILL and a.income_amount == 150 and a.income_ticks > 0,
			"private kill receipt")
		if not n:
			await _capture("kill")
		await _step(181)
		_check(b.runner.credits == 150 + 75 * n and b.income_ticks > 0 and b.income_reason == Ballistics.Income.RESPAWN
			and b.income_amount == (150 if n == 0 else 75), "single respawn payment and HUD amount")
	await _stage()
	_check(a.runner.ammo() == 11 and auth.ammo() == 11, "no magazine reset on opponent respawn")

func _reload_in_aim() -> void:
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	_tap(a.touch.aim_button)
	await _step(18)
	_check(a.runner.aim_blend == 1.0 and auth.aim_blend == 1.0, "DART aim raised")
	_tap(a.touch.reload_button)
	await _step(40, a, 1.12, true)
	_check(a.runner.reload_ticks > 0 and auth.reload_ticks > 0 and b.rival._reload_ticks > 0 and b.runner.hp == 100, "reload shown to both peers, firing locked")
	_check(a.waiting_for_aim() and a.hud._reload_aim and a.runner.aim_blend == 0.0 and auth.aim_blend == 0.0, "reload lowers aim, HUD promises return")
	await _capture("reload")
	await _step(54)
	_check(a.runner.ammo() == 30 and auth.ammo() == 30, "manual reload replicated")
	_check(not a.waiting_for_aim() and not a.hud._reload_aim and a.runner.aim_blend == 1.0 and auth.aim_blend == 1.0, "manual reload restored aim on both sides")

func _pike_and_shields() -> void:
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	await _buy(4, 450, 100)
	_check(not a.touch.aim_requested() and auth.aim_blend == 0.0 and a.runner.aim_blend == 0.0, "shop drops aim on both sides")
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
	_check(b.defeat_detail == "PIKE     В голову с 9 м", "replicated weapon, zone and distance")
	_tap(a.touch.reload_button)
	await _step(34)
	_check(a.waiting_for_aim() and not a.scope_active() and not a.hud._optic.visible and auth.aim_blend == 0.0, "PIKE optic lowered while reloading")
	await _step(147)
	_check(a.scope_active() and a.hud._optic.visible and auth.aim_blend == 1.0 and a.runner.ammo() == 30, "PIKE scope returned after manual reload")
	await _stage()
	await _step(12, a)
	_check(b.runner.hp == 0 and a.runner.credits == 400, "second PIKE headshot funds equipment")
	await _buy(Ballistics.LIGHT_SHIELD, 400, 325, 25)
	await _buy(Ballistics.HEAVY_SHIELD, 325, 200, 50)
	_check(a.arena.buy_weapon(Ballistics.LIGHT_SHIELD), "downgrade request sent")
	await _step(10)
	_check(a.runner.armor == 50 and a.runner.credits == 200 and auth.credits == 200, "server refused shield downgrade")

func _viper() -> void:
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	await _buy(3, 200, 0)
	_check(a.runner.owned_mask == 28 and auth.owned_mask == 28, "PIKE, VIPER and DART only")
	await _step(155)
	await _stage()
	_check(b.defeat_detail.is_empty(), "old defeat details cleared on respawn")
	await _step(9, a, 0.42)
	_check(b.runner.hp == 90 and a.hit_zone == Hit.LEGS and a.hit_damage == 10, "SMG leg hit")
	await _step(11, a, 1.12)
	_check(b.runner.hp == 76 and a.hit_zone == Hit.BODY and a.hit_damage == 14, "SMG chest hit")
	_check(a.runner.credits == 0, "body and leg hits do not fund purchases")
	await _step(32)
	# Empty the SMG into the sky, then continue holding through the reload.
	var fired := a.combat.shots
	await _step(155, a, 90.0, true)
	_check(a.combat.shots == fired + 28 and a.runner.ammo() == 0 and auth.ammo() == 0 and a.runner.reload_ticks > 0, "exact 30-round clip including first two hits")
	await _step(93, a, 90.0, true)
	await _step(12)
	_check(a.runner.ammo() > 0 and a.runner.ammo() < 30 and auth.ammo() == a.runner.ammo(), "auto reload and resume on held trigger")

func _shield_and_death() -> void:
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	var life := a.life
	var before := b.runner.credits
	a.runner.yaw = -PI * 0.5 + 0.25
	a.runner.pitch = -0.07
	_tap(a.touch.aim_button)
	await _step(15)
	await _step(20, b)
	_check(a.incoming_ticks > 0 and a.incoming.is_equal_approx(Vector2.UP), "incoming fire points to shooter")
	_check(a.runner.hp == 100 and a.runner.armor == 33 and auth.armor == 33 and a.hud._vitals.z == 33, "shield absorbs first hit")
	_check(b.runner.credits == before and b.hit_shield == Host.Wire.SHIELD_HIT and b.hud._hit_shield == Host.Wire.SHIELD_HIT, "shield hit marker without money")
	await _capture("threat")
	await _step(20, b)
	_check(a.runner.hp == 100 and a.runner.armor == 16 and b.runner.credits == before, "shield absorbs second hit")
	await _step(20, b)
	_check(a.runner.hp == 99 and a.runner.armor == 0 and auth.armor == 0 and a.note == "Щит пробит", "break spills one point into HP")
	_check(b.runner.credits == before and b.hit_shield == Host.Wire.SHIELD_BROKEN and b.hud._hit_shield == Host.Wire.SHIELD_BROKEN, "shield break marker without money")
	for i in 6:
		await _step(20, b)
	_check(a.runner.hp == 0 and b.runner.credits == before + 150 and b.hit_damage == 14, "shielded victim pays one kill")
	_check(_starter(a.runner, 0) and _starter(auth, 0), "death strips purchases, stipend awaits next life")
	_check(a.runner.aim_blend == 0.0 and not a.touch.aim_requested(), "death clears the lens and touch latch")
	await _capture("defeat")
	await _step(181)
	_check(a.life != life and a.runner.hp == 100 and _starter(a.runner, 150) and _starter(auth, 150), "losing all gear leaves enough to buy PULSE")
	_check(a.income_reason == Ballistics.Income.RESPAWN and a.income_amount == 150 and a.income_ticks > 0, "respawn receipt")
	await _capture("respawn")
	_tap(a.touch.armory.get_center())
	_check(a.mode == Run.Mode.ARMORY and a.armory.owned_mask == 16 and a.armory.armor == 0 and a.armory.credits == 150, "shop after death")
	_tap((a.armory.size * 0.5).round() + a.armory.weapon_button(3).get_center())
	_check(a.mode == Run.Mode.ARMORY and a._awaiting_weapon == 0, "unaffordable VIPER is disabled")
	a.navigate_back()
	await _buy(1, 150, 0)
	_check(a.runner.weapon == 1 and a.runner.ammo() == 30, "repurchase after a lost duel")

func _rivet() -> void:
	var auth := host.fighters[a.arena._peer.get_unique_id()].body
	await _buy(Ballistics.RIVET, 450, 50)
	_check(a.runner.ammo() == 100 and auth.ammo() == 100 and a.runner.spin == 0, "RIVET starts cold with a full box")
	a.runner.yaw = -PI * 0.5
	a.runner.pitch = -0.05
	await _step(a.note_time + 2)
	await _capture("rivet")
	_tap(a.touch.aim_button)
	await _step(22)
	await _step(14, a, 1.12)
	_check(a.runner.ammo() == 99 and auth.ammo() == 99 and b.runner.hp == 82 and a.runner.credits == 50,
		"RIVET torso hit does not pay")
	_tap(a.touch.reload_button)
	await _step(112)
	_check(a.runner.reload_ticks > 0 and b.rival._reload_ticks > 0 and auth.reload_ticks > 0 and a.waiting_for_aim(),
		"reload with 99 rounds left reaches the other client")
	await _capture("rivet_box")
	await _step(162)
	_check(a.runner.ammo() == 100 and auth.ammo() == 100 and a.runner.aim_blend == 1 and auth.aim_blend == 1,
		"manual box change and ADS restore")
	await _capture("rivet_aim")
	_tap(a.touch.aim_button)
	await _step(11)
	# Aim across Long A, clear of the second client. Keep fire pressed from
	# a cold start through the final link and the automatic reload.
	a.runner.yaw = -PI * 0.5 + 0.58
	a.runner.pitch = -0.11
	var fired := a.combat.shots
	for tick in 520:
		await physics_frame
		var cmd := a.take_command()
		cmd.shoot = true
		a.step(cmd, DT)
		b.step(b.take_command(), DT)
		if tick == 49:
			_check(a.runner.spin == Ballistics.RAMP_MAX and auth.spin == Ballistics.RAMP_MAX, "RIVET reaches full rate on both peers")
			await _capture("rivet_burst")
		if tick == 251:
			_check(a.runner.ammo() > 0 and a.runner.ammo() < 70 and b.rival.weapon == Ballistics.RIVET,
				"box below 7-bit boundary, remote weapon retained")
	_check(a.combat.shots - fired == 100 and a.runner.ammo() == 0 and auth.ammo() == 0
		and a.runner.reload_ticks > 0 and auth.reload_ticks > 0 and b.rival._reload_ticks > 0
		and a.runner.spin == 0 and auth.spin == 0, "exact 100 confirmed shots followed by a cold auto reload")
	await _step(249)
	_check(a.runner.ammo() == 100 and auth.ammo() == 100 and b.runner.hp == 82, "no extra rounds during reload")
	for i in 6:
		await _step(20, b)
	_check(_starter(a.runner, 50) and _starter(auth, 50) and a.runner.spin == 0 and auth.spin == 0,
		"RIVET and spin lost on death, unspent credits retained")
	await _step(180)
	_check(_starter(a.runner, 150) and _starter(auth, 150) and a.income_amount == 100,
		"50 retained plus exactly 100 for the next rifle")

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
	_check(_starter(a.runner, 0) and _starter(b.runner, 0) and _starter(auth, 0), "DART only on join")
	_check(Ballistics.cooldown_ticks(5) == 17, "DART fire interval")
	_check(a.arena.buy_weapon(4), "unfunded request sent")
	await _stage()
	_check(not a.runner.has_weapon(4) and not auth.has_weapon(4), "server refused unfunded order")
	await _earn_pike()
	await _reload_in_aim()
	var rivet := "--rivet" in OS.get_cmdline_user_args()
	if rivet:
		await _rivet()
	else:
		await _pike_and_shields()
		await _viper()
		await _shield_and_death()
	a.leave_match()
	await _step(22)
	_check(a.begin_match("127.0.0.1", PORT) == OK, "rejoin")
	await _step(34)
	_check(a.online and _starter(a.runner, 0), "new session resets wallet")
	a.leave_match()
	b.leave_match()
	await _step(8)
	if not failed and rivet:
		print("PASS: ENet RIVET earned purchase, remote rig, 100 shots, manual and automatic reload, ADS, death and reconnect")
	elif not failed:
		print("PASS: ENet duel, six kills, DART hits, aim after reload, PIKE/VIPER, shield upgrades and break, loss on death and reconnect")
	quit(1 if failed else 0)
