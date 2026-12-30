extends RefCounted
## Append these tables to the original six entries. All positions are in metres,
## in the same model space as art/arsenal/grip.glb. Hip angles are in radians.
const FIRST := 7
const GUNS := [
	preload("res://art/arsenal/blade.glb"),
	preload("res://art/arsenal/judge.glb"),
	preload("res://art/arsenal/trident.glb"),
	preload("res://art/arsenal/double.glb"),
	preload("res://art/arsenal/fang.glb"),
	preload("res://art/arsenal/whisper.glb"),
]
const ICONS := [
	preload("res://art/ui/weapons/blade.png"),
	preload("res://art/ui/weapons/judge.png"),
	preload("res://art/ui/weapons/trident.png"),
	preload("res://art/ui/weapons/double.png"),
	preload("res://art/ui/weapons/fang.png"),
	preload("res://art/ui/weapons/whisper.png"),
]
const MUZZLES := [
	Vector3(0, 0.167, -0.231),
	Vector3(0, 0.019, -0.258),
	Vector3(0, 0.001, -0.622),
	Vector3(0, 0.005, -0.480),
	Vector3(0, 0.006, -0.767),
	Vector3(0, 0.004, -0.506),
]
const SIGHT_RESTS := [
	Vector3(0, -0.160, -0.349),
	Vector3(0, -0.094, -0.329),
	Vector3(0, -0.108, -0.384),
	Vector3(0, -0.069, -0.355),
	Vector3(0, -0.113, -0.413),
	Vector3(0, -0.088, -0.337),
]
const SIGHT_PITCH := [0.0, 0.022, 0.007, 0.012, 0.005, 0.005]
const MAG_GRIPS := [
	Vector3.ZERO,
	Vector3(-0.034, 0, -0.058),
	Vector3(0, -0.143, -0.156),
	Vector3(0, 0.005, -0.117),
	Vector3(0, -0.108, -0.146),
	Vector3(0, -0.146, -0.148),
]
const BOLT_GRIPS := [
	Vector3.ZERO,
	Vector3(-0.012, 0.038, 0.089),
	Vector3(-0.086, 0.019, 0.005),
	Vector3(0, -0.034, -0.113),
	Vector3(-0.096, -0.011, 0.025),
	Vector3(-0.068, 0.011, -0.014),
]
const BOLT_TRAVEL := [0.0, 0.022, 0.079, 0.036, 0.103, 0.052]
const PINS := [
	Vector3(0, 0.167, -0.231),
	Vector3(0, 0.079, -0.211),
	Vector3(0, 0.086, -0.439),
	Vector3(0, 0.048, -0.419),
	Vector3(0, 0.092, -0.511),
	Vector3(0, 0.072, -0.315),
]
const HIP_OFFSETS := [
	Vector3(-0.003, 0.110, 0.036),
	Vector3(-0.043, 0.069, 0.049),
	Vector3(-0.003, 0.014, -0.018),
	Vector3(-0.007, 0.036, 0.038),
	Vector3(0.013, -0.016, -0.035),
	Vector3(-0.019, 0.029, 0.021),
]
const HIP_ANGLES := [
	Vector3(-0.117, 0.300, 0.248),
	Vector3(0.010, 0.120, -0.067),
	Vector3(-0.008, 0.027, -0.034),
	Vector3(0.011, 0.083, -0.053),
	Vector3(0.003, -0.002, -0.015),
	Vector3(-0.007, 0.038, -0.021),
]
