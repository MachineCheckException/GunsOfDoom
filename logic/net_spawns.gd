extends RefCounted
## Foot positions and facing sampled from the walkable paths in the supplied
## level. Fourth coordinate is yaw in radians; XY and altitude are source units.
const POINTS := [
	Vector4(-1550, -700, 128, -0.02), # west spawn
	Vector4(247, -715, 0, -1.34),     # east spawn
	Vector4(-1940, 75, 0, -1.19),     # outside tunnels
	Vector4(-1740, 1016, 32, -1.58),  # upper tunnel
	Vector4(-1100, 1430, -112, 0),    # lower tunnel
	Vector4(-1900, 2170, 0, -0.31),   # B entrance
	Vector4(-1550, 2680, 0, 1.97),     # B site
	Vector4(-400, 2155, -128, 0),     # mid doors
	Vector4(380, 2200, -128, 3.10),   # CT spawn under bridge
	Vector4(440, 2310, 96, -1.51),    # bridge
	Vector4(1140, 2580, 96, -3.09),   # A site
	Vector4(1460, 1950, 0, 1.57),     # A ramp
	Vector4(1460, 1000, 0, -1.57),    # long A
	Vector4(582, 884, 0, -0.1),       # long doors
	Vector4(366, 165, 0, -2.65),      # outside long
	Vector4(-400, 400, 0, -1.57),     # top mid
	Vector4(309, 1530, 0, -1.57),     # short A stairs
]
const MIN_SEPARATION := 42.0

static func feet(index: int) -> Vector3:
	var p: Vector4 = POINTS[index]
	return Vector3(p.x, p.z + 0.2, -p.y) / 40.0

static func exposed(space: PhysicsDirectSpaceState3D, enemy_eye: Vector3, pos: Vector3) -> bool:
	for height in [1.62, 1.03, 0.4]:
		var aim := pos + Vector3.UP * float(height)
		var ray := PhysicsRayQueryParameters3D.create(enemy_eye, aim, 1)
		if space.intersect_ray(ray).is_empty():
			return true
	return false

static func choose(space: PhysicsDirectSpaceState3D, rng: RandomNumberGenerator, opponent, previous: int, death: Vector3) -> int:
	var pool: Array[int] = []
	var distant: Array[int] = []
	var farthest := -1
	var max_dist := -1.0
	for i in POINTS.size():
		if previous == i:
			continue
		var candidate := feet(i)
		if previous >= 0 and candidate.distance_to(death) < 10:
			continue
		if not opponent:
			pool.append(i)
			continue
		var delta: Vector3 = candidate - opponent.position
		var dist := Vector2(delta.x, delta.z).length()
		if dist > max_dist:
			max_dist = dist
			farthest = i
		if dist < MIN_SEPARATION:
			continue
		distant.append(i)
		if not exposed(space, opponent.eye(), candidate):
			pool.append(i)
	# If the layout ever changes, prefer a distant spot to a nearby one.
	if pool.is_empty():
		pool = distant
	if pool.is_empty():
		return farthest
	return pool[rng.randi_range(0, pool.size() - 1)]
