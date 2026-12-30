extends RefCounted
## The server picks one route. Only the current pair of centres is sent to
## clients. Interpolate from server ticks so packet loss cannot slow the rim.
const HZ := int(preload("res://logic/net_wire.gd").HZ)
const START := Vector3(-6, 0, -24)
const RADIUS := [72.0, 43.0, 23.0, 0.0]
const PAUSE := [20, 15, 15]
const MOVE := [20, 20, 25]
const DAMAGE := [5, 10, 16, 25]
const ROUNDS := 3
const DURATION := 120 * HZ
const ROUTES := [
	[Vector3(-10.5, -3.2, -33.5), Vector3(-27.5, -2.8, -35.75), Vector3(-43.5, .8, -25.4)],
	[Vector3(0, 0, -9.825), Vector3(14.55, 0, -22.1), Vector3(24.75, 0, -23.85)],
	[Vector3(-5, 0, -27.5), Vector3(-10, 0, -10), Vector3(-10.4, 0, 3.2)],
	[Vector3(-10.5, -3.2, -33.5), Vector3(-10.35, -3.2, -45), Vector3(-10, -3.2, -53.875)],
	[Vector3(-5, 0, -27.5), Vector3(-4.025, 0, -36), Vector3(7.725, 0, -38.25)],
]

# Pairs of feet and supply positions, in metres. Everyone faces their own
# supply and has cover from every other spawn throughout the pickup.
const LANDINGS := [
	[Vector3(-29, 3.205, 18), Vector3(-26.55, 3.205, 18)],
	[Vector3(1.375, .005, 14.05), Vector3(-1.075, .005, 14.04)],
	[Vector3(-10, .005, -10), Vector3(-8.365, .005, -11.824)],
	[Vector3(16.175, .005, -12.4), Vector3(16.052, .005, -9.953)],
	[Vector3(36.5, .005, -25), Vector3(34.092, .005, -24.546)],
	[Vector3(28.5, 2.405, -64.5), Vector3(28.786, 2.405, -62.067)],
	[Vector3(7.725, .005, -38.25), Vector3(5.288, .005, -37.996)],
	[Vector3(-10, -3.195, -53.875), Vector3(-7.55, -3.195, -53.875)],
	[Vector3(-48.5, .005, -1.875), Vector3(-47.185, .005, -3.942)],
	[Vector3(-49.275, .805, -31.275), Vector3(-46.834, .805, -31.071)],
	[Vector3(-38.75, .005, -67), Vector3(-38.75, .005, -64.55)],
	[Vector3(-27.5, -2.795, -35.75), Vector3(-25.054, -2.795, -35.896)],
]

var stage := 0
var center := START
var target := START
var radius: float = RADIUS[0]
var remaining := 0
var closing := false
var finished := false

static func flat(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)

static func deadline(start: int, index: int) -> int:
	for i in index + 1:
		start += (PAUSE[i] + MOVE[i]) * HZ
	return start

static func plan(route: int, index: int, start: int) -> Dictionary:
	var lane: Array = ROUTES[route]
	return {"stage": index + 1, "until": deadline(start, index),
			"marks": [START if index == 0 else lane[index - 1], lane[index]]}

func sample(status: Dictionary, tick: int) -> bool:
	var index: int = status.get("stage", 0) - 1
	var marks: Array = status.get("marks", [])
	if index < 0 or index >= ROUNDS or marks.size() != 2 or not status.get("until", 0):
		return false
	stage = index + 1
	var left: int = status.until - tick
	var duration: int = MOVE[index] * HZ
	var weight := clampf(1.0 - float(left) / duration, 0.0, 1.0)
	var previous: Vector3 = marks[0]
	target = marks[1]
	center = previous.lerp(target, weight)
	radius = lerpf(RADIUS[index], RADIUS[stage], weight)
	closing = left <= duration
	finished = stage == ROUNDS and left <= 0
	remaining = maxi(0, ceili(float(left if closing else left - duration) / HZ))
	return true

func outside(point: Vector3) -> bool:
	return finished or flat(point).distance_squared_to(flat(center)) > radius * radius

func damage() -> int:
	return DAMAGE[ROUNDS if finished else stage - 1]
