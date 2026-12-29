shader_type canvas_item;
render_mode unshaded;
uniform sampler2D frame : hint_screen_texture, filter_nearest;
uniform sampler2D lut : filter_nearest, repeat_disable;

void fragment() {
	vec3 c = textureLod(frame, SCREEN_UV, 0.0).rgb;
	float check = mod(floor(FRAGCOORD.x) + floor(FRAGCOORD.y), 2.0);
	vec3 rgb = floor(clamp(c * 255.0 + check * 8.0 - 4.0, 0.0, 255.0) / 8.0);
	vec2 at = vec2(rgb.r * 32.0 + rgb.b, rgb.g);
	COLOR = vec4(texture(lut, (at + 0.5) / vec2(1024.0, 32.0)).rgb, 1.0);
}
