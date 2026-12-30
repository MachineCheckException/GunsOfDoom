extends RefCounted
## Pavement pieces are deliberately disjoint. Never fill the two courtyards.
static func blocks() -> Array:
	var pieces := [
		["PavementWest", -28, -15, -16, -9, 15, 0],
		["PavementEast", 9, -15, -16, 28, 15, 0],
		["PavementBridge", -9, -1.65, -0.3, 9, 1.65, 0],
		["PavementHelipad", -9, 7.8, -16, 9, 15, 0.6],
		["PavementService", -9, -15, -16, 9, -7.8, 0],
		["North", -28, 15, -1, 28, 15.26, 4.12],
		["South", -28, -15.26, -1, 28, -15, 4.12],
		["ServiceWall", -17.3, -8.13, 0, 17.3, -7.8, 3.75],
		["ServiceRoof", -17.3, -15, 3.75, 17.3, -7.8, 4.02],
		["Rack", -3.48, -15, 0, 3.48, -11.48, 3.75],
	]
	for side in [-1, 1]:
		var suffix := "West" if side < 0 else "East"
		var wing := [
			["Back", 28, -15.26, -1, 28.26, 15.26, 4.12],
			["Lift", 21.3, -2.53, 0, 23.41, 2.53, 3.76],
			["Duct", 9.82, -10.77, 0, 12.31, -8.13, 3.75],
			["Cabinet", 7.74, -15, 0, 11.6, -13.49, 2.48],
			["Step1", 9.65, 7.8, 0, 10.3, 14.95, .2],
			["Step2", 9, 7.8, 0, 9.65, 14.95, .4],
			["ACNorth", 12.52, 3.12, 0, 17.31, 5.94, 2.34],
			["ACSouth", 12.52, -5.94, 0, 17.31, -3.12, 2.34],
			["Beacon", 4.25, 12.25, .6, 8.53, 15, 2.98],
			["Box", 3.64, 7.82, .6, 6.37, 9.4, 1.89],
		]
		for row in [-1, 1]:
			var end := "South" if row < 0 else "North"
			wing.append(["Hatch" + end, 21.3, 10.46 * row - 2.4, 0, 23.41, 10.46 * row + 2.4, 3.76])
			wing.append(["Fin" + end, 25.55, row * 5.21 - .28, 0, 28, row * 5.21 + .28, 3.76])
		for item: Array in wing:
			item[0] += suffix
			if side < 0:
				var x = item[1]
				item[1] = -item[4]
				item[4] = -x
			pieces.append(item)
	return pieces
