extends RefCounted
## Timings are local visual feedback. A new accepted strike advances the
## phrase, never changes reach, cooldown or damage and never queues a hit.
const PARTS := preload("res://art/arsenal/blade_arm.glb")
const WRIST := Vector3(0.039, -0.131, 0.069)
const ELBOW := Vector3(0.214, -0.265, 0.370)
const TIP := Vector3(0.0, 0.167, -0.231)
const SHOULDER := Vector3(0.184, -0.152, 0.060)
const ARM_LENGTH := 0.317
const DROP_COMBO := 0.97
const REST := 0.52
const CUT := 0
const RETURN := 1
const THRUST := 2

# Seconds, wrist offsets in metres, rotation around the wrist in degrees.
# The knuckles lead, then the edge rolls through, followed by a short brake.
const KEYS := [
	[
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.046, Vector3(0.029, 0.023, 0.024), Vector3(4, -8, -18)],
		[0.100, Vector3(-0.067, 0.064, -0.090), Vector3(-8, -2, 12)],
		[0.153, Vector3(-0.247, 0.067, -0.138), Vector3(-2, 12, 40)],
		[0.209, Vector3(-0.320, 0.022, -0.107), Vector3(-8, 22, 42)],
		[0.256, Vector3(-0.318, 0.002, -0.081), Vector3(-2, 16, 52)],
		[0.377, Vector3(-0.137, -0.020, 0.024), Vector3(-20, 0, 28)],
		[0.459, Vector3(0.006, -0.011, 0.013), Vector3(0, -2, -4)],
		[REST, Vector3.ZERO, Vector3.ZERO],
	],
	[
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.072, Vector3(-0.222, 0.007, 0.008), Vector3(-2, 16, 46)],
		[0.109, Vector3(-0.258, 0.019, -0.063), Vector3(8, 18, 50)],
		[0.160, Vector3(-0.098, 0.041, -0.183), Vector3(6, -14, 28)],
		[0.219, Vector3(0.058, 0.061, -0.099), Vector3(0, -26, -38)],
		[0.275, Vector3(0.069, 0.043, -0.021), Vector3(4, -32, -30)],
		[0.411, Vector3(0.006, -0.007, 0.027), Vector3(-4, 6, 0)],
		[REST, Vector3.ZERO, Vector3.ZERO],
	],
	[
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.061, Vector3(-0.027, -0.030, 0.047), Vector3(-14, -16, 20)],
		[0.136, Vector3(-0.133, 0.100, -0.180), Vector3(0, -26, 32)],
		[0.174, Vector3(-0.156, 0.116, -0.206), Vector3(-2, -26, 34)],
		[0.218, Vector3(-0.123, 0.094, -0.172), Vector3(-6, -28, 34)],
		[0.337, Vector3(-0.056, -0.017, 0.026), Vector3(-6, -4, 30)],
		[0.441, Vector3(0.007, -0.010, 0.020), Vector3(4, 2, -4)],
		[REST, Vector3.ZERO, Vector3.ZERO],
	],
]

static var _meshes: Dictionary[String, Mesh] = {}
var style := -1
var counter := 0

static func part(label: String) -> Mesh:
	if _meshes.is_empty():
		var rig := PARTS.instantiate()
		for piece: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
			_meshes[piece.name] = piece.mesh
		rig.free()
	return _meshes[label]

func clear() -> void:
	style = -1
	counter = 0

func strike(since: float) -> void:
	style = (style + 1) % KEYS.size() if since >= 0.0 and since < DROP_COMBO else CUT
	counter += 1

func offset(age: float) -> Transform3D:
	if style < 0 or age <= 0.0 or age >= REST:
		return Transform3D.IDENTITY
	var curve: Array = KEYS[style]
	var i := 1
	while curve[i][0] < age:
		i += 1
	var before: Array = curve[maxi(i - 2, 0)]
	var start: Array = curve[i - 1]
	var end: Array = curve[i]
	var after: Array = curve[mini(i + 1, curve.size() - 1)]
	var t := inverse_lerp(start[0], end[0], age)
	var travel: Vector3 = start[1].cubic_interpolate(end[1], before[1], after[1], t)
	var twist: Vector3 = start[2].cubic_interpolate(end[2], before[2], after[2], t)
	return Transform3D(Basis.from_euler(twist * (PI / 180.0)), travel)

# Fix both bone lengths, choosing the outside and down bend of the elbow.
# Clamping near full extension avoids a flip on a one-frame camera bob.
static func joint(shoulder: Vector3, wrist: Vector3, upper: float, lower: float, pole: Vector3) -> Vector3:
	var d := shoulder.direction_to(wrist)
	var span := clampf(shoulder.distance_to(wrist), absf(upper - lower) + 0.0001, upper + lower - 0.0001)
	var along := (upper * upper - lower * lower + span * span) / (2.0 * span)
	var bend := pole.slide(d).normalized()
	return shoulder + d * along + bend * sqrt(maxf(0.0, upper * upper - along * along))

static func segment(anchor: Vector3, rest: Vector3, target: Vector3, direction: Vector3) -> Transform3D:
	var pivot := Basis(Quaternion(rest.normalized(), direction.normalized()))
	return Transform3D(pivot, target - pivot * anchor)

static func hand_at(wrist: Vector3, grip: Basis) -> Transform3D:
	return Transform3D(grip, wrist - grip * WRIST)

static func grip(pose: Transform3D, delta: Transform3D) -> Transform3D:
	var wrist := pose * WRIST + delta.origin
	var reach := ARM_LENGTH + WRIST.distance_to(ELBOW) - 0.001
	wrist = SHOULDER + (wrist - SHOULDER).limit_length(reach)
	return hand_at(wrist, delta.basis * pose.basis)

static func sleeve(pose: Transform3D) -> Transform3D:
	var wrist := pose * WRIST
	var extension := smoothstep(0.43, 0.60, -wrist.z)
	var pole := Vector3(0.55 + 1.05 * extension, -1.0, 0.24)
	var elbow := joint(SHOULDER, wrist, ARM_LENGTH, WRIST.distance_to(ELBOW), pole)
	return segment(WRIST, ELBOW - WRIST, wrist, elbow - wrist)
