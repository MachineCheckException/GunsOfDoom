shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;

// A small broken rim and carbon mark. The instance basis follows the wall.
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float theta = atan(p.y, p.x);
	float r = length(p) + 0.066*sin(theta*7.0) + 0.041*cos(theta*11.0);
	float ring = smoothstep(0.38, 0.52, r) * (1.0 - smoothstep(0.53, 0.67, r));
	ALBEDO = mix(vec3(0.087, 0.054, 0.045), vec3(0.78, 0.65, 0.48), ring * 0.93);
	ALPHA = max(0.95 * (1.0 - smoothstep(0.32, 0.68, r)), 0.48 * (1.0 - smoothstep(0.56, 1.0, r)));
}
