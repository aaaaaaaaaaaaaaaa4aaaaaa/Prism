// Neon octagonal prism tunnel: scrolling rings + longitudinal rails.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform vec4 rail_color : source_color = vec4(0.0, 0.941, 1.0, 1.0);   // Electric Cyan
uniform vec4 pulse_color : source_color = vec4(1.0, 0.165, 0.522, 1.0); // Hyper Magenta
uniform float scroll_speed = 1.4;
uniform float ring_count = 26.0;
uniform float pulse = 0.0;      // 0..1, driven by beats / bass
uniform float intensity = 0.55;

float line_mask(float phase, float width_px) {
	// Distance (in cycles) to the nearest integer, anti-aliased in screen space.
	float d = abs(fract(phase + 0.5) - 0.5);
	float w = fwidth(phase) * width_px + 1e-4;
	return 1.0 - smoothstep(0.0, w, d);
}

void fragment() {
	// UV.y runs along the tunnel (0 = far end, 1 = near end).
	float along = UV.y;
	float ring_phase = along * ring_count + TIME * scroll_speed;
	float ring = line_mask(ring_phase, 1.6);
	float rail = line_mask(UV.x * 8.0, 2.2);
	// Fade rings out in the far distance where they would alias into a moire.
	ring *= 1.0 - smoothstep(0.35, 0.9, fwidth(ring_phase) * 4.0);
	float depth_fade = smoothstep(0.0, 0.85, along);
	float near_fade = 1.0 - smoothstep(0.93, 1.0, along);
	vec3 base = rail_color.rgb * (rail * 0.8 + ring * 0.4);
	vec3 bass = pulse_color.rgb * ring * pulse * 1.2;
	vec3 col = (base + bass) * depth_fade * near_fade * intensity;
	ALBEDO = col;
	ALPHA = 1.0;
}
