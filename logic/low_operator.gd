extends RefCounted
## Low renders the rigid plates as a single surface. The original joint nodes
## still run the IK, shoulder, aim, lean and weapon animations in Rival.
static var _cache: Dictionary[PackedScene, PackedScene] = {}
const PAINT := preload("res://shaders/operator_low.gdshader")
const ARMOUR_BIAS := 0.25
const VISOR_BIAS := 0.53
const JOINT_COUNT := 9
# A 2.5 m combined box extends about 1 m closer to the viewer than an
# individual plate. Compensate around the 8–12 m transition between rigs.
const EDGE_SCALE := 0.9

static func rig(source: PackedScene) -> PackedScene:
	if not _cache.has(source):
		var unit := source.instantiate() as Node3D
		_cache[source] = _assemble(unit)
		unit.free()
	return _cache[source] # Fall back to the source if its format changes.

static func _assemble(unit: Node3D) -> PackedScene:
	var hips := unit.find_child("*_Hips", true, false) as MeshInstance3D
	var spine := unit.find_child("*_Spine", true, false) as MeshInstance3D
	var rack := unit.find_child("*_Rack", true, false) as Node3D
	# Same order as Rival._upload_pose. The distant rig already bakes the
	# head and belt into the chest, and the boots into the shins.
	var parts: Array[MeshInstance3D] = [spine]
	for side in ["L", "R"]:
		var thigh := unit.find_child("*_%s_Thigh" % side, true, false) as MeshInstance3D
		parts.append(thigh)
		parts.append(thigh.get_child(0) as MeshInstance3D)
	var compact := hips.mesh == null
	if not compact:
		parts.append(hips)
		parts.append(unit.find_child("*_Head", true, false))
		parts.append(parts[2].get_child(0) as MeshInstance3D)
		parts.append(parts[4].get_child(0) as MeshInstance3D)
	elif not _rack(rack, unit):
		return null
	var mesh := _bake(parts)
	if not mesh:
		return null
	for part in parts:
		part.mesh = null
	hips.mesh = mesh
	# Bounds are relative to the moving pelvis. Include the longest fully
	# extended leg, the helmet at maximum lean, and the crouched knees.
	hips.custom_aabb = AABB(Vector3.ONE * -1.25, Vector3.ONE * 2.5)
	var result := PackedScene.new()
	return result if result.pack(unit) == OK else null

static func _rack(rack: Node3D, unit: Node3D) -> bool:
	# Compact weapons already include both arms. Swap a shared mesh on the
	# existing, animated rack instead of parenting all the inactive models.
	var weapons: Array[Mesh] = []
	for gun in rack.get_children():
		if not gun is MeshInstance3D or not gun.mesh or gun.name != "Weapon%d" % (weapons.size() + 1):
			return false
		weapons.append(gun.mesh)
		gun.free()
	if weapons.is_empty():
		return false
	var held := MeshInstance3D.new()
	held.name = "Held"
	held.mesh = weapons[0]
	held.set_meta(&"weapons", weapons)
	rack.add_child(held)
	held.owner = unit
	return true

static func _bake(parts: Array[MeshInstance3D]) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	var base: Array[PackedInt32Array] = []
	var changes := {}
	for i in parts.size():
		var geometry := parts[i].mesh
		if not geometry or geometry.get_surface_count() != 1:
			return null
		var arrays := geometry.surface_get_arrays(0)
		var start := vertices.size()
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		colours.append_array(arrays[Mesh.ARRAY_COLOR])
		if vertices.size() != normals.size() or vertices.size() != colours.size() or vertices.size() - start > 65535:
			return null
		# The armour shader uses only RGB. Alpha stores a rigid joint
		# index. Unmerged arms and weapons retain their opaque value 255.
		for v in range(start, vertices.size()):
			var pigment := colours[v]
			pigment.a8 = i
			colours[v] = pigment
		var local: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for index in local.size():
			local[index] += start
		indices.append_array(local)
		base.append(local)
		# Retain the individual glTF reduction levels and the original visor
		# preference. Only their distance to the shared bounds is now common.
		var scale := VISOR_BIAS / ARMOUR_BIAS if parts[i].name.ends_with("_Head") else 1.0
		var lods: Array = RenderingServer.mesh_get_surface(geometry.get_rid(), 0).get("lods", [])
		for lod: Dictionary in lods:
			var bytes: PackedByteArray = lod.index_data
			if bytes.is_empty() or bytes.size() % 6:
				return null
			var layer := PackedInt32Array()
			layer.resize(bytes.size() / 2)
			for n in layer.size():
				layer[n] = start + bytes.decode_u16(2 * n)
			var edge: float = lod.edge_length * scale * EDGE_SCALE
			if not changes.has(edge):
				changes[edge] = {}
			changes[edge][i] = layer
	var levels := {}
	var edges := changes.keys()
	edges.sort()
	for edge: float in edges:
		for i: int in changes[edge]:
			base[i] = changes[edge][i]
		var step := PackedInt32Array()
		for piece in base:
			step.append_array(piece)
		levels[edge] = step
	var output := []
	output.resize(Mesh.ARRAY_MAX)
	output[Mesh.ARRAY_VERTEX] = vertices
	output[Mesh.ARRAY_NORMAL] = normals
	output[Mesh.ARRAY_COLOR] = colours
	output[Mesh.ARRAY_INDEX] = indices
	var combined := ArrayMesh.new()
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output, [], levels)
	return combined
