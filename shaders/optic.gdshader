shader_type canvas_item;
render_mode unshaded;

// A single full-screen draw, without a screen copy or a second 3D viewport.
// Measure both axes in units of the aperture radius for wide phones.
uniform vec2 lens_scale = vec2(4.0, 2.25);

void fragment() {
	vec2 p = (UV - vec2(0.5)) * lens_scale;
	float r = length(p);
	float edge = max(fwidth(r), 0.0007);
	float rim = smoothstep(1.0 - edge, 1.0 + edge, r);
	float wall = 1.0 - smoothstep(1.025, 1.08, r);
	float sky = clamp(0.4 - p.y * 0.55 - p.x * 0.24, 0.0, 1.0);
	float glint = exp(-abs(r - 1.029) * 112.0);
	vec3 steel = vec3(0.021, 0.032, 0.044) + wall * vec3(0.022, 0.034, 0.044);
	steel += glint * (0.25 + 0.75 * sky) * vec3(0.15, 0.21, 0.24);
	float vignette = smoothstep(0.64, 1.0, r);
	float inner = vignette * vignette;
	vec4 glass = vec4(0.009, 0.08, 0.096, 0.018 + inner * 0.52);
	COLOR = mix(glass, vec4(steel, 1.0), rim);
}
