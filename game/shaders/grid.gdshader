// The glowing 3x3 hit plane at Z = 0.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform vec4 line_color : source_color = vec4(0.0, 0.941, 1.0, 1.0);
uniform vec2 cursor = vec2(0.0);      // cursor in grid units (-1.5 .. 1.5)
uniform float hit_flash = 0.0;        // 0..1 after a hit
uniform float miss_flash = 0.0;       // 0..1 after a miss
uniform vec4 miss_color : source_color = vec4(1.0, 0.2, 0.294, 1.0);
uniform float extent = 1.6;           // half size of the quad in grid units

void fragment() {
	vec2 p = (UV - 0.5) * 2.0 * extent;   // grid units
	p.y = -p.y;
	vec2 cell = p + 1.5;                  // 0..3 inside the grid
	float inside = step(0.0, cell.x) * step(cell.x, 3.0) * step(0.0, cell.y) * step(cell.y, 3.0);
	vec2 f = abs(fract(cell) - 0.5);
	float line_w = 0.018;
	float edge = max(f.x, f.y);
	float lines = smoothstep(0.5 - line_w * 2.5, 0.5, edge) * inside;
	// Outer border slightly thicker
	vec2 ob = abs(p) - 1.5;
	float border = smoothstep(0.05, 0.0, abs(max(ob.x, ob.y)));
	// Soft cell highlight under the cursor
	vec2 cur_cell = floor(cursor + 1.5);
	float hover = 0.0;
	if (all(equal(floor(cell), cur_cell))) { hover = inside; }
	float glow = exp(-length(p - cursor) * 2.6) * 0.07;
	vec3 col = line_color.rgb * (lines * 0.55 + border * 0.9 + hover * 0.05 + glow + inside * 0.01);
	col += line_color.rgb * hit_flash * (border * 0.8 + inside * 0.05);
	col = mix(col, miss_color.rgb * (border + lines), miss_flash * 0.8);
	ALBEDO = col;
	ALPHA = 1.0;
}
