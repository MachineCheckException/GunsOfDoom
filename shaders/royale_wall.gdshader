shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

// A translucent, depth-tested boundary. Use height in metres so the bands
// cross ramps, tunnels and open ground at the same rate.
varying float elevation;

void vertex() {
	elevation = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	float y = elevation * 0.92 - TIME * 0.38;
	float feather = clamp(fwidth(y), 0.015, 0.45);
	float d = abs(fract(y) - 0.5);
	float line = 1.0 - smoothstep(0.02, 0.02 + feather, d);
	float fade = 1.0 - smoothstep(5.0, 11.0, elevation);
	ALBEDO = mix(vec3(1.0, 0.16, 0.07), vec3(1.0, 0.55, 0.16), line);
	ALPHA = (0.19 + 0.32 * line) * fade;
}
