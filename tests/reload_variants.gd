extends "res://tests/weapon_models.gd"
## Verify the timed pose against both local inventory and remote ammo data.
const Run = preload("res://logic/dust_run.gd")

class EffectProbe extends "res://logic/sound.gd":
	var heard: Array[String] = []
	func play(key: String) -> void:
		heard.append(key)

var effects := EffectProbe.new()
var checks := 0
var photos := ""

func _check(ok: bool, why: String) -> void:
	checks += 1
	super._check(ok, why)

func _capture(label: String) -> void:
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.save_png(photos.path_join(label + ".png")) == OK, "photo")

func _room_state() -> Dictionary:
	return {"gear": player.gear(), "extra": player.extra_gear(), "reload_ticks": player.reload_ticks,
			"weapon": player.weapon, "credits": player.credits}

func _local_cycle(id: int, rounds: int) -> void:
	player.equip_fixed(id)
	player.magazines[id - 1] = rounds
	player.tick_reload(true)
	effects.heard.clear()
	var total := Ballistics.reload_duration(id)
	var rewind := {}
	var pose: Transform3D
	_check(player.reload_ticks == total, "authoritative start")
	for tick in total:
		var now := tick / Wire.HZ
		hands.pose(player, now, 0)
		_check(not player.can_fire() and player.ammo() == rounds and player.reload_ticks == total - tick, "locked until final tick")
		var palm := hands._support.transform * Hands.HAND_STOP
		_check(palm.is_finite() and hands.transform.is_finite(), "finite pose")
		if rounds:
			_check(is_zero_approx(hands._bolt.position.z), "chamber stays closed")
		if tick == roundi(total * 0.325) and id != 2:
			if rounds:
				_check(palm.distance_to(hands._magazine.transform * Hands.MAG_GRIPS[id - 1]) < 0.002, "retain on way to belt")
			rewind = _room_state()
			pose = hands._support.transform
		if tick == roundi(total * 0.41) and id != 2:
			_check(hands._magazine.visible == (rounds == 0) and hands._spare.visible, "discard only empty magazine")
		if id == 2 and tick == roundi(total * 0.48):
			_check(hands._loading[0].visible, "first shell")
			_check(hands._loading[1].visible == (rounds < Ballistics.capacity(id) - 1), "only load missing shells")
		if tick == roundi(total * 0.8):
			if not rounds:
				_check(hands._bolt.position.z > Hands.BOLT_TRAVEL[id - 1] * 0.97, "dry rack")
			if not photos.is_empty() and id in [1, Ballistics.PISTOL, Ballistics.RIVET]:
				await _capture(Ballistics.weapon_name(id) + ("_partial" if rounds else "_empty"))
		player.tick_reload(false, effects)
	hands.pose(player, total / Wire.HZ, 0)
	_check(player.can_fire() and player.ammo() == Ballistics.capacity(id), "ready on server tick")
	_check(not hands._reloading and not hands._spare.visible, "all props returned")
	var expected := ["release", "insert", "latch"] if rounds else ["release", "insert", "rack", "latch"]
	_check(effects.heard == expected, "audio follows reload variant")
	if not rewind.is_empty():
		player.restore_gear(rewind)
		hands.pose(player, 0.0, 0)
		# Idle sway can adjust the elbow. The point of contact must remain
		# exact even when the old packet lands on another render frame.
		_check((hands._support.transform * Hands.HAND_STOP).is_equal_approx(pose * Hands.HAND_STOP), "rewind hand contact")
		hands.pose(player, (total - player.reload_ticks) / Wire.HZ, 0)
		_check(hands._support.transform.is_equal_approx(pose), "repeated pose at same time")
		if id != Ballistics.PISTOL:
			player.select(Ballistics.PISTOL, null)
			hands.pose(player, 0.01, 0)
			_check(not player.reload_ticks and not hands._reloading and not hands._spare.visible, "swap cancels without stale magazine")

func _remote_variants(ids: Array[int]) -> void:
	Rival.prepare_teams()
	var actor := Rival.new()
	root.add_child(actor)
	var state := {"slot": 30, "tick": 100, "team": 1, "bot": false,
			"life": 1, "hp": 100, "crouched": false, "grounded": true,
			"position": player.camera.to_global(Vector3(0, -1.6, -6.0)), "velocity": Vector3.ZERO,
			"yaw": 0.0, "pitch": 0.0}
	for id in ids:
		state.weapon = id
		state.reload_ticks = roundi(Ballistics.reload_duration(id) * 0.2)
		for rounds in [1, 0, -1]:
			state.life += 1
			state.tick += 2
			state.ammo = rounds
			actor.sync(state, 0)
			actor._action(0.8)
			var bolt := actor._pump if id == 2 else actor._bolt
			_check(is_zero_approx(bolt.position.z) == (rounds > 0), "remote variant including unknown bot ammo")
			actor._action(0.0)
	actor.free()

func _exercise() -> void:
	var ids: Array[int] = [1, 2, 3, Ballistics.PIKE, Ballistics.PISTOL, Ballistics.RIVET, Ballistics.TRIDENT]
	for id: int in [Ballistics.FANG, Ballistics.WHISPER]:
		if Ballistics.valid_weapon(id):
			ids.append(id)
	for id in ids:
		await _local_cycle(id, 0)
		await _local_cycle(id, Ballistics.capacity(id) - 1)
	await _local_cycle(2, 1)
	_remote_variants(ids)

func _drive() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	var game: Run = load("res://scenes/dust_run.tscn").instantiate()
	game.automated = true
	root.add_child(game)
	game.reset()
	game.change_mode(Run.Mode.PLAY)
	player = game.runner
	hands = game.hands
	await process_frame
	await _exercise()
	effects.free()
	game.free()
	if not failed:
		print("PASS reload variants ", checks, " checks, timers, sounds, local, remote, rollback, swap")
	quit(1 if failed else 0)
