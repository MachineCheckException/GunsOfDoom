shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 p = abs(floor(UV * 96.0) - 47.5);
	float rim = max(p.x, p.y);
	float d = abs(length(p) - 29.0);
	bool arrow = abs((UV.x - 0.55) * 96.0 + p.y - 7.0) < 2.0 || abs((UV.x - 0.55) * 96.0 + p.y + 6.0) < 2.0;
	if ((rim > 42.0 && min(p.x, p.y) > 24.0) || d < 1.5 || (p.y < 12.0 && arrow)) {
		ALBEDO = vec3(0.61, 0.99, 0.51);
	} else {
		discard;
	}
}
