shader_type spatial;
render_mode ambient_light_disabled, specular_disabled, fog_disabled;

uniform sampler2D diffuse_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D light_field : filter_linear, repeat_disable;
uniform bool lamp = false;
varying float sun_cos;

void vertex() {
	sun_cos = max(0.0, dot(MODEL_NORMAL_MATRIX * NORMAL, normalize(vec3(0.72, 1.18, 0.50))));
}

void fragment() {
	vec3 paint = texture(diffuse_map, UV).rgb;
	// Atlas channels are local openness, skylight and visibility of the sun.
	vec3 field = texture(light_field, UV2).rgb;
	vec3 ambient = vec3(0.33, 0.33, 0.36) + vec3(0.19, 0.18, 0.13) * field.r
		+ vec3(0.31, 0.37, 0.47) * field.g;
	vec3 direct = vec3(0.53, 0.45, 0.33) * sun_cos * field.b;
	vec3 shaded = paint * (ambient + direct) * (0.66 + 0.34 * field.r);
	if (lamp) {
		shaded = vec3(1.0, 0.89, 0.58);
	}
	float haze = 1.0 - exp(-max(0.0, length(VERTEX) - 5.0) * 0.0058);
	EMISSION = mix(shaded, vec3(0.88, 0.78, 0.68), haze);
	ALBEDO = paint;
}

void light() {
	// Only the muzzle flash and the corridor fixtures need dynamic lighting.
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.08 + 0.17 * max(dot(NORMAL, LIGHT), 0.0));
}
