extends RefCounted
## Container terminal. Navigation uses the same 40 units/metre as Long.
## Coordinates are east, north, elevation, yaw. The site is in world metres.
const REVISION := 1
const BOUNDS := Rect2(-960, -600, 1920, 1200)
const TITLE := "Перегрузка"
const FOLDER := "terminal"
const SITES := {"C": Vector3(0, 0.8, 0)}
const SPAWNS := [
	Vector4(-896, -468, 0, 0.68), Vector4(-896, -364, 0, -0.75),
	Vector4(-896, -56, 0, 0.82), Vector4(-896, 56, 0, -0.82),
	Vector4(-896, 364, 0, 0.75), Vector4(-896, 468, 0, -0.68),
	Vector4(896, -468, 0, 2.46), Vector4(896, -364, 0, -2.39),
	Vector4(896, -56, 0, 2.32), Vector4(896, 56, 0, -2.32),
	Vector4(896, 364, 0, 2.39), Vector4(896, 468, 0, -2.46),
]
const EXITS := [
	[Vector2(-824, -548), Vector2(-682, -548)],
	[Vector2(-824, -278), Vector2(-682, -278)],
	[Vector2(-824, -136), Vector2(-682, -136)],
	[Vector2(-824, 136), Vector2(-682, 136)],
	[Vector2(-824, 278), Vector2(-682, 278)],
	[Vector2(-824, 548), Vector2(-682, 548)],
	[Vector2(824, -548), Vector2(682, -548)],
	[Vector2(824, -278), Vector2(682, -278)],
	[Vector2(824, -136), Vector2(682, -136)],
	[Vector2(824, 136), Vector2(682, 136)],
	[Vector2(824, 278), Vector2(682, 278)],
	[Vector2(824, 548), Vector2(682, 548)],
]
const LANES := [
	[Vector2(-682, -414), Vector2(0, -414), Vector2(682, -414)],
	[Vector2(-682, 0), Vector2(0, 0), Vector2(682, 0)],
	[Vector2(-682, 414), Vector2(0, 414), Vector2(682, 414)],
]
