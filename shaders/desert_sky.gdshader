shader_type sky;

float hash21(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.11369, 0.13787));
	q += dot(q, q.yzx + 19.19);
	return fract((q.x + q.y) * q.z);
}

float cloud_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0)), f.x), f.y);
}

void sky() {
	float h = max(0.0, EYEDIR.y);
	float sun = clamp(dot(EYEDIR, normalize(vec3(0.72, 1.18, 0.5))), 0.0, 1.0);
	vec3 horizon = vec3(0.99, 0.85, 0.66);
	vec3 noon = mix(vec3(0.47, 0.70, 0.84), vec3(0.13, 0.39, 0.64), h);
	vec3 color = mix(horizon, noon, 1.0 - exp(-5.0 * h));
	vec2 p = EYEDIR.xz * vec2(2.6, 4.7) / (h + 0.12);
	float f = cloud_noise(p) * 0.55 + cloud_noise(p * 2.16) * 0.26
		+ cloud_noise(p * 4.31) * 0.13 + cloud_noise(p * 9.0) * 0.06;
	color = mix(color, vec3(1.0, 0.96, 0.87), smoothstep(0.52, 0.81, f) * smoothstep(0.04, 0.35, h) * 0.63);
	color += vec3(0.92, 0.70, 0.36) * (0.26 * pow(sun, 8.0) + 0.60 * pow(sun, 130.0));
	COLOR = mix(color, vec3(1.0, 0.98, 0.89), smoothstep(0.9995, 0.99965, sun));
}
