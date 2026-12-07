// Ribbon trail behind the cursor: Solar Gold at the head fading into Electric Cyan.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_add;

uniform vec4 head_color : source_color = vec4(1.0, 0.902, 0.0, 1.0);
uniform vec4 tail_color : source_color = vec4(0.0, 0.941, 1.0, 1.0);

void fragment() {
	float age = UV.x;                         // 0 = head, 1 = tail
	float across = abs(UV.y - 0.5) * 2.0;     // 0 = centre line
	float soft = 1.0 - smoothstep(0.2, 1.0, across);
	float fade = pow(1.0 - age, 1.6);
	vec3 col = mix(head_color.rgb, tail_color.rgb, smoothstep(0.0, 0.7, age));
	ALBEDO = col * soft * fade * 0.9;
	ALPHA = 1.0;
}
