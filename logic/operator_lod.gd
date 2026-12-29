extends RefCounted
## Assemble a compact six-surface rig once per uniform. Use the glTF importer's
## coarse triangles and original pivots, so even distant silhouettes, colours,
## kneeling, aim and gun lengths follow the same models as nearby players.
static var _cache: Dictionary[PackedScene, PackedScene] = {}
const PISTOL := preload("res://logic/ballistics.gd").PISTOL
const PISTOL_OFFSET := Vector3(-0.052, 0.005, -0.140)
static var _pistol_arms: Dictionary[Mesh, ArrayMesh] = {}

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
		var rest := rack.position
		var original := arms.mesh
		if i + 1 == PISTOL:
			arms.mesh = pistol_arms(original)
			rack.position += PISTOL_OFFSET
		var held := _merge(rack, parts, i + 1 == PISTOL)
		rack.position = rest
		arms.mesh = original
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

static func pistol_arms(source: Mesh) -> ArrayMesh:
	# Pose each suit once, retaining its original paint and all imported
	# detail levels. A near-to-far transition never changes the grip.
	if _pistol_arms.has(source):
		return _pistol_arms[source]
	var arrays := source.surface_get_arrays(0)
	var rest: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var points := rest.duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	# Shoulder, elbow and wrist pivots in models/operators.py's Aim space.
	# Both new elbow positions preserve the lengths of the two rigid bones.
	_bend(rest, points, normals, true, Vector3(-0.225, -0.007, -0.002),
		Vector3(-0.209, -0.240, -0.270), Vector3(0.054, -0.088, -0.531),
		Vector3(-0.2702, -0.3230, -0.1585), Vector3(-0.075, -0.028, 0.137))
	_bend(rest, points, normals, false, Vector3(0.225, -0.007, -0.002),
		Vector3(0.282, -0.291, -0.081), Vector3(0.153, -0.108, -0.219),
		Vector3(0.2767, -0.2228, -0.2042), PISTOL_OFFSET)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	var lods := {}
	for level in RenderingServer.mesh_get_surface(source.get_rid(), 0).get("lods", []):
		var bytes: PackedByteArray = level.index_data
		var indices := PackedInt32Array()
		indices.resize(bytes.size() / 2)
		for i in indices.size():
			indices[i] = bytes.decode_u16(i * 2)
		lods[level.edge_length] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	_pistol_arms[source] = result
	return result

static func _bend(rest: PackedVector3Array, points: PackedVector3Array, normals: PackedVector3Array,
		left: bool, shoulder: Vector3, elbow: Vector3, wrist: Vector3, target: Vector3, shift: Vector3) -> void:
	var upper := Basis(Quaternion((elbow - shoulder).normalized(), (target - shoulder).normalized()))
	var forearm := (wrist - elbow).normalized()
	var lower := Basis(Quaternion(forearm, (wrist + shift - target).normalized()))
	var axis := (wrist - shoulder).normalized()
	for i in rest.size():
		var p := rest[i]
		# This plane runs through the gap between the two original arms.
		if (p.x + 0.55 * p.z < -0.10) != left:
			continue
		var bend := smoothstep(-0.075, 0.075, (p - elbow).dot(axis))
		var hand := smoothstep(-0.060, 0.018, (p - wrist).dot(forearm))
		var top := shoulder + upper * (p - shoulder)
		var base := target + lower * (p - elbow)
		points[i] = top.lerp(base, bend).lerp(p + shift, hand)
		var n := normals[i]
		normals[i] = (upper * n).lerp(lower * n, bend).lerp(n, hand).normalized()

static func _rest(node: Node3D) -> Transform3D:
	# Templates are deliberately outside the scene tree.
	var pose := node.transform
	var parent := node.get_parent() as Node3D
	while parent:
		pose = parent.transform * pose
		parent = parent.get_parent() as Node3D
	return pose

static func _merge(pivot: Node3D, parts: Array, pistol := false) -> ArrayMesh:
	var local := _rest(pivot).affine_inverse()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for part: MeshInstance3D in parts:
		if pistol and part.name == &"DartMagazine":
			continue # Entirely inside the grip at this distance.
		var mesh := part.mesh
		if not mesh or mesh.get_surface_count() != 1:
			return null
		var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", [])
		if lods.is_empty():
			return null
		# The coarsest armour loses its coloured plates. Keep one more
		# level on the helmet, jacket and shoulders for team recognition.
		var armour := part.name.get_slice("_", 1) in ["Hips", "Spine", "Aim", "Head"]
		# The coarsest level loses Pike's optic and the back of Dart's slide.
		var detail := armour or part.name in [&"PikeFrame", &"DartBolt"]
		var level := -2 if detail and lods.size() > 1 else -1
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
	if pistol:
		# The arm LOD stops at the cuffs. Bridge both cuffs to the grip
		# with 24 triangles, baked into the same draw as the gun.
		var glove := BoxMesh.new()
		glove.size = Vector3(0.083, 0.100, 0.092)
		var box := glove.surface_get_arrays(0)
		for centre in [Vector3(0.028, -0.085, 0.018), Vector3(-0.032, -0.103, -0.013)]:
			var start := vertices.size()
			for point in box[Mesh.ARRAY_VERTEX]:
				vertices.append(centre + point)
				colours.append(Color("242b34").srgb_to_linear())
			normals.append_array(box[Mesh.ARRAY_NORMAL])
			for index in box[Mesh.ARRAY_INDEX]:
				indices.append(start + index)
	var output := []
	output.resize(Mesh.ARRAY_MAX)
	output[Mesh.ARRAY_VERTEX] = vertices
	output[Mesh.ARRAY_NORMAL] = normals
	output[Mesh.ARRAY_COLOR] = colours
	output[Mesh.ARRAY_INDEX] = indices
	var combined := ArrayMesh.new()
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output)
	return combined
