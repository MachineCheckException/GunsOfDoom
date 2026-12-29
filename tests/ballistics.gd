extends SceneTree
## Direction queries must be repeatable even when the predicted client samples
## its aim more often than the server resolves shots.
const Ballistics = preload("res://logic/ballistics.gd")
var failed := false

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ballistics: ", label)
		failed = true

func _initialize() -> void:
	_check(Ballistics.cooldown_ticks(1) == 10 and Ballistics.cooldown_ticks(2) == 43, "cadence")
	_check(Ballistics.projectile_count(1) == 1 and Ballistics.projectile_count(2) == 9, "volley sizes")
	_check(Ballistics.base_damage(1) == 22 and Ballistics.base_damage(2) == 16, "mission damage")
	_check(Ballistics.damage(2, 10.0) == 8 and Ballistics.damage(2, 15.0) == 0, "arena falloff")
	var server := Ballistics.new()
	var client := Ballistics.new()
	# Reference samples from the original shot sequence. In particular a
	# centred first shot must still consume the two initial disk draws.
	var opening := client.directions(0.6, -0.23, true)
	_check(opening[1].distance_to(Vector3(0.806057, -0.196672, 0.558205)) < 0.000002, "first ring")
	client.kick(true)
	client.tick(0.06, Vector3(2, 0, 4), true, false)
	var moving := client.directions(0.6, -0.23, true)
	_check(moving[0].distance_to(Vector3(0.826681, -0.210197, 0.521935)) < 0.000002, "second centre")
	_check(moving[8].distance_to(Vector3(0.870625, -0.150535, 0.468350)) < 0.000002, "outer pellet")
	client.reset()
	for i in 96:
		var heavy := i % 5 == 3
		var yaw := -2.0 + 0.07 * i
		var pitch := sin(0.24 * i) * 1.55
		client.directions(yaw - 0.2, pitch, not heavy)
		var preview := client.directions(yaw, pitch, heavy)
		client.directions(yaw + 0.3, pitch, true)
		_check(preview == server.directions(yaw, pitch, heavy), "shot %d" % i)
		_check(preview.size() == Ballistics.projectile_count(2 if heavy else 1), "count")
		for model in [client, server]:
			model.kick(heavy)
			model.tick(0.14, Vector3.RIGHT if i % 3 == 0 else Vector3.ZERO, i % 7 != 0, i % 4 == 2)
	client.reset()
	_check(opening == client.directions(0.6, -0.23, true), "reset and previous volley ownership")
	if not failed:
		print("PASS: weapon balance, original pellet sequence and independent aim previews")
	quit(1 if failed else 0)
