extends RefCounted
## Shared mesh for local and replicated fire.

static func crown() -> ArrayMesh:
	# Two conical crowns with short, asymmetric jets around the hot central core.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for layer in 2:
		var count := 14
		var strength := 1.0 if layer == 0 else 0.63
		var arc := PackedVector3Array()
		for i in count:
			var angle := TAU * float(i) / float(count) + layer * 0.32
			var reach := 0.036 if i % 2 == 0 else 0.088 + 0.018 * sin(7.7 * i)
			var depth := 0.05 + sin(i * 3.9) * 0.03 + 0.032 * (1 - layer)
			arc.append(Vector3(cos(angle) * reach * strength, sin(angle) * reach * strength, -depth))
		var core := Color(1.0, 0.98, 0.56)
		var gold := Color(1.0, 0.24, 0.011) if layer == 0 else Color(1.0, 0.65, 0.08)
		for i in count:
			for tip in [0, 1]:
				st.set_color(core)
				st.add_vertex(Vector3(0, 0, -0.003 if tip == 0 else -0.235 * strength))
				st.set_color(gold)
				st.add_vertex(arc[(i + tip) % count])
				st.add_vertex(arc[(i + 1 - tip) % count])
	st.generate_normals()
	return st.commit()
