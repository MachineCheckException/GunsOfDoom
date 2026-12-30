extends StaticBody3D
## Single owner for the physical map. The editor and the local test use the
## same placement and dimensions. Graphics are built in a separate node.
const Doc = preload("res://tools/forge/document.gd")
const Routes = preload("res://tools/forge/routes.gd")
const MASK := 1 << 20
const WIDTH := Doc.CELL * Doc.WIDTH
const DEPTH := Doc.CELL * Doc.HEIGHT
const EDGE := 4.8
const HEIGHTS := {Doc.WALL: 3.8, Doc.CRATE: 1.88, Doc.COVER: .91, Doc.TARGET: 2.1}

static func size_of(kind: String) -> Vector3:
	if kind == Doc.TARGET:
		return Vector3(.84, HEIGHTS[kind], .84)
	var side := Doc.CELL if kind == Doc.WALL else Doc.CELL - .08
	return Vector3(side, HEIGHTS[kind], side)

func _box(at: Vector3, size: Vector3, target := Routes.NONE) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.position = at
	collider.shape = shape
	if target != Routes.NONE:
		collider.set_meta(&"plate", target)
	add_child(collider)

func build(doc: Doc) -> void:
	for child in get_children():
		child.free()
	collision_layer = MASK
	collision_mask = 0
	_box(Vector3(0, -.2, 0), Vector3(WIDTH + 2.0, .4, DEPTH + 2.0))
	for side in [-1, 1]:
		_box(Vector3(side * (WIDTH * .5 + .5), EDGE * .5, 0), Vector3(1, EDGE, DEPTH))
		_box(Vector3(0, EDGE * .5, side * (DEPTH * .5 + .5)), Vector3(WIDTH + 2, EDGE, 1))
	for y in Doc.HEIGHT:
		for x in Doc.WIDTH:
			var cell := Vector2i(x, y)
			var kind := doc.tile(cell)
			if not HEIGHTS.has(kind):
				continue
			var size := size_of(kind)
			var at := Doc.center(cell) + Vector3.UP * size.y * .5
			_box(at, size, cell if kind == Doc.TARGET else Routes.NONE)

func trace(origin: Vector3, end: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, end, MASK)
	return get_world_3d().direct_space_state.intersect_ray(query)

func target(hit: Dictionary) -> Vector2i:
	if hit.get("collider") == self:
		var owner_id := shape_find_owner(hit.shape)
		var object := shape_owner_get_owner(owner_id)
		if object.has_meta(&"plate"):
			return object.get_meta(&"plate")
	return Routes.NONE
