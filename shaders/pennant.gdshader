shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

void vertex() {
	// Model-space X is distance from the rope. A small delayed second
	// ripple keeps the two free corners independent of the fixed edge.
	float lift = smoothstep(0.055, 1.08, VERTEX.x);
	float phase = TIME * 3.1 - VERTEX.x * 9.0 + VERTEX.y * 1.25;
	VERTEX.z += lift * (0.070 * sin(phase) + 0.024 * sin(2.4 * phase - TIME));
	VERTEX.y += lift * 0.025 * sin(phase * 0.81);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb * 0.23;
	ROUGHNESS = 0.94;
}
