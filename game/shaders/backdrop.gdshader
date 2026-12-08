// Stackable background layers drawn behind the 3D tunnel (Environment BG_CANVAS):
// Chevron BG, light Rays, procedural Nebula and an imported Image with RGB/opacity tint.
shader_type canvas_item;

uniform vec4 void_color : source_color = vec4(0.035, 0.039, 0.059, 1.0);
uniform vec4 cyan : source_color = vec4(0.0, 0.941, 1.0, 1.0);
uniform vec4 magenta : source_color = vec4(1.0, 0.165, 0.522, 1.0);
uniform vec4 gold : source_color = vec4(1.0, 0.902, 0.0, 1.0);
uniform float chevron = 0.0;
uniform float rays = 0.0;
uniform float nebula = 0.0;
uniform float stars = 0.0;
uniform float aurora = 0.0;
uniform float hexgrid = 0.0;
uniform float image_on = 0.0;
uniform sampler2D image_tex : source_color, filter_linear;
uniform vec2 image_size = vec2(1.0);
uniform vec4 tint = vec4(1.0, 1.0, 1.0, 0.6);
uniform float pulse = 0.0;
uniform float brightness = 1.0;   // 1 - background dim, for image / cover layers
uniform float speed = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	float aspect = res.x / res.y;
	vec2 uv = UV;
	vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
	float t = TIME * speed;
	vec3 col = void_color.rgb;

	if (image_on > 0.5) {
		// cover-fit the image
		float ia = image_size.x / max(image_size.y, 1.0);
		vec2 iuv = uv - 0.5;
		if (aspect > ia) { iuv.y *= ia / aspect; } else { iuv.x *= aspect / ia; }
		vec3 img = texture(image_tex, iuv + 0.5).rgb * tint.rgb * brightness;
		col = mix(col, img, tint.a);
	}
	if (nebula > 0.5) {
		float n = fbm(p * 2.2 + vec2(t * 0.03, -t * 0.02));
		float n2 = fbm(p * 4.0 - vec2(t * 0.02, 0.0) + n);
		vec3 neb = mix(vec3(0.16, 0.05, 0.35), magenta.rgb * 0.5, n2) * smoothstep(0.35, 0.9, n);
		neb += cyan.rgb * pow(n2, 4.0) * 0.35;
		float sparkle = step(0.996, hash(floor(uv * res / 2.0))) * 0.8;
		col += neb * 0.75 + vec3(sparkle);
	}
	if (stars > 0.5) {
		// Starfield warp: points rushing outward from the centre, stretching as they speed up.
		float a = atan(p.y, p.x) / 6.2831853 + 0.5;
		float r = length(p);
		float lanes = 90.0;
		float lane = floor(a * lanes);
		float h = hash(vec2(lane, 3.7));
		float z = fract(h * 7.0 + t * (0.12 + h * 0.25));
		float rr = 0.04 + z * z * 1.3;
		float lane_pos = abs(fract(a * lanes) - 0.5);
		float star = smoothstep(0.02 + z * 0.08, 0.0, abs(r - rr)) * smoothstep(0.25, 0.0, lane_pos) * step(0.55, h);
		col += mix(cyan.rgb, vec3(1.0), 0.65) * star * z * 1.4;
	}
	if (aurora > 0.5) {
		float band = 0.0;
		for (int i = 0; i < 3; i++) {
			float fi = float(i);
			float y = 0.18 + 0.12 * fi + 0.07 * sin(p.x * (2.0 + fi) + t * (0.3 + 0.1 * fi)) + 0.03 * sin(p.x * 7.0 - t);
			band += exp(-pow((p.y + y) * 9.0, 2.0)) * (0.6 - 0.15 * fi);
		}
		vec3 ac = mix(vec3(0.15, 1.0, 0.6), magenta.rgb, 0.5 + 0.5 * sin(p.x * 1.5 + t * 0.2));
		col += ac * band * 0.35 * (0.8 + pulse * 0.3);
	}
	if (hexgrid > 0.5) {
		vec2 q = p * 9.0;
		q.y += t * 0.25;
		vec2 r2 = vec2(1.0, 1.7320508);
		vec2 h2 = r2 * 0.5;
		vec2 ga = mod(q, r2) - h2;
		vec2 gb = mod(q - h2, r2) - h2;
		vec2 g = dot(ga, ga) < dot(gb, gb) ? ga : gb;
		vec2 ag = abs(g);
		float hexd = max(dot(ag, normalize(vec2(1.0, 1.7320508))), ag.x);
		float edge = smoothstep(0.03, 0.0, abs(hexd - 0.46));
		col += cyan.rgb * edge * 0.12 * (0.6 + 0.4 * smoothstep(1.0, 0.2, length(p)));
	}
	if (chevron > 0.5) {
		vec2 q = p * 7.0;
		float v = q.y + abs(fract(q.x) - 0.5) * 1.6 - t * 0.7;
		float band = smoothstep(0.42, 0.5, fract(v)) - smoothstep(0.92, 1.0, fract(v));
		col = mix(col, mix(vec3(0.22, 0.03, 0.12), magenta.rgb * 0.35, band), 0.75);
	}
	if (rays > 0.5) {
		float a = atan(p.y, p.x);
		float r = length(p);
		float beam = pow(0.5 + 0.5 * sin(a * 14.0 + t * 0.35), 10.0);
		beam += pow(0.5 + 0.5 * sin(a * 9.0 - t * 0.22 + 1.3), 14.0) * 0.6;
		col += mix(cyan.rgb, gold.rgb, 0.35) * beam * (0.22 + pulse * 0.2) * smoothstep(1.2, 0.05, r);
	}
	// gentle vignette keeps the grid readable
	col *= 1.0 - smoothstep(0.45, 1.25, length(p)) * 0.55;
	COLOR = vec4(col, 1.0);
}
