// Animated obsidian backdrop with a faint receding 3x3 tunnel for menus.
shader_type canvas_item;

uniform vec4 void_color : source_color = vec4(0.035, 0.039, 0.059, 1.0);
uniform vec4 cyan : source_color = vec4(0.0, 0.941, 1.0, 1.0);
uniform vec4 magenta : source_color = vec4(1.0, 0.165, 0.522, 1.0);

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 p = (FRAGCOORD.xy - 0.5 * res) / res.y;
	p.x -= 0.18;
	float m = max(abs(p.x), abs(p.y));
	float depth = 0.08 / max(m, 0.001);
	float rings = smoothstep(0.08, 0.0, abs(fract(depth - TIME * 0.35) - 0.5) - 0.42);
	float diag = smoothstep(0.004, 0.0, abs(abs(p.x) - abs(p.y)));
	float fade = smoothstep(0.02, 0.6, m);
	vec3 col = void_color.rgb;
	col += cyan.rgb * rings * 0.07 * fade;
	col += cyan.rgb * diag * 0.08 * fade;
	col += magenta.rgb * exp(-m * 9.0) * 0.18;
	COLOR = vec4(col, 1.0);
}
