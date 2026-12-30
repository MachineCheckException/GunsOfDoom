shader_type spatial;
render_mode unshaded;

varying vec3 p;
varying vec3 n;
varying vec4 tint;

void vertex() {
	p = VERTEX;
	n = NORMAL;
	tint = COLOR;
}

void fragment() {
	vec3 paint = tint.rgb;
	if (tint.a < 0.5) {
		// Coordinates in metres. Shift the heart of the grain per board.
		float k = floor((p.y + 1.1) / 0.22);
		float u = p.x + 0.47 * k;
		float v = p.y * 93.0 + k;
		vec2 knot = vec2(p.x - 0.69 * sin(k * 8.31 + 1.11), fract((p.y + 1.1) / 0.22) - 0.50 + 0.21 * sin(k * 2.69));
		float r = length(knot * vec2(5.4, 1.8)) + 0.44 * step(0.52, fract(k * 0.651));
		float fibres = v + 1.2 * sin(u * 3.2 + sin(v * 0.13)) + 1.8 * exp(-2.2 * r);
		float grain = sin(fibres * 1.6) + 0.65 * sin(fibres * 3.7 + u * 0.43);
		float eye = exp(-6.0 * r);
		float edge = abs(fract((p.y + 1.1) / 0.22) - 0.5);
		paint *= 0.97 + 0.058 * grain + eye * (0.32 * sin(r * 45.0) - 0.64);
		paint *= 1.0 - 0.27 * smoothstep(0.39, 0.49, edge);
		paint *= 1.0 - 0.25 * smoothstep(0.81, 0.95, abs(p.x));
	}
	paint *= 0.70 + 0.26 * abs(n.z) + 0.30 * n.y + 0.14 * n.x;
	ALBEDO = OUTPUT_IS_SRGB ? paint : pow(paint, vec3(2.2));
}
