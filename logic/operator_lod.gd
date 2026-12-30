extends RefCounted
## Assemble a compact six-surface rig once per uniform. Use the glTF importer's
## coarse triangles and original pivots, so even distant silhouettes, colours,
## kneeling, aim and gun lengths follow the same models as nearby players.
static var _cache: Dictionary[PackedScene, PackedScene] = {}
const Ballistics = preload("res://logic/ballistics.gd")
const Equipment = preload("res://logic/view_weapon.gd")
const Extra = Equipment.Extra
const Motion = Equipment.Motion
const PISTOL := Ballistics.PISTOL
const PISTOL_OFFSET := Vector3(-0.052, 0.005, -0.140)
static var _pistol_arms: Dictionary[Mesh, ArrayMesh] = {}
static var _loading_arms: Dictionary[Mesh, Dictionary] = {}
enum Grip { SEATED, RELEASED, FRESH, INSERT, HANDLE, PULLED }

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
	rivet_arms(arms.mesh)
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
		if i + 1 == PISTOL or Motion.pistol_grip(i + 1):
			arms.mesh = pistol_arms(original)
			rack.position += PISTOL_OFFSET
		elif i + 1 == Motion.TWIN:
			arms.mesh = Extra.twin_arms(original)
			rack.position += Extra.TWIN_RACK
		var held := _merge(rack, parts, i + 1)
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

static func rivet_arms(source: Mesh) -> ArrayMesh:
	return loading_arms(source, Ballistics.RIVET)

static func loading_arms(source: Mesh, id: int) -> ArrayMesh:
	# Only near operators pay for the six elbow poses. Suits share this cache,
	# including when a whole team reloads the same gun at once.
	if not _loading_arms.has(source):
		_loading_arms[source] = {}
	if _loading_arms[source].has(id):
		return _loading_arms[source][id]
	var grips: Array[Vector3] = []
	if Motion.CONTACTS.has(id):
		var motion := Motion.new()
		motion.id = id
		for time: float in Motion.CONTACTS[id]:
			motion.load_pose(time, true)
			grips.append(motion.grip)
	else:
		var box: Vector3 = Equipment.MAG_GRIPS[id - 1]
		var bolt: Vector3 = Equipment.BOLT_GRIPS[id - 1]
		grips.assign([box, Equipment.departing_cell(id, 0.285) * box,
			Equipment.arriving_cell(id, 0.35) * box, Equipment.arriving_cell(id, 0.54) * box,
			bolt, bolt + Vector3.BACK * Equipment.BOLT_TRAVEL[id - 1]])
	var arrays := source.surface_get_arrays(0)
	var rest: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var original: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	if id == Motion.JUDGE:
		arrays = pistol_arms(source).surface_get_arrays(0)
	var result := ArrayMesh.new()
	result.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	var poses: Array[Array] = []
	var shoulder := Vector3(-0.225, -0.007, -0.002)
	var elbow := Vector3(-0.209, -0.240, -0.270)
	var wrist := Vector3(0.054, -0.088, -0.531)
	var upper := elbow.distance_to(shoulder)
	var lower := elbow.distance_to(wrist)
	for grip: Vector3 in grips:
		var shift := grip - Equipment.HAND_STOP
		if id == Motion.JUDGE:
			shift = Vector3(-0.075, -0.028, 0.137) + grip - Equipment.PISTOL_GRIP
		var delta := wrist + shift - shoulder
		var axis := delta.normalized()
		var distance := minf(delta.length(), upper + lower)
		var along := (upper * upper - lower * lower + distance * distance) / (2.0 * distance)
		var pole := Vector3(-0.9, -1.0, -0.1).slide(axis).normalized()
		var target := shoulder + axis * along + pole * sqrt(maxf(0, upper * upper - along * along))
		var vertices := rest.duplicate()
		var normals := original.duplicate()
		_bend(rest, vertices, normals, true, shoulder, elbow, wrist, target, shift)
		if id == Motion.JUDGE:
			_bend(rest, vertices, normals, false, Vector3(0.225, -0.007, -0.002),
				Vector3(0.282, -0.291, -0.081), Vector3(0.153, -0.108, -0.219),
				Vector3(0.2767, -0.2228, -0.2042), PISTOL_OFFSET)
		var pose := []
		pose.resize(Mesh.ARRAY_MAX)
		pose[Mesh.ARRAY_VERTEX] = vertices
		pose[Mesh.ARRAY_NORMAL] = normals
		pose[Mesh.ARRAY_TANGENT] = arrays[Mesh.ARRAY_TANGENT]
		result.add_blend_shape(Grip.keys()[poses.size()])
		poses.append(pose)
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, poses)
	_loading_arms[source][id] = result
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

static func _merge(pivot: Node3D, parts: Array, weapon := 0) -> ArrayMesh:
	var local := _rest(pivot).affine_inverse()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for part: MeshInstance3D in parts:
		if weapon == PISTOL and part.name == &"DartMagazine":
			continue # Entirely inside the grip at this distance.
		if weapon == Ballistics.RIVET and part.name in [&"RivetMagazine", &"RivetBolt"]:
			continue # Replaced with the feed and box silhouette below.
		var mesh := part.mesh
		if not mesh or mesh.get_surface_count() != 1:
			return null
		var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", [])
		if lods.is_empty():
			return null
		# The coarsest armour loses its coloured plates. Keep one more
		# level on the helmet, jacket and shoulders for team recognition.
		var armour := part.name.get_slice("_", 1) in ["Hips", "Spine", "Aim", "Head"]
		# Keep optics, the pistol slide and the heavy shroud. The last
		# generated level of RivetFrame contains only the inner barrel.
		# TWIN's mirrored mesh already omits the original one-arm tail level.
		var detail := (armour and weapon != Motion.TWIN) or part.name in [
			&"PikeFrame", &"DartBolt", &"RivetFrame", &"JudgeFrame", &"WhisperFrame", &"DoubleBolt"]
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
	if weapon == PISTOL or Motion.pistol_grip(weapon) or weapon == Motion.TWIN:
		# The arm LOD stops at the cuffs. Bridge both cuffs to the grip
		# with 24 triangles, baked into the same draw as the gun.
		var glove := BoxMesh.new()
		glove.size = Vector3(0.083, 0.100, 0.092)
		var box := glove.surface_get_arrays(0)
		var centres := [Vector3(0.028, -0.085, 0.018), Vector3(-0.032, -0.103, -0.013)]
		if weapon == Motion.TWIN:
			centres = [Vector3(0.148, -0.085, 0.018), Vector3(-0.148, -0.085, 0.018)]
		for centre in centres:
			var start := vertices.size()
			for point in box[Mesh.ARRAY_VERTEX]:
				vertices.append(centre + point)
				colours.append(Color("242b34").srgb_to_linear())
			normals.append_array(box[Mesh.ARRAY_NORMAL])
			for index in box[Mesh.ARRAY_INDEX]:
				indices.append(start + index)
	elif weapon == Ballistics.RIVET:
		_rivet_details(vertices, normals, colours, indices)
	elif weapon == Motion.HAMMER:
		_blocks(vertices, normals, colours, indices, [
			[Vector3(0, 5, -433), Vector3(108, 108, 142), "292d39"],
			[Vector3(0, 5, -426), Vector3(122, 122, 27), "ff7025"]])
	elif weapon == Motion.FANG:
		_blocks(vertices, normals, colours, indices, [
			[Vector3(0, 1, -177), Vector3(69, 71, 453), "831d3d"],
			[Vector3(0, 27, -335), Vector3(74, 18, 194), "e8dcc5"],
			[Vector3(0, 72, -3), Vector3(41, 85, 88), "292d39"],
			[Vector3(0, 5, -732), Vector3(50, 50, 70), "4f2035"]])
	var output := []
	output.resize(Mesh.ARRAY_MAX)
	output[Mesh.ARRAY_VERTEX] = vertices
	output[Mesh.ARRAY_NORMAL] = normals
	output[Mesh.ARRAY_COLOR] = colours
	output[Mesh.ARRAY_INDEX] = indices
	var combined := ArrayMesh.new()
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output)
	return combined

static func _rivet_details(vertices: PackedVector3Array, normals: PackedVector3Array,
		colours: PackedColorArray, indices: PackedInt32Array) -> void:
	# The generated LOD preserves the receiver but collapses the jacket,
	# hood and exposed rounds. Bake these shapes into the same arm surface,
	# once per suit. All measurements here are in local millimetres.
	var blocks := [
		[Vector3(0, 5, -311), Vector3(93, 88, 186), "c83343"],
		[Vector3(0, 6, -521), Vector3(88, 88, 246), "455662"],
		[Vector3(0, 6, -405), Vector3(99, 99, 24), "c83343"],
		[Vector3(0, 6, -628), Vector3(99, 99, 24), "c83343"],
		[Vector3(0, 6, -756), Vector3(81, 81, 105), "697e88"],
		[Vector3(0, 6, -714), Vector3(87, 87, 23), "c83343"],
		[Vector3(0, 67, -629), Vector3(24, 50, 20), "2b3741"],
		[Vector3(0, 153, -37), Vector3(103, 21, 39), "455662"],
		[Vector3(0, -57, -304), Vector3(88, 88, 95), "242b34"],
		[Vector3(-37, -78, -248), Vector3(69, 84, 86), "242b34"],
		[Vector3(-4, -138, -151), Vector3(145, 153, 135), "2b3741"],
		[Vector3(-4, -84, -151), Vector3(154, 28, 143), "c83343"],
		[Vector3(-4, -199, -151), Vector3(150, 15, 143), "ffbb39"],
	]
	for side in [-1, 1]:
		blocks.append([Vector3(side * 42, 105, -37), Vector3(18, 88, 39), "455662"])
		blocks.append([Vector3(side * 55, 37, -34), Vector3(10, 30, 190), "c83343"])
	for i in 4:
		blocks.append([Vector3(-94, 5 - i * 22, -140), Vector3(55, 19, 84), "efaf4d"])
	_blocks(vertices, normals, colours, indices, blocks)

static func _blocks(vertices: PackedVector3Array, normals: PackedVector3Array,
		colours: PackedColorArray, indices: PackedInt32Array, blocks: Array) -> void:
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	var faces := cube.surface_get_arrays(0)
	for block in blocks:
		var colour := Color(block[2]).srgb_to_linear()
		var start := vertices.size()
		for vertex: Vector3 in faces[Mesh.ARRAY_VERTEX]:
			vertices.append((block[0] + vertex * block[1]) * 0.001)
			colours.append(colour)
		normals.append_array(faces[Mesh.ARRAY_NORMAL])
		for index in faces[Mesh.ARRAY_INDEX]:
			indices.append(start + index)
