shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;

// One strip and a small billboard per round. UV.x follows the moving tip.
void fragment() {
	float t = clamp(UV.x, 0.0, 1.0);
	bool tip = UV.x > 1.5;
	float d = tip ? length((UV - vec2(2.5, 0.5)) * 2.0) : abs(UV.y * 2.0 - 1.0);
	float hot = 1.0 - smoothstep(0.06, 0.35, d);
	float glow = max(0.0, 1.0 - d);
	float opacity = max(hot, glow * 0.89);
	float taper = tip ? 1.0 : (0.58 + 0.42 * sqrt(t));
	ALBEDO = mix(COLOR.rgb, vec3(1.0, 1.0, 0.87), hot * (0.86 + 0.14*t));
	ALPHA = clamp(COLOR.a * opacity * taper, 0.0, 1.0);
}
