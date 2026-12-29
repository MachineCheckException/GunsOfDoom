extends RefCounted
## Rewind stores the feet and stance, not the animated pose or yaw. Both
## operators therefore use the same rotationally symmetric volumes. Dimensions
## are in metres, with the helmet clipped to the stance's collision height.
const BODY := 0
const HEAD := 1
const LEGS := 2
const MISS := Vector2(-1, BODY)
const BODY_RADIUS := 0.365
const HEAD_RADIUS := 0.18
const HELMET_HEIGHT := 0.32
const EPS := 1.0e-8
const HEIGHT_EPS := 0.000001

# direction is normalized, target is (feet.x, feet.y, feet.z, height).
# Return the first surface along the ray, including contacts at the origin.
static func intersect(origin: Vector3, direction: Vector3, target: Vector4) -> Vector2:
	var x := origin.x - target.x
	var y := origin.y - target.y
	var z := origin.z - target.z
	var dy := direction.y
	var a := direction.x * direction.x + direction.z * direction.z
	var along := -(x * direction.x + z * direction.z)
	# Reject misses against the widest silhouette first. The squared cross
	# product avoids subtracting two map-scale squared distances on grazing hits.
	var cross := x * direction.z - z * direction.x
	var side_sq := cross * cross
	var disc := a * BODY_RADIUS * BODY_RADIUS - side_sq
	if disc < -EPS * a or (along <= 0 and x * x + z * z > BODY_RADIUS * BODY_RADIUS + EPS):
		return MISS
	if target.w <= 0 or not target.is_finite() or not origin.is_finite() or not direction.is_finite():
		return MISS
	var enter := 0.0
	var leave := INF
	if a > 0:
		var span := sqrt(maxf(0, disc))
		enter = maxf(0, (along - span) / a)
		leave = (along + span) / a
	# Clip to the feet and crown, including vertical and inside-origin shots.
	if dy > 0:
		enter = maxf(enter, -y / dy)
		leave = minf(leave, (target.w - y) / dy)
	elif dy < 0:
		enter = maxf(enter, (target.w - y) / dy)
		leave = minf(leave, -y / dy)
	elif y < 0 or y > target.w or a == 0:
		return MISS
	if enter > leave:
		return MISS

	var low := target.w < 1.4
	var waist := 0.32 if low else 0.78
	var shoulders := target.w - HELMET_HEIGHT
	var height := y + enter * dy
	# A slanted ray entering above a shoulder can miss the helmet and hit
	# the shoulder itself. Likewise an upward shot can reach the hip shelf.
	# At shared boundaries torso wins, including float32 pose round-off.
	if height > shoulders + HEIGHT_EPS:
		var shoulder_hit := (shoulders - y) / dy if dy < 0 else INF
		var relative_y := y - (target.w - HEAD_RADIUS)
		var inverse := 1.0 / (a + dy * dy)
		var closest := (along - relative_y * dy) * inverse
		var dx := x + closest * direction.x
		var dz := z + closest * direction.z
		var dh := relative_y + closest * dy
		var radius_sq := HEAD_RADIUS * HEAD_RADIUS - dx * dx - dz * dz - dh * dh
		if radius_sq >= -EPS:
			var half := sqrt(maxf(0, radius_sq) * inverse)
			var contact := maxf(enter, closest - half)
			if contact <= closest + half and contact <= leave and contact < shoulder_hit:
				return Vector2(contact, HEAD)
		return Vector2(shoulder_hit, BODY) if shoulder_hit <= leave else MISS
	if height < waist - HEIGHT_EPS:
		var hip_hit := (waist - y) / dy if dy > 0 else INF
		# Bent knees project farther sideways than the standing boots.
		var radius := 0.30 if low else 0.26
		if a == 0:
			if x * x + z * z <= radius * radius + EPS:
				return Vector2(enter, LEGS)
		else:
			var leg_disc := a * radius * radius - side_sq
			if leg_disc >= -EPS * a:
				var half := sqrt(maxf(0, leg_disc))
				var contact := maxf(enter, (along - half) / a)
				if contact <= (along + half) / a and contact <= leave and contact < hip_hit:
					return Vector2(contact, LEGS)
		return Vector2(hip_hit, BODY) if hip_hit <= leave else MISS
	return Vector2(enter, BODY)
