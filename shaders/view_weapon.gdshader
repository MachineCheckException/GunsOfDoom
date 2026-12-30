shader_type spatial;
render_mode unshaded, fog_disabled, cull_back;

uniform float flare = 0.0;
uniform bool gloves = false;
uniform bool ember = false;
uniform int team = -1;
uniform bool ignition = false;
uniform vec4 finish_color = vec4(0.0);

void vertex() {
	// Repaint only the blue-grey metal of the player's own view weapon.
	// Keep brass, glass, illuminated sights and black sight edges intact.
	if (finish_color.a > 0.0 && COLOR.r >= 0.007 && COLOR.b < 0.28
			&& COLOR.b > COLOR.g && COLOR.g >= COLOR.r && COLOR.r >= 0.28 * COLOR.b) {
		COLOR.rgb = mix(COLOR.rgb, finish_color.rgb * min(1.0, COLOR.b * 4.2), 0.84);
	}
	// Compress only the viewmodel depth range. Keep perspective and
	// self-occlusion, including the fingers around the moving handguard.
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	clip.z = mix(clip.z, clip.w, 0.92);
	POSITION = clip;
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 enamel = team == 0 ? vec3(1.0, 0.040, 0.052) : vec3(1.0, 0.715, 0.027);
	// Glove guards, raised knuckle plates and their beveled edges only.
	if (gloves && team >= 0 && base.b > base.r && base.g < 0.74 && base.b > 0.105) {
		base = enamel * clamp(base.b * 3.2, 0.18, 0.92);
	}
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	vec3 key = normalize(vec3(-0.49, 0.82, 0.39));
	vec3 sky = vec3(0.30, 0.35, 0.42) + vec3(0.21, 0.27, 0.34) * max(0.0, n.y);
	float incidence = max(dot(n, key), 0.0);
	vec3 lit = base * (sky + vec3(0.81, 0.75, 0.62) * incidence);
	float spec = pow(max(dot(n, normalize(key + v)), 0.0), 22.0);
	float edge = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.0);
	float rim = max(dot(n, normalize(vec3(0.8, 0.38, -0.5))), 0.0);
	lit += (spec * vec3(0.22, 0.21, 0.19) + rim * edge * vec3(0.13, 0.14, 0.17))
			* (gloves ? 0.37 : 1.0);
	bool diode = base.g > 0.75 && base.r < 0.42 && base.b > 0.58;
	if (gloves && (diode || (COLOR.r > 0.91 && COLOR.g < 0.25))) {
		lit = ember ? vec3(1.0, 0.22, 0.029) : vec3(0.056, 0.91, 0.79);
		if (team >= 0) lit = enamel * 1.25;
	} else if (diode || COLOR.r > 0.96) {
		lit += base * 0.49;
	}
	lit += flare * vec3(0.88, 0.37, 0.093) * (base * 0.61 + 0.18)
			* max(0.0, dot(n, normalize(vec3(-0.29, 0.63, -0.72))));
	if (ignition) {
		lit = base * 1.65;
	}
	ALBEDO = OUTPUT_IS_SRGB ? pow(max(lit, vec3(0.0)), vec3(1.0 / 2.2)) : lit;
}
