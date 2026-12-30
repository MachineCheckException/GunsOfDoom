extends StaticBody3D
## Thin marked boards are solid for movement, sight and thrown objects.
## Only an instant bullet may continue, and only through the broad faces.
const Rules = preload("res://logic/ballistics.gd")
const HALF := Vector3(.94, 1.10, .06)
const POST := Vector3(.12, 2.2, .16)
const MIN_COSINE := .5
const EPS := .0001
const FACTORY := Vector3(0, 0, -4.35)
const RANGE := Vector3(0, 0, -2.35)
var visual
var sound

static func mount(parent: Node3D, feet: Vector3, yaw: float, mask: int, draw: bool):
	var panel = new()
	panel.name = "WoodPanel"
	panel.position = feet + Vector3.UP * HALF.y
	panel.rotation.y = yaw
	panel.collision_layer = mask
	panel.collision_mask = 0
	panel._box(Vector3.ZERO, HALF * 2)
	for side in [-1, 1]:
		panel._box(Vector3.RIGHT * side * (HALF.x + POST.x * .5), POST)
	if draw:
		panel.visual = load("res://logic/wood_visual.gd").new()
		panel.add_child(panel.visual)
	parent.add_child(panel)
	return panel

func _box(center: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var part := CollisionShape3D.new()
	part.shape = shape
	part.position = center
	add_child(part)

static func _bullet(weapon: int) -> bool:
	return Rules.valid_weapon(weapon) and weapon not in [Rules.BLADE, Rules.BOLT, Rules.HAMMER]

static func _face(p: Vector3) -> bool:
	return absf(p.x) < HALF.x - EPS and absf(p.y) < HALF.y - EPS

static func _through(p: Vector3, dir: Vector3) -> bool:
	if absf(dir.z) < MIN_COSINE or not _face(p):
		return false
	return _face(p + dir * (2 * HALF.z / absf(dir.z)))

static func trace(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D, weapon: int) -> Dictionary:
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.shape != 0 or not _bullet(weapon):
		return hit
	var surface: Object = hit.collider
	if not surface is StaticBody3D or not surface.has_method(&"_wood_path"):
		return hit
	return surface._wood_path(space, ray, hit)

func _wood_path(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D, hit: Dictionary) -> Dictionary:
	var normal: Vector3 = hit.normal
	if absf(normal.dot(global_basis.z)) < .999:
		return hit
	var entry: Vector3 = hit.position
	var dir := ray.from.direction_to(ray.to)
	var local := global_basis.transposed() * dir
	if not _through(to_local(entry), local):
		return hit
	var path := 2 * HALF.z / absf(local.z)
	if entry.distance_to(ray.to) <= path + EPS:
		return hit
	# Continue just inside the first board with that one RID excluded.
	# Starting behind it would skip a second obstacle overlapping its back.
	# This is a raw query, never recursive. Preserve the caller's exclusions.
	var skip := ray.exclude
	skip.append(get_rid())
	var next := PhysicsRayQueryParameters3D.create(entry + dir * EPS, ray.to, ray.collision_mask, skip)
	next.collide_with_bodies = ray.collide_with_bodies
	next.collide_with_areas = ray.collide_with_areas
	next.hit_back_faces = ray.hit_back_faces
	next.hit_from_inside = true
	var last := space.intersect_ray(next)
	if last.is_empty():
		last.position = ray.to
	elif entry.distance_to(last.position) < path - EPS:
		return hit
	last.entry = entry
	last.exit = entry + dir * path
	last.wood = ray.from.distance_to(entry) + path
	return last

static func damage(hit: Dictionary, metres: float, power: int) -> int:
	if not hit.has("wood"):
		return power
	if metres < hit.wood:
		var length: float = hit.entry.distance_to(hit.exit)
		return power if metres < hit.wood - length else 0
	return ceili(power * .5)

func volley(origin: Vector3, ends: PackedVector3Array, weapon: int) -> int:
	if not visual or not _bullet(weapon):
		return 0
	# Rebuild from the actual endpoints. A body before the panel, including
	# an enemy hit by a single pellet, never makes chips on the far side.
	var start := to_local(origin)
	var normal := signf(start.z)
	if absf(start.z) < HALF.z:
		return 0
	var count := 0
	for end in ends:
		var ray := to_local(end) - start
		if normal * ray.z >= 0:
			continue
		var distance := ray.length()
		var dir := ray / distance
		var entry := (normal * HALF.z - start.z) / dir.z
		if entry > distance + .001:
			continue
		var p := start + dir * entry
		if not _face(p):
			continue
		var pierce := _through(p, dir) and distance + .001 >= entry + 2 * HALF.z / absf(dir.z)
		visual.strike(p, normal, pierce, dir, sound if count == 0 else null)
		count += 1
	return count
