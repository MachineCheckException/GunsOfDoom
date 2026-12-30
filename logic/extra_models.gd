extends RefCounted
## Append these tables to the original six entries. All positions are in metres,
## in the same model space as art/arsenal/grip.glb. Hip angles are in radians.
const FIRST := 7
const GUNS := [
	preload("res://art/arsenal/blade.glb"),
]
const ICONS := [
	preload("res://art/ui/weapons/blade.png"),
]
const MUZZLES := [
	Vector3(0, 0.167, -0.231),
]
const SIGHT_RESTS := [
	Vector3(0, -0.160, -0.349),
]
const SIGHT_PITCH := [0.0]
const MAG_GRIPS := [
	Vector3.ZERO,
]
const BOLT_GRIPS := [
	Vector3.ZERO,
]
const BOLT_TRAVEL := [0.0]
const PINS := [
	Vector3(0, 0.167, -0.231),
]
const HIP_OFFSETS := [
	Vector3(-0.003, 0.110, 0.036),
]
const HIP_ANGLES := [
	Vector3(-0.117, 0.300, 0.248),
]
