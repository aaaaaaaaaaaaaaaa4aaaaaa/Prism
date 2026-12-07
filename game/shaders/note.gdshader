// Hyper Magenta rounded-square note with glowing edge.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform vec4 note_color : source_color = vec4(1.0, 0.165, 0.522, 1.0);
instance uniform float fade = 1.0;
instance uniform float flash = 0.0;

float rbox(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV - 0.5;
	float d = rbox(p, vec2(0.43), 0.12);
	float edge = smoothstep(0.035, 0.0, abs(d + 0.03));
	float halo = exp(-max(d, 0.0) * 30.0) * 0.35;
	float fill = (d < 0.0) ? 0.16 : 0.0;
	vec3 col = note_color.rgb * (edge * 1.15 + halo + fill) + vec3(1.0, 0.6, 0.8) * flash * edge * 0.35;
	ALBEDO = col * fade;
	ALPHA = 1.0;
}
