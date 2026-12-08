// Long (hold) note body: a glowing rectangular beam stretching down the tunnel.
// The mesh is a unit-length box scaled along Z; corner rails glow, walls are faint.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform vec4 note_color : source_color = vec4(1.0, 0.165, 0.522, 1.0);
instance uniform float fade = 1.0;
instance uniform float active = 0.0;
varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	vec2 a = abs(lp.xy) / 0.43;
	float rail = smoothstep(0.82, 1.0, min(a.x, a.y));
	float cap = (abs(lp.z) > 0.49) ? smoothstep(0.8, 1.0, max(a.x, a.y)) : 0.0;
	float along = clamp(lp.z + 0.5, 0.0, 1.0);          // 0 = tail (far), 1 = head
	float body = rail * 0.75 + 0.045 + cap * 0.5;
	vec3 col = note_color.rgb * body * mix(0.35, 1.0, along);
	col *= 1.0 + active * 0.35;
	col += vec3(1.0) * active * rail * 0.08;
	ALBEDO = col * fade;
	ALPHA = 1.0;
}
