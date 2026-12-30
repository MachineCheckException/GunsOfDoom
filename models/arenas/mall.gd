extends RefCounted
## A suspended gallery gives the northern aisle two genuinely usable floors.
static func blocks() -> Array:
	var pieces := [
		["Pavement", -27, -21, -.42, 27, 21, 0],
		["North", -27, 21, -.42, 27, 21.45, 11],
		["South", -27, -21.45, -.42, 27, -21, 11],
		["Roof", -27, -21, 11, 27, 21, 11.4],
		["Fountain", -2.22, -2.22, 0, 2.22, 2.22, .82],
		["Palm", -.35, -.35, .82, .35, .35, 5.94],
		["Gallery", -8.55, 6.9, 2.72, 8.55, 21, 3],
		["GlassFront", -3.42, 6.9, 3, 3.42, 7.08, 4.14],
		["Cafe", -2.98, 15.8, 0, 2.98, 17.74, 2.72],
		["Cinema", -3.52, 18.5, 3, 3.52, 21, 7.92],
		["Counter", -2.97, -16.96, 0, 2.97, -15.47, 2.42],
		["Arcade", -2.96, -9.47, 0, 2.96, -7.89, 3.4],
	]
	for side in [-1, 1]:
		var suffix := "West" if side < 0 else "East"
		var wing := [
			["Back", 27, -21.45, -.42, 27.42, 21.45, 11],
			["Books", 7.44, -10.53, 0, 13.41, -7.89, 3.72],
			["Front", 16.61, -10.22, 0, 17.72, -7.89, 3.72],
			["Stock", 7.54, -17.11, 0, 12.38, -14.4, 3.72],
			["Toys", 15.62, -17.11, 0, 17.72, -14.53, 3.72],
			["ShopTop", 3.01, -17.11, 3.72, 17.72, -7.89, 4.05],
			["Info", 11.14, 2.07, 0, 16.5, 5.95, 2.66],
			["Bench", 10.74, -5.86, 0, 15.16, -3.34, 1.24],
			["Kitchen", 11.04, 17.3, 0, 16.91, 21, 4.6],
			["Table", 4.83, 11.74, 0, 7.54, 15.85, 1.11],
			["Pillar", 7.82, 7.08, 0, 8.54, 7.8, 8.87],
			["PillarFar", 7.82, 17.3, 0, 8.54, 18, 8.87],
			["GlassSide", 8.37, 7.8, 3, 8.55, 11.69, 4.14],
			["GlassRear", 8.37, 15.9, 3, 8.55, 20.87, 4.14],
			["Lounge", 5.58, 16.52, 3, 7.38, 19.68, 4.14],
		]
		for k in 5:
			var y := (k - 2) * 8.0
			wing.append(["Booth%d" % (k + 1), 21, y - 2.5, 0, 22.86, y + 2.5, 3.44])
			if k < 4:
				wing.append(["ShopFin%d" % (k + 1), 24.36, y + 3.8, 0, 27, y + 4.2, 4.35])
		for k in 9:
			var x := 8.55 + k * .5
			var y := 6.9 - (k + 1) * .5
			var top := 2.7 - k * .3
			wing.append(["Balcony%d" % k, x, 11.79, 0, x + .5, 15.8, top])
			wing.append(["Atrium%d" % k, 3.65, y, 0, 7.41, y + .5, top])
		for item: Array in wing:
			item[0] += suffix
			if side < 0:
				var x = item[1]
				item[1] = -item[4]
				item[4] = -x
			pieces.append(item)
	return pieces
