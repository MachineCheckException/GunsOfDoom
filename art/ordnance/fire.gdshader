shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;

varying vec3 local;
void vertex() {
	local = VERTEX;
	if (UV.y >= 0.0) {
		float t = TIME*8.0 + COLOR.r * 17.0;
		VERTEX.x += UV.y * (0.08*sin(t) + 0.055*sin(t*2.7));
		VERTEX.z += UV.y * (0.045*cos(t*0.7));
		VERTEX.y += UV.y * (0.10*sin(t*1.12) + 0.058*cos(t*1.58));
	}
}
float hash2(vec2 uv) {
	return fract(sin(dot(uv,vec2(12.81,31.12))) * 13415.471);
}
float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.0 - 2.0*f);
	return mix(mix(hash2(i),hash2(i + vec2(1.0,0.0)),f.x),
	           mix(hash2(i+vec2(0.0,1.0)),hash2(i+vec2(1.0,1.0)),f.x),f.y);
}
void fragment() {
	float t = TIME * 9.0;
	if (UV.y < 0.0) {
		float crackle = noise2(local.xz * 4.7 + 0.13*sin(t*.71));
		float grain = noise2(local.xz * 18.0 + crackle);
		float glow = smoothstep(.18,.84, crackle*.63 + grain*.37);
		ALBEDO = mix(vec3(.24,.056,.03), vec3(.99,.52,.06),glow);
		ALPHA = (.54 + .43*grain) * (1.0 - smoothstep(.73,1.05,-UV.y-.11*crackle));
	} else {
		t += COLOR.r * 20.0;
		float f = noise2(vec2(UV.x*4.6, UV.y*3.1 - t*.41));
		float u = UV.x - .5 + sin(t + UV.y * 5.0) * .13 * UV.y;
		float d = abs(u) * 2.0 + UV.y*(.87+.28*sin(t*.72)) + (.6-f)*.70;
		float base = 1.0 - smoothstep(.27, 1.0, d);
		float root = smoothstep(.01, .18, UV.y + (f-.5)*.10);
		float tip = 1.0 - smoothstep(.63,1.0,UV.y);
		float soft = min(1.0, 10.0 * min(UV.x,1.0-UV.x));
		ALBEDO = mix(vec3(1.,.22,.02),vec3(1.,.93,.36),base*base);
		ALPHA = clamp((base+0.18)*1.3,0.,1.) * (1.0-smoothstep(.72,1.1,d)) * tip * soft * root * .84;
	}
}
