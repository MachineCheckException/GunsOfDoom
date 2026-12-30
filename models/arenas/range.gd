extends RefCounted
## The firing plane is y = 0. Low benches leave the centreline clear for
## low shots and close-range knife exercises. All dimensions in m.
static func blocks() -> Array:
	var pieces := [
		["Pavement", -8, -6, -.42, 8, 46, 0],
		["North", -8, 46, -.42, 8, 46.4, 8],
		["South", -8, -6.4, -.42, 8, -6, 8],
		["Roof", -8, -6, 8, 8, 46, 8.44],
		["Scoreboard", -3.08, -6, 0, 3.08, -5.64, 3.32],
		["Trap", -5.42, 44.65, 0, 5.42, 46, 5.4],
	]
	for side in [-1, 1]:
		var suffix := "West" if side < 0 else "East"
		var wing := [
			["Back", 8, -6.4, -.42, 8.44, 46.4, 8],
			["Liner", 7.65, .76, 0, 8, 44.65, 5.46],
			["Divider", 3.31, -2.42, 0, 3.59, .54, 2.85],
			["Bench", 3.59, -.35, 0, 6.28, .54, .97],
			["Locker", 7.12, -5.62, 0, 8, -1.32, 2.47],
			["Bags", 4.77, -5.9, 0, 6.62, -4.97, 1.48],
		]
		for distance in [3, 5, 10, 20, 30, 40]:
			wing.append(["Post%d" % distance, 7.17, distance - .24, 0, 7.65, distance + .24, 7.72])
		for item: Array in wing:
			item[0] += suffix
			if side < 0:
				var x = item[1]
				item[1] = -item[4]
				item[4] = -x
			pieces.append(item)
	return pieces
