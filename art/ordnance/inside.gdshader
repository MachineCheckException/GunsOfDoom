shader_type canvas_item;
render_mode unshaded;

// The camera is inside a fully opaque volume. No scene colour sample
// leaks enemy silhouettes, even if a player is standing at arm's length.
float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec4 u = vec4(i.x,i.x+1.0,i.x,i.x+1.0);
	vec4 v = vec4(i.y,i.y,i.y+1.0,i.y+1.0);
	vec4 h = fract(sin(u*15.37 + v*29.31) * 8735.371);
	return mix(mix(h.x,h.y,f.x), mix(h.z,h.w,f.x), f.y);
}
void fragment() {
	vec2 p = (UV-.5) * vec2(SCREEN_PIXEL_SIZE.y/SCREEN_PIXEL_SIZE.x,1.0);
	vec2 drift = TIME * vec2(.036,.16);
	float a = noise2(p*3.1+drift);
	float b = noise2(p*6.4+drift*2.+a*1.62);
	float c = noise2(p*11.2+drift*2.7+vec2(a,b)*2.);
	float brightness = clamp(.48*a+.32*b+.2*c - p.y*.23, 0.,1.);
	COLOR = vec4(mix(vec3(.32,.355,.39),vec3(.59,.62,.635),brightness),1.0);
}
