extends RefCounted
## Both host and renderer use this same low ray and support check. A visible
## floor through a gap, a drop, or a raised gallery is not a connected pool.
const HEIGHT := .42
const SAMPLE := .36
const LIFT := .12

static func ground(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D, point: Vector3) -> Vector3:
	ray.from = point + Vector3.UP*LIFT
	ray.to = point - Vector3.UP*HEIGHT
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < .56:
		return Vector3.INF
	return hit.position

static func edge(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D,
		origin: Vector3, dir: Vector3, distance: float, supported := true) -> Vector3:
	if distance < .0001:
		return Vector3.ZERO
	ray.from = origin + Vector3.UP*LIFT
	ray.to = ray.from + dir*distance
	var hit := space.intersect_ray(ray)
	if not hit.is_empty():
		distance = maxf(0,ray.from.distance_to(hit.position)-.02)
	if not supported:
		return dir*distance
	var reached := 0.0
	var offset := Vector3.ZERO
	while reached < distance:
		reached = minf(reached+SAMPLE,distance)
		var at := ground(space,ray,origin + dir*reached)
		if not at.is_finite():
			break
		offset = at-origin+Vector3.UP*.018
	return offset

static func contains(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D,
		origin: Vector3, feet: Vector3, radius: float) -> bool:
	var delta := feet-origin
	if absf(delta.y) > HEIGHT:
		return false
	delta.y = 0
	var length := delta.length()
	if length > radius:
		return false
	var limit := edge(space,ray,origin,delta.normalized(),length)
	var supported := absf(origin.y+limit.y-feet.y) <= HEIGHT
	limit.y = 0
	return supported and limit.distance_squared_to(delta) < .000001
