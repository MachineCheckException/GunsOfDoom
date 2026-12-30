shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;

// A soft, translucent fringe outside the solid volume, never a change
// to the sight-blocking radius. Animate billboards in view space.
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX,1.)).xyz;
	float phase = COLOR.r*31.4 + TIME * .9;
	at.z += .36 + .34*COLOR.g;
	at.xy += (UV-.5)*(1.26+COLOR.g+.17*sin(phase));
	at.y += .12*sin(phase+1.57);
	at.x += .13*cos(phase);
	POSITION = PROJECTION_MATRIX*vec4(at,1.);
}
void fragment() {
	vec2 p = (UV-.5)*2.;
	float curl = sin((p.x+p.y)*8. + TIME*.8 + COLOR.r*8.) * cos(p.y*6. - TIME*.67);
	float d = dot(p,p) + curl*.085;
	ALBEDO = mix(vec3(.31,.345,.38),vec3(.62,.67,.67),COLOR.b+.085*curl);
	ALPHA = .78*(1.-smoothstep(.06,.95,d));
}
