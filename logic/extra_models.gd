extends RefCounted
## Append these tables to the original six entries. All positions are in metres,
## in the same model space as art/arsenal/grip.glb. Hip angles are in radians.
const FIRST := 7
const GUNS := [
	preload("res://art/arsenal/blade.glb"),
	preload("res://art/arsenal/judge.glb"),
	preload("res://art/arsenal/trident.glb"),
	preload("res://art/arsenal/double.glb"),
	preload("res://art/arsenal/fang.glb"),
	preload("res://art/arsenal/whisper.glb"),
	preload("res://art/arsenal/twin.glb"),
	preload("res://art/arsenal/bolt.glb"),
	preload("res://art/arsenal/hammer.glb"),
]
const ICONS := [
	preload("res://art/ui/weapons/blade.png"),
	preload("res://art/ui/weapons/judge.png"),
	preload("res://art/ui/weapons/trident.png"),
	preload("res://art/ui/weapons/double.png"),
	preload("res://art/ui/weapons/fang.png"),
	preload("res://art/ui/weapons/whisper.png"),
	preload("res://art/ui/weapons/twin.png"),
	preload("res://art/ui/weapons/bolt.png"),
	preload("res://art/ui/weapons/hammer.png"),
]
const MUZZLES := [
	Vector3(0, 0.167, -0.231),
	Vector3(0, 0.019, -0.258),
	Vector3(0, 0.001, -0.622),
	Vector3(0, 0.005, -0.480),
	Vector3(0, 0.006, -0.767),
	Vector3(0, 0.004, -0.506),
	Vector3(0.125, 0.012, -0.171),
	Vector3(0, 0.040, -0.583),
	Vector3(0, 0.005, -0.504),
]
const SIGHT_RESTS := [
	Vector3(0, -0.160, -0.349),
	Vector3(0, -0.094, -0.329),
	Vector3(0, -0.108, -0.384),
	Vector3(0, -0.069, -0.355),
	Vector3(0, -0.113, -0.413),
	Vector3(0, -0.088, -0.337),
	Vector3(0, -0.111, -0.389),
	Vector3(0, -0.106, -0.381),
	Vector3(0, -0.137, -0.452),
]
const SIGHT_PITCH := [0.0, 0.022, 0.007, 0.012, 0.005, 0.005, 0.0, 0.014, 0.008]
const MAG_GRIPS := [
	Vector3.ZERO,
	Vector3(-0.034, 0, -0.058),
	Vector3(0, -0.143, -0.156),
	Vector3(0, 0.005, -0.117),
	Vector3(0, -0.108, -0.146),
	Vector3(0, -0.146, -0.148),
	Vector3(0.125, -0.164, 0.045),
	Vector3(0, 0.040, -0.151),
	Vector3(0, 0.005, -0.149),
]
const BOLT_GRIPS := [
	Vector3.ZERO,
	Vector3(-0.012, 0.038, 0.089),
	Vector3(-0.086, 0.019, 0.005),
	Vector3(0, -0.034, -0.113),
	Vector3(-0.096, -0.011, 0.025),
	Vector3(-0.068, 0.011, -0.014),
	Vector3(0.112, 0.024, 0.034),
	Vector3(-0.045, 0.037, -0.118),
	Vector3(-0.032, -0.053, -0.304),
]
const BOLT_TRAVEL := [0.0, 0.022, 0.079, 0.036, 0.103, 0.052, 0.040, 0.269, 0.156]
const PINS := [
	Vector3(0, 0.167, -0.231),
	Vector3(0, 0.079, -0.211),
	Vector3(0, 0.086, -0.439),
	Vector3(0, 0.048, -0.419),
	Vector3(0, 0.092, -0.511),
	Vector3(0, 0.072, -0.315),
	Vector3(0.125, 0.046, -0.122),
	Vector3(0, 0.0845, -0.435),
	Vector3(0, 0.1125, -0.391),
]
const HIP_OFFSETS := [
	Vector3(-0.003, 0.110, 0.036),
	Vector3(-0.043, 0.069, 0.049),
	Vector3(-0.003, 0.014, -0.018),
	Vector3(-0.007, 0.036, 0.038),
	Vector3(0.013, -0.016, -0.035),
	Vector3(-0.019, 0.029, 0.021),
	Vector3(-0.211, 0.055, 0.049),
	Vector3(-0.041, 0.008, -0.026),
	Vector3(-0.014, -0.026, -0.062),
]
const HIP_ANGLES := [
	Vector3(-0.117, 0.300, 0.248),
	Vector3(0.010, 0.120, -0.067),
	Vector3(-0.008, 0.027, -0.034),
	Vector3(0.011, 0.083, -0.053),
	Vector3(0.003, -0.002, -0.015),
	Vector3(-0.007, 0.038, -0.021),
	Vector3(0.026, -0.070, 0.047),
	Vector3(-0.009, -0.004, 0.017),
	Vector3(-0.015, 0.003, -0.009),
]

# The imported operator's right hand already wraps this grip. Build the matching
# left arm once per suit. Reversing triangle winding keeps back-face culling on.
const TWIN_SPREAD := 0.125
const TWIN_RACK := Vector3(-TWIN_SPREAD, 0, 0)
static var _twins: Dictionary[Mesh, ArrayMesh] = {}

static func _twin_indices(indices: PackedInt32Array, right: PackedInt32Array) -> PackedInt32Array:
	var result := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		var a := right[indices[i]]
		var b := right[indices[i + 1]]
		var c := right[indices[i + 2]]
		if a >= 0 and b >= 0 and c >= 0:
			result.append_array(PackedInt32Array([a, b, c, a + 1, c + 1, b + 1]))
	return result

static func twin_arms(source: Mesh) -> ArrayMesh:
	if _twins.has(source):
		return _twins[source]
	var data := source.surface_get_arrays(0)
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var right := PackedInt32Array()
	right.resize(data[Mesh.ARRAY_VERTEX].size())
	right.fill(-1)
	for i in right.size():
		var p: Vector3 = data[Mesh.ARRAY_VERTEX][i]
		if p.x + 0.55 * p.z < -0.10:
			continue
		right[i] = positions.size()
		for sign_x in [1.0, -1.0]:
			var scale_x := Vector3(sign_x, 1, 1)
			positions.append(p * scale_x)
			normals.append(data[Mesh.ARRAY_NORMAL][i] * scale_x)
			colors.append(data[Mesh.ARRAY_COLOR][i])
	var pair := []
	pair.resize(Mesh.ARRAY_MAX)
	pair[Mesh.ARRAY_VERTEX] = positions
	pair[Mesh.ARRAY_NORMAL] = normals
	pair[Mesh.ARRAY_COLOR] = colors
	pair[Mesh.ARRAY_INDEX] = _twin_indices(data[Mesh.ARRAY_INDEX], right)
	var lods := {}
	for level in RenderingServer.mesh_get_surface(source.get_rid(), 0).get("lods", []):
		var bytes: PackedByteArray = level.index_data
		var indices := PackedInt32Array()
		indices.resize(bytes.size() / 2)
		for j in indices.size():
			indices[j] = bytes.decode_u16(j * 2)
		# The very last imported level can contain only the left sleeve.
		var reduced := _twin_indices(indices, right)
		if reduced.size() >= 60:
			lods[level.edge_length] = reduced
	var arms := ArrayMesh.new()
	arms.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, pair, [], lods)
	_twins[source] = arms
	return arms
