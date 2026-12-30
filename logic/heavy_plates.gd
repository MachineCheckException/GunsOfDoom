extends RefCounted
## A paired, stepped mantle and segmented back plate. One shared draw surface
## sits on the Spine joint at either LOD. It does not emit light through walls.
static var _mesh: ArrayMesh
const RIM := Color("222b32")
const STEEL := Color("62747b")
const BRASS := Color("f49e22")
const STRIPE := Color("ffdb6c")

static func mount(spine: Node3D) -> MeshInstance3D:
	if not _mesh:
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		for side in [-1, 1]:
			var shoulder := Vector3(0.255 * side, 0.39, 0)
			_piece(s, shoulder, Vector3(0.227, 0.17, 0.425), RIM, side * -0.24)
			_piece(s, shoulder + Vector3.UP * 0.044, Vector3(0.228, 0.105, 0.44), STEEL, side * -0.24)
			_piece(s, shoulder + Vector3.UP * 0.07, Vector3(0.158, 0.093, 0.451), BRASS, side * -0.24)
			_piece(s, shoulder + Vector3.UP * 0.088, Vector3(0.052, 0.1, 0.454), STRIPE, side * -0.24)
			for i in 2:
				_piece(s, shoulder + Vector3(side * 0.042, -0.088 - 0.052 * i, 0.012), Vector3(0.127, 0.06, 0.33), STEEL if i else RIM, side * -0.28)
		_piece(s, Vector3(0, 0.31, 0.208), Vector3(0.396, 0.41, 0.17), RIM, 0.0)
		for i in 3:
			_piece(s, Vector3(0, 0.25 + 0.068 * i, 0.3), Vector3(0.265 - 0.05 * i, 0.032, 0.032), BRASS, 0.0)
		s.generate_normals()
		var paint := StandardMaterial3D.new()
		paint.vertex_color_use_as_albedo = true
		paint.metallic = 0.22
		paint.roughness = 0.65
		s.set_material(paint)
		_mesh = s.commit()
	var piece := MeshInstance3D.new()
	piece.name = "HeavyMantle"
	piece.mesh = _mesh
	spine.add_child(piece)
	return piece

static func _piece(s: SurfaceTool, center: Vector3, size: Vector3, color: Color, tilt: float) -> void:
	var turn := Basis(Vector3.BACK, tilt)
	var p := PackedVector3Array()
	for i in 8:
		var corner := Vector3(i & 1, (i >> 1) & 1, (i >> 2) & 1) - Vector3.ONE * 0.5
		p.append(center + turn * (size * corner))
	for index in [0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1,
			2, 3, 7, 2, 7, 6, 0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3]:
		s.set_color(color)
		s.add_vertex(p[index])
