extends RefCounted
## Visual-only pelvis and torso connected by a rigid link. Two light particles
## respond to momentum, gravity and floor contact without entering World3D.
const GROUP := &"dusk_local_falls"
const LIMIT := 3
const RANGE := 11.0
const STEP := 1.0 / 120.0
const LINK := 0.62
const HIP := 0.182
const CHEST := 0.205
const FALL := Vector3.DOWN * 13.2
const MAX_STEPS := 126
var pelvis := Vector3.ZERO
var chest := Vector3.ZERO
var orientation := Quaternion.IDENTITY
var collapse := 0.0
var weight := 1.0
var _hip_velocity := Vector3.ZERO
var _chest_velocity := Vector3.ZERO
var floor_height := 0.0
var _accumulator := 0.0
var _steps := 0

static func claim(actor: Node3D, rig: Node3D, mask: int) -> float:
	var viewport := actor.get_viewport()
	var camera := viewport.get_camera_3d()
	var center := actor.global_position + Vector3.UP * 0.9
	if not camera or not camera.is_position_in_frustum(center):
		return INF
	var farthest := camera.global_position.distance_squared_to(center)
	if farthest > RANGE * RANGE:
		return INF
	var replace: Node3D
	var occupied := 0
	for other: Node3D in actor.get_tree().get_nodes_in_group(GROUP):
		if other.get_viewport() != viewport:
			continue
		occupied += 1
		var distance := camera.global_position.distance_squared_to(other.global_position + Vector3.UP * 0.9)
		if distance > farthest:
			replace = other
			farthest = distance
	if occupied >= LIMIT and not replace:
		return INF
	# Probe once. Steps, steep slopes and ledges keep the ordinary pose.
	var space := actor.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = mask
	var floor_y := 0.0
	for offset in [0.0, -0.88, 1.18]:
		var origin := rig.to_global(Vector3(0, 0, offset))
		ray.from = origin + Vector3.UP * 0.48
		ray.to = origin + Vector3.DOWN * 2.8
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y < 0.94:
			return INF
		var local_y: float = hit.position.y - origin.y
		if offset == 0.0:
			floor_y = local_y
		elif absf(local_y - floor_y) > 0.10:
			return INF
	if occupied >= LIMIT:
		replace.remove_from_group(GROUP)
	actor.add_to_group(GROUP)
	return floor_y

func _init(hips: Vector3, velocity: Vector3, floor_y: float) -> void:
	floor_height = floor_y
	pelvis = hips
	chest = pelvis + Vector3.UP * LINK
	# Keep some of the last live movement. The upper body tips back and
	# rolls sideways during a strafe, independently of the player's pitch.
	var drift := Vector3(velocity.x * 0.10, clampf(velocity.y, -5, 2), velocity.z * 0.07)
	_hip_velocity = drift + Vector3.FORWARD * 0.34
	_chest_velocity = drift + Vector3(clampf(velocity.x * 0.08, -0.52, 0.52), 0, 1.02)

func advance(delta: float) -> void:
	if _steps >= MAX_STEPS:
		return
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP and _steps < MAX_STEPS:
		_accumulator -= STEP
		_steps += 1
		_step()
	var direction := (chest - pelvis).normalized()
	orientation = Quaternion(Vector3.UP, direction)
	collapse = clampf(acos(clampf(direction.y, -1.0, 1.0)) * 2.0 / PI, 0.0, 1.0)

func _step() -> void:
	var a := pelvis
	var b := chest
	_hip_velocity += FALL * STEP
	_chest_velocity += FALL * STEP
	pelvis += _hip_velocity * STEP
	chest += _chest_velocity * STEP
	# Project the link and floor constraints. Keep tangential momentum when
	# airborne, then dissipate it on contact instead of sliding forever.
	for i in 4:
		var axis := chest - pelvis
		var correction := axis * (0.5 * (1.0 - LINK / maxf(axis.length(), 0.001)))
		pelvis += correction
		chest -= correction
		pelvis.y = maxf(floor_height + HIP, pelvis.y)
		chest.y = maxf(floor_height + CHEST, chest.y)
	_hip_velocity = _contact(a, pelvis, _hip_velocity.y, HIP)
	_chest_velocity = _contact(b, chest, _chest_velocity.y, CHEST)

func _contact(before: Vector3, after: Vector3, impact: float, radius: float) -> Vector3:
	var velocity := (after - before) / STEP
	if after.y <= floor_height + radius + 0.00001:
		velocity *= 0.84
		velocity.y = -0.13 * impact if impact < -0.8 else 0.0
	return velocity
