extends RefCounted
## Append these tables to the original six entries. All positions are in metres,
## in the same model space as art/arsenal/grip.glb. Hip angles are in radians.
const FIRST := 7
const GUNS := [
	preload("res://art/arsenal/blade.glb"),
	preload("res://art/arsenal/judge.glb"),
]
const ICONS := [
	preload("res://art/ui/weapons/blade.png"),
	preload("res://art/ui/weapons/judge.png"),
]
const MUZZLES := [
	Vector3(0, 0.167, -0.231),
	Vector3(0, 0.019, -0.258),
]
const SIGHT_RESTS := [
	Vector3(0, -0.160, -0.349),
	Vector3(0, -0.094, -0.329),
]
const SIGHT_PITCH := [0.0, 0.022]
const MAG_GRIPS := [
	Vector3.ZERO,
	Vector3(-0.034, 0, -0.058),
]
const BOLT_GRIPS := [
	Vector3.ZERO,
	Vector3(-0.012, 0.038, 0.089),
]
const BOLT_TRAVEL := [0.0, 0.022]
const PINS := [
	Vector3(0, 0.167, -0.231),
	Vector3(0, 0.079, -0.211),
]
const HIP_OFFSETS := [
	Vector3(-0.003, 0.110, 0.036),
	Vector3(-0.043, 0.069, 0.049),
]
const HIP_ANGLES := [
	Vector3(-0.117, 0.300, 0.248),
	Vector3(0.010, 0.120, -0.067),
]
