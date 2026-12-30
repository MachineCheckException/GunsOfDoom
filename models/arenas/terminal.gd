extends RefCounted
## A symmetric blockout first. All coordinates in metres, east/north/up.
static func blocks(gray := false) -> Array:
	var pieces := [
		["Pavement", -24, -15, -0.35, 24, 15, 0],
		["Quay", -24, -15.3, -0.35, 24, -15, 4.2],
		["Transit", -24, 15, -0.35, 24, 15.3, 4.2],
		["Platform", -4, -3, 0, 4, 3, 0.8],
		["Screen", -2.5, 2.76, 0.8, 2.5, 3, 1.49],
		["Parapet", -2.5, -3, 0.8, 2.5, -2.76, 1.49],
	]
	if not gray:
		pieces[4] = ["Screen", -4, 2.7, 0.8, 4, 3, 3.8]
		pieces.append(["Transfer", -0.48, 9.66, 0, 0.48, 11.04, 2.4])
	for side in [-1, 1]:
		var suffix := "West" if side < 0 else "East"
		var wing := [
			["Back", 24, -15.3, -0.35, 24.3, 15.3, 4.2],
			["Gate", 18.8, -2.4, 0, 19.65, 2.4, 3.2],
			["Step1", 5.2, -2.6, 0, 5.8, 2.6, 0.2],
			["Step2", 4.6, -2.6, 0, 5.2, 2.6, 0.4],
			["Step3", 4, -2.6, 0, 4.6, 2.6, 0.6],
		]
		for row in [-1, 1]:
			var end := "South" if row < 0 else "North"
			wing.append(["Gate" + end, 18.8, 10.35 * row - 2.35, 0, 19.65, 10.35 * row + 2.35, 3.2])
			wing.append(["Divider" + end, 21, 5.15 * row - 0.3, 0, 24, 5.15 * row + 0.3, 3.2])
			wing.append(["Store" + end, 8, 4.6 * row - 1.4, 0, 15, 4.6 * row + 1.4, 2.82])
		if not gray:
			wing.append_array([
				["PassOuter", 2.3, 11.68, 0, 14.5, 11.88, 2.72],
				["PassInner", 2.3, 8.82, 0, 14.5, 9.02, 2.72],
				["PassRoof", 2.3, 8.82, 2.72, 14.5, 11.88, 2.94],
				["Stack", 2.3, 11.88, 0, 14.5, 15, 5.64],
				["Freight", 8.6, -7.94, 0, 12.6, -6.0, 1.48],
				["Bollard", 3.2, -15, 0, 6.4, -13.1, 2.35],
			])
		for item: Array in wing:
			item[0] += suffix
			if side < 0:
				var x = item[1]
				item[1] = -item[4]
				item[4] = -x
			pieces.append(item)
	return pieces
