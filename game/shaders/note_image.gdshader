// Custom image note skin (alpha blended so dark outlines stay visible).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
instance uniform float fade = 1.0;
instance uniform float flash = 0.0;
instance uniform vec2 dir = vec2(0.0);

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = mix(t.rgb * tint.rgb, vec3(1.0), flash * 0.4);
	ALPHA = t.a * fade;
}
