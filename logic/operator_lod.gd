extends RefCounted
## Assemble a compact six-surface rig once per uniform. Use the glTF importer's
## coarse triangles and original pivots, so even distant silhouettes, colours,
## kneeling, aim and gun lengths follow the same models as nearby players.
static var _cache: Dictionary[PackedScene, PackedScene] = {}

static func rig(suit: PackedScene, guns: Array) -> PackedScene:
	if _cache.has(suit):
		return _cache[suit]
	var source: Node3D = suit.instantiate()
	var compact := _assemble(source, guns)
	source.free()
	_cache[suit] = compact
	return compact # No imported LODs on this renderer? Keep the original rig.

static func _assemble(source: Node3D, guns: Array) -> PackedScene:
	var hips := source.find_child("*_Hips", true, false) as MeshInstance3D
	var torso := source.find_child("*_Spine", true, false) as MeshInstance3D
	var head := source.find_child("*_Head", true, false) as MeshInstance3D
	var arms := source.find_child("*_Aim", true, false) as MeshInstance3D
	var rack := source.find_child("*_Rack", true, false) as Node3D
	var chest := _merge(torso, [hips, torso, head])
	if not chest:
		return null
	torso.mesh = chest
	hips.mesh = null
	head.mesh = null
	for side in ["L", "R"]:
		var thigh := source.find_child("*_%s_Thigh" % side, true, false) as MeshInstance3D
		var shin := thigh.get_child(0) as MeshInstance3D
		var boot := shin.get_child(0) as MeshInstance3D
		thigh.mesh = _merge(thigh, [thigh])
		shin.mesh = _merge(shin, [shin, boot])
		if not thigh.mesh or not shin.mesh:
			return null
		boot.mesh = null
	for i in guns.size():
		var gun: Node3D = guns[i].instantiate()
		rack.add_child(gun)
		var parts := gun.find_children("*", "MeshInstance3D", true, false)
		parts.append(arms)
		var held := _merge(rack, parts)
		gun.free()
		if not held:
			return null
		var mount := MeshInstance3D.new()
		mount.name = "Weapon%d" % (i + 1)
		mount.mesh = held
		rack.add_child(mount)
		mount.owner = source
	arms.mesh = null
	var prefab := PackedScene.new()
	return prefab if prefab.pack(source) == OK else null

static func _rest(node: Node3D) -> Transform3D:
	# Templates are deliberately outside the scene tree.
	var pose := node.transform
	var parent := node.get_parent() as Node3D
	while parent:
		pose = parent.transform * pose
		parent = parent.get_parent() as Node3D
	return pose

static func _merge(pivot: Node3D, parts: Array) -> ArrayMesh:
	var local := _rest(pivot).affine_inverse()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for part: MeshInstance3D in parts:
		var mesh := part.mesh
		if not mesh or mesh.get_surface_count() != 1:
			return null
		var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", [])
		if lods.is_empty():
			return null
		# The coarsest armour loses its coloured plates. Keep one more
		# level on the helmet, jacket and shoulders for team recognition.
		var armour := part.name.get_slice("_", 1) in ["Hips", "Spine", "Aim", "Head"]
		# The final 44-triangle Pike loses both the barrel and optic.
		var level := -2 if (armour or part.name == &"PikeFrame") and lods.size() > 1 else -1
		var bytes: PackedByteArray = lods[level].get("index_data", PackedByteArray())
		var arrays := mesh.surface_get_arrays(0)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var shading: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var paint: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		if bytes.is_empty() or bytes.size() % 6 or positions.size() > 65535 \
				or shading.size() != positions.size() or paint.size() != positions.size():
			return null
		# Each source part is 16-bit indexed. Drop every unreferenced vertex.
		var remap := PackedInt32Array()
		remap.resize(positions.size())
		remap.fill(-1)
		var pose := local * _rest(part)
		for offset in range(0, bytes.size(), 2):
			var index := bytes.decode_u16(offset)
			if index >= remap.size():
				return null
			if remap[index] < 0:
				remap[index] = vertices.size()
				vertices.append(pose * positions[index])
				normals.append(pose.basis * shading[index])
				colours.append(paint[index])
			indices.append(remap[index])
	var output := []
	output.resize(Mesh.ARRAY_MAX)
	output[Mesh.ARRAY_VERTEX] = vertices
	output[Mesh.ARRAY_NORMAL] = normals
	output[Mesh.ARRAY_COLOR] = colours
	output[Mesh.ARRAY_INDEX] = indices
	var combined := ArrayMesh.new()
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output)
	return combined
