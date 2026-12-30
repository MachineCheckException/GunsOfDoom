// Vertex paint is linear in the glTF. Bake a broad sky and ground fill into
// the moving armour, in the same direction as the static daylight on the map.
uniform float impact = 0.0;
uniform float muzzle = 0.0;
uniform int team = -1;
varying vec3 pigment;
varying vec3 world_normal;
varying vec3 to_camera;

// The two suits have distinct vertex palettes. Match the linear 8-bit
// swatches from models/operators.py once per vertex, preserving the seals,
// webbing, steel hardware, lenses and illuminated edges.
vec3 team_paint(vec3 base) {
	ivec3 ink = ivec3(base * 255.0 + 0.5);
	if (team == 0) {
		if (ink == ivec3(103,15,5)) return vec3(1.0, 0.030, 0.045); // shell
		if (ink == ivec3(182,22,3)) return vec3(1.0, 0.114, 0.082); // trim
		if (ink == ivec3(33,20,22)) return vec3(0.75, 0.015, 0.032); // plates
		if (ink == ivec3(65,9,3)) return vec3(0.28, 0.008, 0.022);
		if (ink == ivec3(16,9,10)) return vec3(0.32, 0.016, 0.029); // jacket
		if (ink == ivec3(20,11,11)) return vec3(0.14, 0.019, 0.026);
	} else {
		if (ink == ivec3(169,190,182)) return vec3(1.0, 0.765, 0.043);
		if (ink == ivec3(1,101,105)) return vec3(1.0, 0.86, 0.145);
		if (ink == ivec3(22,36,48)) return vec3(0.93, 0.57, 0.010);
		if (ink == ivec3(2,29,38)) return vec3(0.33, 0.157, 0.007);
		if (ink == ivec3(7,16,24)) return vec3(0.53, 0.30, 0.015);
		if (ink == ivec3(5,12,18)) return vec3(0.16, 0.103, 0.025);
	}
	return base;
}

#ifdef PACKED_ARMOUR
uniform mat4 joints[9];
#endif

void vertex() {
#ifdef PACKED_ARMOUR
	// The independent gun and arms retain their original opaque paint.
	int joint = int(COLOR.a * 255.0 + 0.5);
	if (joint < 9) {
		mat4 pose = joints[joint];
		VERTEX = (pose * vec4(VERTEX, 1.0)).xyz;
		NORMAL = mat3(pose) * NORMAL;
	}
#endif
	pigment = team < 0 ? COLOR.rgb : team_paint(COLOR.rgb);
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	to_camera = CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 v = normalize(to_camera);
	vec3 key = normalize(vec3(0.72, 1.18, 0.50));
	vec3 sky = vec3(0.55, 0.66, 0.80) * (0.53 + 0.47 * n.y);
	float sun = max(dot(n, key), 0.0);
	float edge = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.5);
	float shine = pow(max(dot(n, normalize(key + v)), 0.0), 30.0);
	// Only the original light strips emit. Red and yellow paint still shades.
	float lit = smoothstep(0.77, 1.0, max(COLOR.g, COLOR.r)) * (1.0 - min(COLOR.g, COLOR.b));
	vec3 light = vec3(0.27, 0.25, 0.23) + sky + vec3(1.0, 0.88, 0.72) * sun;
	vec3 rgb = pigment * (light + lit * 0.66) + edge * vec3(0.062, 0.081, 0.088) + shine * 0.14;
	rgb += vec3(1.0, 0.51, 0.16) * muzzle * (0.028 + 0.24 * sun) * (0.34 + pigment.r);
	rgb = mix(rgb, vec3(1.0, 0.35, 0.15), impact * 0.56);
	float distance_m = length(to_camera);
	float haze = 1.0 - exp(-max(0.0, distance_m - 6.0) * 0.0038);
	if (team >= 0) {
		// At long range the importer's mesh LODs shed the smaller plates.
		// A subtle team-coloured fill keeps the silhouette readable in dust.
		vec3 fill = team == 0 ? vec3(0.15, 0.002, 0.006) : vec3(0.16, 0.10, 0.002);
		rgb += fill * smoothstep(9.0, 27.0, distance_m);
		haze *= 0.65;
	}
	rgb = mix(rgb, vec3(0.72, 0.63, 0.50), haze);
	ALBEDO = OUTPUT_IS_SRGB ? pow(max(rgb, vec3(0.0)), vec3(1.0 / 2.2)) : rgb;
}
