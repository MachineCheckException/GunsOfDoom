extends SceneTree
## Direction queries must be repeatable even when the predicted client samples
## its aim more often than the server resolves shots.
const Ballistics = preload("res://logic/ballistics.gd")
var failed := false

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ballistics: ", label)
		failed = true

func _swap_recovery() -> void:
	for id in range(1, Ballistics.WEAPON_COUNT + 1):
		var original := Ballistics.new()
		var swapped := Ballistics.new()
		for gun in [original, swapped]:
			gun.profile = id
			for shot in 5:
				gun.kick(Ballistics.projectile_count(id) > 1)
		# Stowing the gun for any part of its recovery must give exactly
		# the same kick and bloom as waiting with it in hand.
		for tick in range(1, 44):
			if tick in [1, 3, 10, 23]:
				swapped.profile = id % Ballistics.WEAPON_COUNT + 1
				_check(swapped.heat == 0.0 and swapped.aim() == Vector2.ZERO, "clean second weapon")
			elif tick in [2, 8, 16, 43]:
				swapped.profile = id
			for gun in [original, swapped]:
				gun.tick(1.0 / 70.0, Vector3.ZERO, true, false)
			if swapped.profile == id:
				_check(original.heat == swapped.heat and original.aim() == swapped.aim(), "independent recovery")
		_check(swapped.heat == 0.0 and swapped.aim() == Vector2.ZERO, "stowed gun cooled")
		swapped.kick(Ballistics.projectile_count(id) > 1)
		swapped.profile = id % Ballistics.WEAPON_COUNT + 1
		swapped.reset()
		swapped.profile = id
		_check(swapped.heat == 0.0 and swapped.aim() == Vector2.ZERO, "respawn clears holstered guns")

func _initialize() -> void:
	_swap_recovery()
	_check(Ballistics.FIRE_TICKS.slice(0, 6) == [10, 43, 5, 31, 17, 8], "cadence")
	_check(Ballistics.REACH.slice(0, 6) == [180.0, 15.0, 46.0, 225.0, 36.0, 110.0], "weapon range limits")
	_check(Ballistics.damage(1, 35) == 22 and Ballistics.damage(1, 65) == 18, "rifle falloff")
	_check(Ballistics.damage(3, 10) == 14 and Ballistics.damage(3, 29) == 7, "SMG falloff")
	_check(Ballistics.damage(6, 26) == 18 and Ballistics.damage(6, 54) == 14, "RIVET range falloff")
	_check(Ballistics.capacity(6) == 100 and Ballistics.cooldown_ticks(6, 36) == 5, "RIVET box and sustained interval")
	_check(Ballistics.damage(4, 200, 1) == 100, "long-range marksman headshot")
	_check(Ballistics.damage(5, 9) == 9 and Ballistics.damage(5, 30) == 5, "starter falloff")
	for id in range(1, Ballistics.WEAPON_COUNT + 1):
		var metres := Ballistics.shot_range(id)
		_check(Ballistics.damage(id, metres) == 0 and Ballistics.damage(id, metres - 1) > 0, "effective limit")
	_check(Ballistics.projectile_count(1) == 1 and Ballistics.projectile_count(2) == 9 and Ballistics.projectile_count(Ballistics.DOUBLE) == 8, "volley sizes")
	_check(Ballistics.base_damage(1) == 22 and Ballistics.base_damage(2) == 16, "mission damage")
	_check(Ballistics.damage(2, 10.0) == 8 and Ballistics.damage(2, 15.0) == 0, "arena falloff")
	var server := Ballistics.new()
	var client := Ballistics.new()
	# Reference samples from the original shot sequence. In particular a
	# centred first shot must still consume the two initial disk draws.
	client.profile = 2
	var opening := client.directions(0.6, -0.23, true)
	_check(opening[1].distance_to(Vector3(0.806057, -0.196672, 0.558205)) < 0.000002, "first ring")
	client.kick(true)
	client.tick(0.06, Vector3(2, 0, 4), true, false)
	var moving := client.directions(0.6, -0.23, true)
	_check(moving[0].distance_to(Vector3(0.826681, -0.210197, 0.521935)) < 0.000002, "second centre")
	_check(moving[8].distance_to(Vector3(0.870625, -0.150535, 0.468350)) < 0.000002, "outer pellet")
	client.reset()
	for i in 96:
		var weapon := i % Ballistics.WEAPON_COUNT + 1
		var heavy := Ballistics.projectile_count(weapon) > 1
		for model in [client, server]:
			model.profile = weapon
			model.steady = (i % 4) / 3.0
		var yaw := -2.0 + 0.07 * i
		var pitch := sin(0.24 * i) * 1.55
		client.directions(yaw - 0.2, pitch, not heavy)
		var preview := client.directions(yaw, pitch, heavy)
		client.directions(yaw + 0.3, pitch, true)
		_check(preview == server.directions(yaw, pitch, heavy), "shot %d" % i)
		_check(preview.size() == Ballistics.projectile_count(weapon), "count")
		for model in [client, server]:
			model.kick(heavy)
			model.tick(0.14, Vector3.RIGHT if i % 3 == 0 else Vector3.ZERO, i % 7 != 0, i % 4 == 2)
	client.reset()
	client.profile = 2
	_check(opening == client.directions(0.6, -0.23, true), "reset and previous volley ownership")
	if not failed:
		print("PASS: weapon balance, original pellet sequence and independent aim previews")
	quit(1 if failed else 0)
