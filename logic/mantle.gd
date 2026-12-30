extends RefCounted
## Plan the vertical and horizontal sweeps with the same cylinder that moves
## in the scene. The body can only climb onto a supported, walkable surface.
const HEIGHT := 1.10
const CONTACT := 0.53
const DURATION := 28
const VERTICAL := 15
var blocked := Callable()
var remaining := 0
var landing := Vector3.ZERO
var _lift := Vector3.ZERO
var _across := Vector3.ZERO
var _collision := KinematicCollision3D.new()

func cancel() -> void:
	remaining = 0

static func overlaps(at: Vector3, other: Vector3) -> bool:
	return absf(at.y - other.y) < 1.74 and Vector2(at.x - other.x, at.z - other.z).length_squared() < 0.75 * 0.75

func start(body: CharacterBody3D, forward: Vector3, radius: float, step: float) -> bool:
	var original := body.global_transform
	if not body.test_move(original, forward * CONTACT, _collision, body.safe_margin) \
			or _collision.get_normal().dot(forward) > -0.75:
		return false
	var travel := forward * (_collision.get_travel().length() + 2.0 * radius + 0.12)
	var rise := Vector3.UP * (HEIGHT + 0.045)
	if body.test_move(original, rise, null, body.safe_margin) \
			or body.test_move(original.translated(rise), travel, null, body.safe_margin):
		return false
	var high := original.translated(rise + travel)
	if not body.test_move(high, -rise, _collision, body.safe_margin) or _collision.get_normal().y < 0.83:
		return false
	var height := rise.y + _collision.get_travel().y
	if height < step + 0.015 or height > HEIGHT + body.safe_margin * 2.0:
		return false
	landing = original.origin + travel + Vector3.UP * height
	if blocked.is_valid() and blocked.call(landing):
		return false
	# A thin fence and the rim of a crate do not make a floor. Check
	# the centre and the edges independently of the sweep contact.
	var side := Vector3(-forward.z, 0, forward.x)
	for offset: Vector3 in [Vector3.ZERO, forward, -forward, side, -side]:
		var foot := landing + offset * (radius * 0.88)
		var ray := PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 0.1, foot - Vector3.UP * 0.1, body.collision_mask)
		var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y < 0.83:
			return false
	_lift = Vector3.UP * (height + 0.025)
	_across = travel
	remaining = DURATION
	return true

func advance(body: CharacterBody3D) -> void:
	var index := DURATION - remaining
	remaining -= 1
	var delta: Vector3
	if index < VERTICAL:
		delta = _lift / VERTICAL
	else:
		delta = _across / (DURATION - VERTICAL)
	if blocked.is_valid() and blocked.call(landing):
		cancel()
		return
	# Move in bounded increments even if a network correction arrived
	# during the climb. Never teleport to the planned endpoint.
	if body.move_and_collide(delta):
		cancel()
		return
	if not remaining:
		body.move_and_collide(Vector3.DOWN * 0.027)
