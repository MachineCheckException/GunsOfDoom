shader_type canvas_item;
render_mode unshaded;

// The profile icon is already lit. Carry the swatch separately so the
// orange switch, white casing and glowing sight retain their stock colour.
varying vec3 swatch;

void vertex() {
	swatch = COLOR.rgb;
}

void fragment() {
	vec4 icon = texture(TEXTURE, UV);
	if (swatch.g < 0.99 && icon.b > icon.r && icon.g >= icon.r
			&& icon.r > icon.b * 0.30 && icon.g < 0.87) {
		icon.rgb = mix(icon.rgb, swatch * min(1.0, icon.b * 1.22), 0.89);
	}
	COLOR = icon;
}
