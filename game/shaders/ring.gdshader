// Circular progress ring (combo ring / tier ring) for Controls.
shader_type canvas_item;

uniform vec4 ring_color : source_color = vec4(0.0, 0.941, 1.0, 1.0);
uniform vec4 track_color : source_color = vec4(0.541, 0.58, 0.69, 0.2);
uniform float value = 0.5;
uniform float thickness = 0.12;

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	float band = smoothstep(1.0 - thickness - 0.03, 1.0 - thickness, r) * (1.0 - smoothstep(0.97, 1.0, r));
	float a = fract(atan(p.x, -p.y) / 6.2831853 + 1.0);
	vec4 c = a <= value ? ring_color : track_color;
	COLOR = vec4(c.rgb, c.a * band);
}
