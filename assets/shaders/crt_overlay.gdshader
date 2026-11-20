shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;

group_uniforms Master;
uniform float speed : hint_range(0.1, 5.0) = 2.0;
uniform float intensity : hint_range(0.0, 2.0) = 1.0;

group_uniforms Shape;
uniform float curvature : hint_range(0.0, 0.5) = 0.12;
uniform float vignette : hint_range(0.0, 1.0) = 0.45;

group_uniforms Glass;
uniform float bulge : hint_range(0.0, 3.0) = 1.2;
uniform float bulge_shade : hint_range(0.0, 1.0) = 0.5;
uniform float glare_strength : hint_range(0.0, 1.0) = 0.2;
uniform float glare_sharpness : hint_range(4.0, 128.0) = 40.0;
uniform vec3 light_dir = vec3(-0.35, -0.45, 0.8);

group_uniforms Color;
uniform float chroma : hint_range(0.0, 0.02) = 0.004;
uniform float bleed : hint_range(0.0, 0.01) = 0.003;
uniform float brightness : hint_range(0.5, 2.0) = 1.1;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform vec3 tint : source_color = vec3(0.92, 1.0, 0.95);

group_uniforms Scanlines;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.25;
uniform float scanline_density : hint_range(100.0, 1080.0) = 540.0;
uniform float scanline_crawl : hint_range(0.0, 10.0) = 1.5;
uniform float mask_strength : hint_range(0.0, 1.0) = 0.12;

group_uniforms Noise;
uniform float noise_strength : hint_range(0.0, 0.5) = 0.12;
uniform float noise_fps : hint_range(1.0, 60.0) = 30.0;
uniform float streak_chance : hint_range(0.0, 0.2) = 0.02;
uniform float streak_strength : hint_range(0.0, 1.0) = 0.5;
uniform float flicker : hint_range(0.0, 0.3) = 0.06;
uniform float hum : hint_range(0.0, 0.3) = 0.06;

group_uniforms Glitch;
uniform float glitch_strength : hint_range(0.0, 0.2) = 0.05;
uniform float glitch_chance : hint_range(0.0, 1.0) = 0.08;
uniform float glitch_blocks : hint_range(4.0, 80.0) = 30.0;
uniform float glitch_fps : hint_range(1.0, 40.0) = 18.0;
uniform float wobble : hint_range(0.0, 0.01) = 0.0025;
uniform float roll_speed : hint_range(0.0, 1.0) = 0.25;
uniform float roll_strength : hint_range(0.0, 0.1) = 0.02;

group_uniforms Burst;
uniform float burst_rate : hint_range(0.1, 5.0) = 1.2;
uniform float burst_chance : hint_range(0.0, 1.0) = 0.25;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;

	// Barrel curvature
	vec2 cc = uv - 0.5;
	uv = 0.5 + cc * (1.0 + dot(cc, cc) * curvature * 2.0);
	vec2 uv_screen = uv; // undistorted by glitch, used for the edge mask

	float t = TIME * speed;
	float gt = floor(t * glitch_fps);
	float nt = floor(t * noise_fps);

	// Random burst events: everything gets nastier for a moment
	float bt = floor(t * burst_rate);
	float bi = step(1.0 - burst_chance, hash11(bt + 7.0)) * (0.5 + 0.5 * hash11(bt + 13.0)) * intensity;

	// Vertical jitter / hold loss
	uv.y += (hash11(gt + 3.0) - 0.5) * 0.03 * bi;

	// Fast wobble
	uv.x += (sin(uv.y * 35.0 + t * 6.0) + 0.5 * sin(uv.y * 90.0 - t * 11.0)) * wobble * intensity;

	// VHS tracking bar (rolls up the screen, tears rows inside it)
	float roll = fract(uv.y - t * roll_speed);
	float bar = smoothstep(0.0, 0.05, roll) * (1.0 - smoothstep(0.05, 0.18, roll));
	float row = floor(uv.y * 240.0);
	uv.x += bar * (roll_strength + (hash12(vec2(row, gt)) - 0.5) * roll_strength * 2.0) * intensity;

	// Fine band glitch
	float band = floor(uv.y * glitch_blocks);
	float g1 = step(1.0 - glitch_chance - bi * 0.3, hash12(vec2(band, gt)));
	float shift = (hash12(vec2(band, gt + 17.0)) - 0.5) * glitch_strength * g1 * (1.0 + bi * 3.0);

	// Big block tears
	float big = floor(uv.y * 6.0);
	float g2 = step(1.0 - glitch_chance * 0.5 - bi * 0.4, hash12(vec2(big, gt + 41.0)));
	shift += (hash12(vec2(big, gt + 53.0)) - 0.5) * glitch_strength * 3.0 * g2;
	uv.x += shift * intensity;

	// Chromatic aberration (edges, glitches, bar, bursts)
	float ca = chroma * (1.0 + dot(cc, cc) * 4.0) + abs(shift) * 0.6 + bi * 0.01 + bar * chroma * 2.0;
	vec3 col;
	col.r = texture(screen_tex, uv + vec2(ca, 0.0)).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - vec2(ca, 0.0)).b;

	// Horizontal color bleed (VHS smear)
	vec3 bl = texture(screen_tex, uv - vec2(bleed * (1.0 + bar * 2.0), 0.0)).rgb;
	col = mix(col, bl, 0.35);

	// Scanlines (crawling)
	float sl = 0.5 + 0.5 * sin(uv.y * scanline_density * 6.28318 + t * scanline_crawl);
	col *= 1.0 - scanline_strength * sl;

	// RGB phosphor mask
	float px = mod(FRAGCOORD.x, 3.0);
	vec3 mask = vec3(step(px, 1.0), step(1.0, px) * step(px, 2.0), step(2.0, px));
	col *= mix(vec3(1.0), 0.6 + mask * 0.8, mask_strength);

	// Static noise (heavier in glitches, bar, and bursts)
	float n_val = hash12(FRAGCOORD.xy + nt * 37.0) - 0.5;
	col += n_val * noise_strength * intensity * (1.0 + g1 * 4.0 + bar * 3.0 + bi * 4.0);

	// White static streaks
	float sr = hash12(vec2(floor(uv.y * 180.0), gt + 91.0));
	float streak = step(1.0 - streak_chance - bi * 0.04, sr) * hash12(vec2(floor(uv.x * 40.0), gt));
	col += streak * streak_strength * intensity;

	// Flicker + power hum bar
	col *= 1.0 + (hash11(nt + 5.0) - 0.5) * flicker * (1.0 + bi * 3.0);
	col *= 1.0 + sin((uv.y - t * 0.3) * 6.28318) * hum;

	// Color grade
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, saturation) * tint * brightness;

	// Vignette
	float vig = 1.0 - dot(cc, cc) * vignette * 2.5;
	col *= clamp(vig, 0.0, 1.0);

	// Fake convex glass
	vec3 nrm = normalize(vec3(cc * bulge, 1.0));
	vec3 L = normalize(light_dir);
	float diff = dot(nrm, L) / L.z;
	col *= mix(1.0, diff, bulge_shade);

	vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
	float spec = pow(max(dot(nrm, H), 0.0), glare_sharpness);
	col += spec * glare_strength;

	// Black outside the curved screen
	vec2 edge = step(vec2(0.0), uv_screen) * step(uv_screen, vec2(1.0));
	col *= edge.x * edge.y;

	COLOR = vec4(col, 1.0);
}
