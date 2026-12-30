extends RefCounted
## Foot positions in metres. The main lane runs from red to yellow. Both
## branches start on it, so each team can reach either site in reverse.

const FULL := {
	"center": Vector3(-10, 0, -10),
	"route": [
		Vector3(-38.75, 3.2, 17.5), Vector3(-29, 3.2, 18), Vector3(-21.25, 3.2, 18),
		Vector3(-12.8, 3.2, 17.85), Vector3(-11.25, 2.8, 18.8), Vector3(-4.375, 1.1, 17.2),
		Vector3(1.375, 0, 17.875), Vector3(1.375, 0, 14.05), Vector3(-10.3, 0, 14),
		Vector3(-10.65, 0, 10.075), Vector3(-10.4, 0, 3.2), Vector3(-10.725, 0, -3.35),
		Vector3(-10, 0, -10), Vector3(-10, 0, -19.2), Vector3(-10, -0.73125, -22.125),
		Vector3(-10.5, -3.2, -32), Vector3(-10.5, -3.2, -33.5), Vector3(-8.5, -3.2, -37.5),
		Vector3(-8.45, -3.2, -39.75), Vector3(-9.7, -3.2, -40.75), Vector3(-10.825, -3.2, -41.75),
		Vector3(-10.35, -3.2, -45), Vector3(-10.25, -3.2, -51), Vector3(-10, -3.2, -53.875),
		Vector3(2.625, -3.2, -53.875), Vector3(9.5, -3.2, -55),
	],
	"to_a": [
		Vector3(-10, 0, -10), Vector3(-5.25, 0, -15.3), Vector3(-5, 0, -27.5),
		Vector3(-4.025, 0, -36), Vector3(-1.875, 0, -37.25), Vector3(7.725, 0, -38.25),
		Vector3(7.775, 0, -40.5), Vector3(8, 2.4, -45.05), Vector3(8, 2.4, -45.5),
		Vector3(9.225, 2.4, -49.5), Vector3(11, 2.4, -57.75), Vector3(10.675, 2.4, -64.25),
		Vector3(16.625, 2.4, -66.25), Vector3(24.95, 2.4, -65.6), Vector3(28.5, 2.4, -64.5),
		Vector3(29.55, 2.4, -60.15),
	],
	"to_b": [
		Vector3(-10, -3.2, -53.875), Vector3(-18.875, -3.2, -54.75), Vector3(-29.25, 0, -55.6),
		Vector3(-31.7, 0, -55.45), Vector3(-32.8, 0, -54.4), Vector3(-33.9, 0, -53.35),
		Vector3(-35.25, 0, -53.25), Vector3(-38.75, 0, -56), Vector3(-38.75, 0, -67),
		Vector3(-40, 0, -67.2),
	],
}

const LONG := {
	"center": Vector3(34.75, 0, -35.4),
	"route": [
		Vector3(16, 0, -22.75), Vector3(32, 0, -21.5), Vector3(32.25, 0, -28),
		Vector3(33.7, 0, -28), Vector3(34.75, 0, -35.4), Vector3(33.7, 0, -37.25),
		Vector3(33.7, 0, -52.875), Vector3(32, 0, -52.6), Vector3(25.6, 0, -52.5),
		Vector3(12.8, -3.2, -52.5), Vector3(10.175, -3.2, -54),
	],
	"to_a": [
		Vector3(33.7, 0, -28), Vector3(35.75, 0, -29.5),
	],
	"to_b": [
		Vector3(33.7, 0, -52.875), Vector3(35.75, 0, -50),
	],
}

const MID := {
	"center": Vector3(-7.9, 0, -17.25),
	"route": [
		Vector3(-13.1, 0, -12.5), Vector3(-12.1, 0, -14.6), Vector3(-7.9, 0, -17.25),
		Vector3(-11.35, 0, -17.5), Vector3(-11.35, 0, -18.5), Vector3(-11.35, -3.2, -32),
		Vector3(-11.35, -3.2, -33.75), Vector3(-11.35, -3.2, -35.5), Vector3(-15.05, -2.8, -34.75),
	],
	"to_a": [
		Vector3(-7.9, 0, -17.25), Vector3(-3.9, 0, -17.5), Vector3(-4.4, 0, -24),
	],
	"to_b": [
		Vector3(-11.35, -3.2, -33.75), Vector3(-10.8, -3.2, -34),
	],
}

const TUNNELS := {
	"center": Vector3(-45.25, 0.8, -31.375),
	"route": [
		Vector3(-41.5, 0.8, -22.75), Vector3(-40.7, 0.8, -26), Vector3(-38.5, 0.8, -26.8),
		Vector3(-38.75, 0.8, -30.9), Vector3(-44.25, 0.8, -30.9), Vector3(-45.25, 0.8, -31.375),
		Vector3(-46.5, 0.8, -30.9), Vector3(-46.5, 0.8, -32.5), Vector3(-48.65, 0.8, -33.55),
		Vector3(-48.65, 0.8, -37.1), Vector3(-49.4, 0.8, -37.85),
	],
	"to_a": [
		Vector3(-38.5, 0.8, -26.8), Vector3(-38.6, 0.8, -29.8),
	],
	"to_b": [
		Vector3(-38.5, 0.8, -26.8), Vector3(-43.25, 0.8, -26.6),
	],
}

const SITE_B := {
	"center": Vector3(-47.6, 0.8, -65.6),
	"route": [
		Vector3(-46.3, 0, -52), Vector3(-45.8, 0, -57.1), Vector3(-48.25, 0, -58.25),
		Vector3(-48.25, 0, -59.875), Vector3(-48.25, 0.8, -61.15), Vector3(-48.25, 0.8, -62.5),
		Vector3(-47.6, 0.8, -65.6), Vector3(-45.5, 0.8, -67.2), Vector3(-44.8, 0.8, -67.2),
		Vector3(-43.2, 1.6, -67.2), Vector3(-40.5, 0, -67.2), Vector3(-38.3, 0, -67.2),
		Vector3(-38.3, 0, -59.5), Vector3(-40.7, 0, -57.45), Vector3(-40.2, 0, -52.25),
	],
	"to_a": [
		Vector3(-40.7, 0, -57.45), Vector3(-41.25, 0, -59.25),
	],
	"to_b": [
		Vector3(-38.3, 0, -67.2), Vector3(-38.3, 0, -64.25),
	],
}

const TERMINAL := {
	"center": Vector3(0, 0.8, 0),
	"route": [
		Vector3(-21.8, 0, 0), Vector3(-20.6, 0, -3.4), Vector3(-17.05, 0, -3.4),
		Vector3(-17.05, 0, 0), Vector3(-5.95, 0, 0), Vector3(-3.9, 0.8, 0),
		Vector3(0, 0.8, 0), Vector3(3.9, 0.8, 0), Vector3(5.95, 0, 0),
		Vector3(17.05, 0, 0), Vector3(17.05, 0, -3.4), Vector3(20.6, 0, -3.4),
		Vector3(21.8, 0, 0),
	],
	"to_a": [
		Vector3(-17.05, 0, -3.4), Vector3(-17.05, 0, -10.35), Vector3(-2.1, 0, -10.35),
		Vector3(-1.1, 0, -11.85), Vector3(0, 0, -12.9),
	],
	"to_b": [
		Vector3(17.05, 0, 0), Vector3(17.05, 0, 10.35), Vector3(0, 0, 10.35),
	],
}

const FACTORY := {
	"center": Vector3(0, 0, 0),
	"route": [
		Vector3(-29.2, 0, 0), Vector3(-28.9, 0, -2.9), Vector3(-24.4, 0, -2.9),
		Vector3(-24.4, 0, 0), Vector3(-8, 0, 0), Vector3(-6.3, 0, 0),
		Vector3(0, 0, 0), Vector3(6.3, 0, 0), Vector3(8, 0, 0),
		Vector3(24.4, 0, 0), Vector3(24.4, 0, -2.9), Vector3(28.9, 0, -2.9),
		Vector3(29.2, 0, 0),
	],
	"to_a": [
		Vector3(-6.3, 0, 0), Vector3(-6.3, 0, -10.5), Vector3(0, 0, -12.6),
	],
	"to_b": [
		Vector3(8, 0, 0), Vector3(8, 0, 4.95), Vector3(8, 1.2, 8.1),
		Vector3(8, 1.2, 12.4), Vector3(0, 1.2, 12.4),
	],
}

const ROOFS := {
	"center": Vector3(0, 0, 0),
	"route": [
		Vector3(-25.1, 0, 0), Vector3(-24.45, 0, -3.425), Vector3(-19.5, 0, -3.425),
		Vector3(-19.5, 0, 0), Vector3(0, 0, 0), Vector3(19.5, 0, 0),
		Vector3(19.5, 0, -3.425), Vector3(24.45, 0, -3.425), Vector3(25.1, 0, 0),
	],
	"to_a": [
		Vector3(-19.5, 0, -3.425), Vector3(-19.5, 0, -10.7), Vector3(-10.4, 0, -10.7),
		Vector3(-8.9, 0.6, -10.7), Vector3(0, 0.6, -10.7),
	],
	"to_b": [
		Vector3(19.5, 0, 0), Vector3(19.5, 0, 12), Vector3(5.7, 0, 12),
		Vector3(4.7, 0, 9.65), Vector3(0, 0, 9.65),
	],
}

const MALL := {
	"center": Vector3(0, 0, 4.7),
	"route": [
		Vector3(-24.6, 0, 0), Vector3(-23.825, 0, -3.225), Vector3(-19.2, 0, -3.225),
		Vector3(-19.2, 0, 0.35), Vector3(-10.15, 0, 0.35), Vector3(-6.25, 0, 4.7),
		Vector3(0, 0, 4.7), Vector3(6.25, 0, 4.7), Vector3(10.15, 0, 0.35),
		Vector3(19.2, 0, 0.35), Vector3(19.2, 0, -3.225), Vector3(23.825, 0, -3.225),
		Vector3(24.6, 0, 0),
	],
	"to_a": [
		Vector3(-19.2, 0, -3.225), Vector3(-19.2, 0, -13.8), Vector3(-13.15, 0, -13.8),
		Vector3(-8.45, 3, -13.8), Vector3(0, 3, -13.8),
	],
	"to_b": [
		Vector3(19.2, 0, 0.35), Vector3(19.2, 0, 12.5), Vector3(0, 0, 12.5),
	],
}

const LAB := {
	"center": Vector3(0, 0, 0),
	"route": [
		Vector3(-28.42, 0, 0), Vector3(-27.1, 0, -4.35), Vector3(-22, 0, -4.35),
		Vector3(-22, 0, -6.35), Vector3(-6.35, 0, -6.35), Vector3(-6.35, 0, 0),
		Vector3(0, 0, 0), Vector3(6.35, 0, 0), Vector3(6.35, 0, -6.35),
		Vector3(22, 0, -6.35), Vector3(22, 0, -4.35), Vector3(27.1, 0, -4.35),
		Vector3(28.42, 0, 0),
	],
	"to_a": [
		Vector3(-6.35, 0, -6.35), Vector3(-6.35, 0, -12.1), Vector3(0, 0, -12.1),
	],
	"to_b": [
		Vector3(6.35, 0, 0), Vector3(6.35, 0, 12.1), Vector3(0, 0, 12.1),
	],
}

static func read(plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	var route: Array[Vector3] = []
	var to_a: Array[Vector3] = []
	var to_b: Array[Vector3] = []
	route.assign(plan.route)
	to_a.assign(plan.to_a)
	to_b.assign(plan.to_b)
	return {
		"center": plan.center, "a": to_a.back(), "b": to_b.back(),
		"red": route.front(), "yellow": route.back(),
		"route": route, "to_a": to_a, "to_b": to_b,
	}
