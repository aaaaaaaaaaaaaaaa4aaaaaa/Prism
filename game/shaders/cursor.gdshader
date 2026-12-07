// Solar Gold cursor core with a cyan rim.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_add;

uniform vec4 core_color : source_color = vec4(1.0, 0.902, 0.0, 1.0);
uniform vec4 rim_color : source_color = vec4(0.0, 0.941, 1.0, 1.0);

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float core = smoothstep(0.42, 0.3, r);
	float rim = smoothstep(0.12, 0.0, abs(r - 0.52));
	float glow = exp(-r * 4.0) * 0.6;
	vec3 col = core_color.rgb * (core * 1.4 + glow) + rim_color.rgb * rim * 0.9;
	ALBEDO = col * (1.0 - smoothstep(0.9, 1.0, r));
	ALPHA = 1.0;
}
