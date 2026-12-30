extends RefCounted
## Editor-side helper for original levels. A piece has a stable name followed
## by two opposite corners in metres, Blender axes east, north, up. The static
## scene is baked from this exact list. Cosmetic detail has no physics cost.

static func build(pieces: Array, layer: int, preview := false) -> StaticBody3D:
	var map := StaticBody3D.new()
	map.name = "Structure"
	map.collision_layer = layer
	map.collision_mask = 0
	var sizes := {}
	for p: Array in pieces:
		var low := Vector3(p[1], p[3], -p[5])
		var high := Vector3(p[4], p[6], -p[2])
		var extent := high - low
		assert(extent.x > 0 and extent.y > 0 and extent.z > 0, "Inverted box " + p[0])
		assert(not map.has_node(p[0]), "Duplicate structure " + p[0])
		if not sizes.has(extent):
			var shape := BoxShape3D.new()
			shape.size = extent
			sizes[extent] = shape
		var node := CollisionShape3D.new()
		node.name = p[0]
		node.position = (low + high) * 0.5
		node.shape = sizes[extent]
		map.add_child(node)
		node.owner = map
		if preview:
			var view := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = extent
			view.mesh = mesh
			view.position = node.position
			map.add_child(view)
			view.owner = map
	return map
