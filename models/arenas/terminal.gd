extends RefCounted
## A symmetric blockout first. All coordinates in metres, east/north/up.
static func blocks() -> Array:
	var pieces := [
		["Pavement", -24, -15, -0.35, 24, 15, 0],
		["Quay", -24, -15.3, -0.35, 24, -15, 4.2],
		["Transit", -24, 15, -0.35, 24, 15.3, 4.2],
		["Platform", -4, -3, 0, 4, 3, 0.8],
		["Screen", -2.5, 2.76, 0.8, 2.5, 3, 1.49],
		["Parapet", -2.5, -3, 0.8, 2.5, -2.76, 1.49],
	]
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
		for item: Array in wing:
			item[0] += suffix
			if side < 0:
				var x = item[1]
				item[1] = -item[4]
				item[4] = -x
			pieces.append(item)
	return pieces
