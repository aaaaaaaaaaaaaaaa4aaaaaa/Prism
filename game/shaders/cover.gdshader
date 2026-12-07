// Procedural song cover: diagonal gradient, chevrons and a glowing prism outline.
shader_type canvas_item;

uniform vec4 color_a : source_color = vec4(0.0, 0.941, 1.0, 1.0);
uniform vec4 color_b : source_color = vec4(1.0, 0.165, 0.522, 1.0);
uniform float seed = 0.0;
uniform float corner = 0.14;

float sd_tri(vec2 p, float r) {
	float k = 1.7320508;
	p.x = abs(p.x) - r;
	p.y = p.y + r / k;
	if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) / 2.0;
	p.x -= clamp(p.x, -2.0 * r, 0.0);
	return -length(p) * sign(p.y);
}

void fragment() {
	vec2 uv = UV;
	vec2 q = abs(uv - 0.5) - (0.5 - corner);
	float rounded = length(max(q, 0.0)) - corner;
	if (rounded > 0.0) discard;
	float g = clamp(uv.x * 0.6 + uv.y * 0.6 + sin(seed) * 0.15, 0.0, 1.0);
	vec3 col = mix(color_a.rgb * 0.55, color_b.rgb * 0.45, g) * 0.75 + vec3(0.03, 0.035, 0.06);
	float v = (uv.y + abs(fract(uv.x * 3.0 + seed) - 0.5) * 0.5) * 6.0 + seed;
	col += vec3(0.04) * step(0.5, fract(v));
	vec2 p = (uv - vec2(0.5, 0.54)) * vec2(1.0, -1.0);
	float d = sd_tri(p, 0.2);
	col += mix(color_a.rgb, vec3(1.0), 0.3) * smoothstep(0.02, 0.0, abs(d)) * 0.9;
	col += color_b.rgb * exp(-abs(d) * 18.0) * 0.25;
	COLOR = vec4(col, 1.0);
}
