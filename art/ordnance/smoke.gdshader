shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

// The entire 3.5 m sphere writes depth on every preset. Only the colour
// moves. Holes, dither and transparent overdraw would disclose silhouettes.
varying vec3 local;
void vertex() {
	local = VERTEX;
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 u = vec4(i.x, i.x + 1.0, i.x, i.x + 1.0);
	vec4 v = vec4(i.y, i.y, i.y + 1.0, i.y + 1.0);
	vec4 h = fract(sin(u*15.37 + v*29.31) * 8735.371);
	return mix(mix(h.x,h.y,f.x), mix(h.z,h.w,f.x), f.y);
}

void fragment() {
	vec3 v = normalize(local);
	vec2 p = vec2(v.x + 0.43 * v.z, v.y - 0.32 * v.z);
	vec2 drift = vec2(0.055, -0.215) * TIME;
	float a = noise2(p * 4.2 + drift);
	float b = noise2(p * 10.1 + drift * 2.0 + a * 2.8);
	float c = noise2(p * 22.0 + drift * 3.0 + vec2(a,b) * 4.3);
	float d = clamp(v.y*0.26 + 0.48*a + 0.33*b + 0.19*c, 0.0, 1.0);
	ALBEDO = mix(vec3(0.19,0.22,0.25), vec3(0.64,0.68,0.68), d);
}
