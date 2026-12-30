extends RefCounted
## A small sideways hold while aiming at the edge of actual cover.
## The host and the predicted body both test the map. Only intent is sent.
const STEP := 0.08
const MAX_LEVEL := 3
const DISTANCE := 1.35
const EYES := 1.60
const WAIST := 0.78
const SHIFT := 53
const BITS := 7 << SHIFT
var level := 0
var _hold := 0
var _query := PhysicsRayQueryParameters3D.new()

static func unpack(extra: int) -> int:
	var code := (extra >> SHIFT) & 7
	return code if code < 4 else 3 - code

func packed() -> int:
	return (level if level >= 0 else 3 - level) << SHIFT

static func offset(yaw: float, amount: float) -> Vector3:
	if amount == 0:
		return Vector3.ZERO
	return Vector3(-sin(yaw), 0.0, cos(yaw)) * (STEP * amount)

func reset() -> void:
	level = 0
	_hold = 0

func _blocked(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	_query.from = a
	_query.to = b
	return not space.intersect_ray(_query).is_empty()

func _edge(body, side: int) -> bool:
	var eyes: Vector3 = body.global_position + Vector3.UP * EYES
	var across := offset(body.yaw, MAX_LEVEL * side)
	var forward: Vector3 = body.facing() * DISTANCE
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	_query.collision_mask = body.collision_mask
	# Need solid cover between the original eye and the opening. The full
	# lateral path and the shifted line of sight must both be clear.
	if not _blocked(space, eyes - across * 0.5, eyes - across * 0.5 + forward):
		return false
	for drop in [0.0, 0.28]:
		var from := eyes - Vector3.UP * float(drop)
		if _blocked(space, from, from + across * 1.45) or _blocked(space, from + across, from + across + forward):
			return false
	return true

func update(body, cmd, grounded: bool) -> bool:
	if not cmd.peek or not cmd.aim or not grounded or body.crouched or body.slide_ticks or cmd.jump \
			or Vector2(body.velocity.x, body.velocity.z).length_squared() > 0.64 or absf(body._rise_offset) > 0.02 \
			or absf(body._eye_height - EYES) > 0.02 or cmd.crouch or cmd.sprint \
			or cmd.reload or body.mantle.remaining or not body.can_aim() or not body.aim_rules \
			or (cmd.switch_to != 0 and cmd.switch_to != body.weapon):
		reset()
		return false
	var side := signi(roundi(cmd.move.y * 100.0))
	if not side or absf(cmd.move.x) > 0.18 or absf(cmd.move.y) < 0.12 or absf(cmd.move.y) > 0.58 \
			or not _edge(body, side):
		reset()
		return false
	if level * side < 0:
		reset()
	_hold = mini(9, _hold + 1)
	level = floori(_hold / 3.0) * side
	return true
