// Cursor skins: 0 Prism Orb, 1 Soft Glow, 2 Crisp Dot (@2x), 3 Star. Custom images use cursor_image.gdshader.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_add;

uniform vec4 core_color : source_color = vec4(1.0, 0.902, 0.0, 1.0);
uniform vec4 rim_color : source_color = vec4(0.0, 0.941, 1.0, 1.0);
uniform int style = 0;

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	vec3 col = vec3(0.0);
	if (style == 1) {          // soft white glow
		float core = smoothstep(0.32, 0.18, r);
		col = mix(core_color.rgb, vec3(1.0), 0.7) * core + core_color.rgb * exp(-r * 3.2) * 0.9;
	} else if (style == 2) {   // crisp dot + thin ring
		float dot_ = smoothstep(0.30, 0.26, r);
		float ring = smoothstep(0.05, 0.0, abs(r - 0.62)) * 0.8;
		col = mix(core_color.rgb, vec3(1.0), 0.5) * dot_ * 1.3 + rim_color.rgb * ring;
	} else if (style == 3) {   // five-point star
		float a = atan(p.y, p.x) + 1.5708;
		float k = 0.5 + 0.5 * cos(a * 5.0);
		float radius = mix(0.28, 0.66, pow(k, 3.0));
		float star = smoothstep(0.04, 0.0, r - radius);
		col = core_color.rgb * star * 1.3 + rim_color.rgb * exp(-r * 3.5) * 0.35;
	} else {                   // prism orb
		float core = smoothstep(0.42, 0.3, r);
		float rim = smoothstep(0.12, 0.0, abs(r - 0.52));
		float glow = exp(-r * 4.0) * 0.6;
		col = core_color.rgb * (core * 1.4 + glow) + rim_color.rgb * rim * 0.9;
	}
	ALBEDO = col * (1.0 - smoothstep(0.9, 1.0, r));
	ALPHA = 1.0;
}
