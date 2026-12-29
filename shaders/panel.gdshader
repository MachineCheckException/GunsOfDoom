shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, specular_disabled, fog_disabled;

uniform sampler2D paint : source_color, filter_nearest, repeat_enable;
uniform bool water = false;
uniform bool core = false;
uniform bool online = false;
uniform float time_s = 0.0;
uniform float gate_top = 100.0;
varying vec3 world_pos;
varying vec3 lighting;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Vertex channels encode sector light, exposure to daylight and wall orientation.
	lighting = COLOR.rgb;
}

void fragment() {
	if (world_pos.y > gate_top) {
		discard;
	}
	vec2 uv = UV;
	// BoxMesh uses a 3 by 2 UV atlas. Each face carries a complete door panel.
	if (gate_top < 90.0) { uv *= vec2(3.0, 2.0); }
	if (water) {
		uv += floor(vec2(time_s * 8.0, sin(time_s * 2.7 + world_pos.x * 5.0) * 2.8)) / 64.0;
	}
	vec4 tex = texture(paint, uv);
	vec3 base = tex.rgb;
	float d = max(0.0, -VERTEX.z);
	float brightness = (gate_top < 90.0 ? 0.79 : lighting.x) + 0.15 / (1.0 + d * 0.32) - d * 0.012;
	if (lighting.y > 0.5 && gate_top > 90.0) {
		float band = fract((world_pos.x + world_pos.z * 0.44) * 0.2);
		if (band < 0.105 || (band > 0.14 && band < 0.16)) {
			brightness -= 0.205;
		} else if (!water) {
			base = mix(base, vec3(1.0, 0.66, 0.375), 0.104);
		}
	}
	if (lighting.z > 0.5) {
		brightness -= max(0.0, max(0.11 - fract(uv.y), fract(uv.y) - 0.81));
	}
	// The paint's alpha channel masks luminous pixels. The surface stays opaque.
	vec3 result = base * clamp(brightness, 0.21, 1.0);
	if (tex.a < 0.75) {
		result = core && online ? vec3(0.44, 1.0, 0.81) : base;
	}
	EMISSION = mix(result, vec3(0.267, 0.208, 0.29), min(0.72, d * 0.016));
	ALBEDO = base;
}

void light() {
	// Local lights add on top of the deliberately flat painted lighting.
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION * (0.12 + 0.18 * abs(dot(NORMAL, LIGHT)));
}
