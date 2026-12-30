extends RefCounted
## Cross-shaped shelter. A continuous loop of over four metres surrounds the
## control room. Every specimen bay has doors to three different passages.
static func blocks() -> Array:
	var pieces := [
		["Pavement", -30, -24, -.42, 30, 24, 0],
		["Roof", -30, -24, 7.6, 30, 24, 8],
		["North", -30, 24, -.42, 30, 24.44, 7.6],
		["South", -30, -24.44, -.42, 30, -24, 7.6],
		["West", -30.44, -24.44, -.42, -30, 24.44, 7.6],
		["East", 30, -24.44, -.42, 30.44, 24.44, 7.6],
		["PumpNorth", -4.04, 14.8, 0, 4.04, 16.95, 4.6],
		["PumpSouth", -4.04, -16.95, 0, 4.04, -14.8, 4.6],
		["ConsoleNorth", -1.72, 6.24, 0, 1.72, 7.62, 1.98],
		["ConsoleSouth", -1.72, -7.62, 0, 1.72, -6.24, 1.98],
	]
	for side in [-1, 1]:
		var suffix := "West" if side < 0 else "East"
		var wing := [
			["Pump", 14.8, -4.04, 0, 16.95, 4.04, 4.6],
		]
		for k in 3:
			var row := 15.0 * (k - 1)
			wing.append(["Airlock%d" % k, 25, row - 3.05, 0, 26.2, row + 3.05, 4.92])
			if k < 2:
				wing.append(["Baffle%d" % k, 27.38, row + 7.3, 0, 30, row + 7.7, 4.92])
		var sector := [
			["Cabinet", 3.42, 3.42, 0, 4.76, 4.76, 1.18],
			["Boiler", 9.5, 2.12, 0, 11.35, 3.94, 3.6],
			["Isolation", 8.5, 16.25, 0, 17.8, 17.05, 5.84],
			["DoorIn", 8.5, 8.72, 0, 11.1, 9.52, 5.84],
			["DoorOut", 15.4, 8.72, 0, 17.8, 9.52, 5.84],
			["FrameOuter", 17.2, 13.99, 0, 17.8, 16.25, 5.84],
			["FrameInner", 8.5, 13.99, 0, 9.1, 16.25, 5.84],
			["Canopy", 8.5, 8.72, 5.84, 17.8, 17.05, 6.18],
			["Rack", 10.36, 15.37, 0, 15.94, 16.25, 2.36],
		]
		for src: Array in sector:
			var north := src.duplicate()
			north[0] += "North"
			wing.append(north)
			var south := src.duplicate()
			south[0] += "South"
			south[2] = -src[5]
			south[5] = -src[2]
			wing.append(south)
		for item: Array in wing:
			item[0] += suffix
			if side < 0:
				var x = item[1]
				item[1] = -item[4]
				item[4] = -x
			pieces.append(item)
	return pieces
