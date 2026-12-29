shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
uniform float strength = 1.0;
void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float shade = 1.0 - smoothstep(0.05, 0.98, dot(p, p));
	ALBEDO = vec3(0.055, 0.050, 0.062);
	ALPHA = strength * shade * 0.52;
}
