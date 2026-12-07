// The glowing 3x3 hit plane at Z = 0.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform vec4 line_color : source_color = vec4(0.0, 0.941, 1.0, 1.0);
uniform vec2 cursor = vec2(0.0);      // cursor in grid units (-1.5 .. 1.5)
uniform float hit_flash = 0.0;        // 0..1 after a hit
uniform float miss_flash = 0.0;       // 0..1 after a miss
uniform vec4 miss_color : source_color = vec4(1.0, 0.2, 0.294, 1.0);
uniform float extent = 1.6;           // half size of the quad in grid units
uniform int style = 1;                // 0 none, 1 corner brackets, 2 border, 3 full 3x3 grid

void fragment() {
	vec2 p = (UV - 0.5) * 2.0 * extent;   // grid units
	p.y = -p.y;
	vec2 cell = p + 1.5;                  // 0..3 inside the grid
	float inside = step(0.0, cell.x) * step(cell.x, 3.0) * step(0.0, cell.y) * step(cell.y, 3.0);
	vec2 ob = abs(p) - 1.5;
	float border_d = abs(max(ob.x, ob.y));
	float border = smoothstep(0.035, 0.0, border_d) * step(max(ob.x, ob.y), 0.05);
	float lines = 0.0;
	if (style == 3) {
		vec2 f = abs(fract(cell) - 0.5);
		lines = smoothstep(0.455, 0.5, max(f.x, f.y)) * inside * 0.55;
	}
	float frame = 0.0;
	if (style == 1) {
		// Corner brackets only: keep the border near the four corners.
		vec2 a = abs(p);
		float near_corner = step(1.5 - 0.42, a.x) * step(1.5 - 0.42, a.y);
		frame = border * near_corner;
	} else if (style >= 2) {
		frame = border;
	}
	vec3 col = line_color.rgb * (frame * 0.85 + lines);
	// Soft cue under the cursor (subtle, all styles).
	col += line_color.rgb * exp(-length(p - cursor) * 2.6) * 0.035 * inside;
	col += line_color.rgb * hit_flash * (frame * 0.7 + border * 0.25);
	col = mix(col, miss_color.rgb * (border * 0.6 + frame), miss_flash * 0.7);
	ALBEDO = col;
	ALPHA = 1.0;
}
