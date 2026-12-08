// Expanding ring on hit (hit effect "Shockwave").
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_add;

uniform vec4 color : source_color = vec4(0.0, 0.941, 1.0, 1.0);
instance uniform float age = 1.0;

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float ring = smoothstep(0.08, 0.0, abs(r - 0.85));
	float fade = clamp(1.0 - age, 0.0, 1.0);
	ALBEDO = color.rgb * ring * fade * fade * 1.4;
	ALPHA = 1.0;
}
