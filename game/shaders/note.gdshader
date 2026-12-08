// Note skins (additive neon): 0 Neon Square, 1 Solid, 2 Thin Frame, 3 Gradient, 4 Directional,
// 5 Circle, 6 Hexagon, 7 Diamond, 8 Orb, 9 Brackets.
// Custom image notes use note_image.gdshader instead.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform vec4 note_color : source_color = vec4(1.0, 0.165, 0.522, 1.0);
uniform vec4 note_color2 : source_color = vec4(0.647, 0.294, 1.0, 1.0);
uniform int style = 0;
instance uniform float fade = 1.0;
instance uniform float flash = 0.0;
instance uniform vec2 dir = vec2(0.0);

float rbox(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV - 0.5;
	p.y = -p.y;
	float d = rbox(p, vec2(0.43), 0.12);
	vec3 c = note_color.rgb;
	vec3 col = vec3(0.0);
	if (style == 5) {          // Circle
		d = length(p) - 0.42;
	} else if (style == 6) {   // Hexagon
		vec2 q = abs(p);
		d = max(dot(q, normalize(vec2(1.0, 1.7320508))), q.x) - 0.42;
	} else if (style == 7) {   // Diamond (rotated square)
		d = (abs(p.x) + abs(p.y)) * 0.7071068 - 0.31;
	}
	if (style == 1) {          // Solid: thick bright rim (Allo-like)
		float rim = smoothstep(0.02, 0.0, abs(d + 0.06) - 0.05);
		col = mix(c, vec3(1.0), 0.55) * rim * 1.1 + c * exp(-max(d, 0.0) * 40.0) * 0.2;
	} else if (style == 2) {   // Thin frame
		float edge = smoothstep(0.018, 0.0, abs(d + 0.02));
		col = c * edge * 1.2;
	} else if (style == 8) {   // Orb: soft filled glow, bright core
		float r = length(p);
		col = c * (smoothstep(0.42, 0.18, r) * 0.55 + exp(-r * 9.0) * 0.9) + vec3(1.0) * smoothstep(0.12, 0.0, r) * 0.5;
		d = r - 0.42;
	} else if (style == 9) {   // Brackets: only the four corners of the frame
		float edge = smoothstep(0.03, 0.0, abs(d + 0.03));
		float corner = step(0.2, abs(p.x)) * step(0.2, abs(p.y));
		col = mix(c, vec3(1.0), 0.25) * edge * corner * 1.4 + c * exp(-max(d, 0.0) * 30.0) * 0.12;
	} else if (style == 3) {   // Gradient rim (top colour -> bottom colour)
		float rim = smoothstep(0.03, 0.0, abs(d + 0.045) - 0.03);
		vec3 g = mix(note_color2.rgb, c, smoothstep(-0.45, 0.45, p.y));
		col = mix(g, vec3(1.0), rim * 0.25) * rim * 1.2 + g * exp(-max(d, 0.0) * 30.0) * 0.25;
	} else {                   // Neon (0) and Directional (4)
		float edge = smoothstep(0.035, 0.0, abs(d + 0.03));
		float halo = exp(-max(d, 0.0) * 30.0) * 0.35;
		float fill = (d < 0.0) ? 0.16 : 0.0;
		col = c * (edge * 1.15 + halo + fill);
		if (style == 4 && length(dir) > 0.01) {
			// Chevron pointing toward the next note.
			vec2 nd = normalize(dir);
			vec2 q = vec2(dot(p, nd), dot(p, vec2(-nd.y, nd.x)));
			float chev = abs(q.x - 0.05 + abs(q.y) * 0.9);
			float arrow = smoothstep(0.03, 0.0, chev) * step(abs(q.y), 0.2);
			col += mix(c, vec3(1.0), 0.6) * arrow;
		}
	}
	col += vec3(1.0, 0.6, 0.8) * flash * smoothstep(0.035, 0.0, abs(d + 0.03)) * 0.35;
	ALBEDO = col * fade;
	ALPHA = 1.0;
}
