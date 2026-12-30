extends RefCounted
## An enclosed turbine hall, protected maintenance passage and raised gallery.
## The two staircase pairs connect the gallery to both flanks and centre.
static func blocks() -> Array:
	var pieces := [
		["Pavement", -32, -18, -0.5, 32, 18, 0],
		["North", -32, 18, -0.5, 32, 18.4, 12],
		["South", -32, -18.4, -0.5, 32, -18, 12],
		["Roof", -32, -18, 12, 32, 18, 12.5],
		["Gallery", -14, -18, 0, 14, -8, 1.2],
		["Rail", -5.7, -8.24, 1.2, 5.7, -8, 2.31],
		["Pump", -4, 7.65, 0, 4, 8.19, 4.65],
		["BeaconA", -1.84, 15.86, 0, 1.84, 18, 4.3],
		["BeaconB", -1.84, -18, 1.2, 1.84, -15.86, 5.5],
	]
	for side in [-1, 1]:
		var suffix := "West" if side < 0 else "East"
		var wing := [
			["Back", 32, -18.4, -0.5, 32.4, 18.4, 12],
			["Service", 8.6, 7.65, 0, 22.35, 8.19, 4.65],
			["Insulator", 15.3, 8.19, 0, 16.8, 13.02, 4.65],
			["Locker", 8.65, 12.99, 0, 10.1, 18, 4.65],
			["MotorNorth", 13.3, 3.03, 0, 18.8, 5.65, 2.61],
			["MotorSouth", 13.3, -5.65, 0, 18.8, -3.03, 2.61],
			["TankNorth", 1.75, 3.11, 0, 4.16, 5.58, 4.18],
			["TankSouth", 1.75, -5.58, 0, 4.16, -3.11, 4.18],
			["Furnace", 10.25, -9.56, 1.2, 14, -8, 4.06],
			["Cabinet", 4.94, -18, 1.2, 8.05, -14.23, 3.56],
			["Press", 19.7, -16.9, 0, 22.2, -13.91, 4.23],
			["Fan", 18.9, 8.19, 0, 22.35, 12.16, 3.56],
		]
		for k in 5:
			var y := (k - 2) * 7.2
			wing.append(["Breaker%d" % (k + 1), 26.6, y - 2.18, 0, 27.72, y + 2.18, 3.54])
			if k < 4:
				wing.append(["Masonry%d" % (k + 1), 29.7, y + 3.35, 0, 32, y + 3.85, 5.7])
		for k in 5:
			var x := 14.0 + k * 0.6
			var y := -8.0 + k * 0.6
			var top := 1.0 - k * 0.2
			wing.append(["Stair%d" % k, x, -14.32, 0, x + 0.6, -10.48, top])
			wing.append(["Cross%d" % k, 6.08, y, 0, 9.91, y + 0.6, top])
		for item: Array in wing:
			item[0] += suffix
			if side < 0:
				var x = item[1]
				item[1] = -item[4]
				item[4] = -x
			pieces.append(item)
	return pieces
