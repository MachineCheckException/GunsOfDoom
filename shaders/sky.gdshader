shader_type sky;
uniform sampler2D panorama : source_color, filter_nearest, repeat_enable;

void sky() {
	float u = atan(EYEDIR.z, EYEDIR.x) / TAU;
	float v = (190.0 - asin(clamp(EYEDIR.y, -1.0, 1.0)) * 248.0) / 320.0;
	COLOR = texture(panorama, vec2(u, clamp(v, 0.005, 0.995))).rgb;
}
