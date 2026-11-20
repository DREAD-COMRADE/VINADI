shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;

group_uniforms Shape;
uniform float curvature : hint_range(0.0, 0.5) = 0.15;
uniform float vignette : hint_range(0.0, 1.0) = 0.45;

group_uniforms Glass;
uniform float bulge : hint_range(0.0, 3.0) = 1.2;
uniform float bulge_shade : hint_range(0.0, 1.0) = 0.5;
uniform float glare_strength : hint_range(0.0, 1.0) = 0.25;
uniform float glare_sharpness : hint_range(4.0, 128.0) = 40.0;
uniform vec3 light_dir = vec3(-0.35, -0.45, 0.8);

group_uniforms Color;
uniform float chroma : hint_range(0.0, 0.01) = 0.0025;
uniform float brightness : hint_range(0.5, 2.0) = 1.1;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform vec3 tint : source_color = vec3(0.92, 1.0, 0.95);

group_uniforms Scanlines;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.25;
uniform float scanline_density : hint_range(100.0, 1080.0) = 540.0;
uniform float mask_strength : hint_range(0.0, 1.0) = 0.12;

group_uniforms Noise;
uniform float noise_strength : hint_range(0.0, 0.5) = 0.08;
uniform float noise_fps : hint_range(1.0, 60.0) = 24.0;
uniform float flicker : hint_range(0.0, 0.2) = 0.03;

group_uniforms Glitch;
uniform float glitch_strength : hint_range(0.0, 0.2) = 0.04;
uniform float glitch_chance : hint_range(0.0, 1.0) = 0.06;
uniform float glitch_blocks : hint_range(4.0, 80.0) = 28.0;
uniform float glitch_fps : hint_range(1.0, 30.0) = 12.0;
uniform float wobble : hint_range(0.0, 0.01) = 0.0015;
uniform float roll_speed : hint_range(0.0, 1.0) = 0.12;
uniform float roll_strength : hint_range(0.0, 0.05) = 0.012;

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

	// Quantized time (choppy analog feel)
	float gt = floor(TIME * glitch_fps);

	// Wobble + rolling distortion bar
	uv.x += sin(uv.y * 40.0 + TIME * 3.0) * wobble;
	float roll = fract(uv.y - TIME * roll_speed);
	uv.x += smoothstep(0.0, 0.08, roll) * (1.0 - smoothstep(0.08, 0.2, roll)) * roll_strength;

	// Block glitch: horizontal band displacement
	float band = floor(uv.y * glitch_blocks);
	float glitch_on = step(1.0 - glitch_chance, hash12(vec2(band, gt)));
	float shift = (hash12(vec2(band, gt + 17.0)) - 0.5) * glitch_strength * glitch_on;
	uv.x += shift;

	// Chromatic aberration (stronger at edges and in glitch bands)
	float ca = chroma * (1.0 + dot(cc, cc) * 4.0) + abs(shift) * 0.5;
	vec3 col;
	col.r = texture(screen_tex, uv + vec2(ca, 0.0)).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - vec2(ca, 0.0)).b;

	// Scanlines
	float sl = 0.5 + 0.5 * sin(uv.y * scanline_density * 6.28318);
	col *= 1.0 - scanline_strength * sl;

	// RGB phosphor mask
	float px = mod(FRAGCOORD.x, 3.0);
	vec3 mask = vec3(step(px, 1.0), step(1.0, px) * step(px, 2.0), step(2.0, px));
	col *= mix(vec3(1.0), 0.6 + mask * 0.8, mask_strength);

	// Film/analog noise
	float nt = floor(TIME * noise_fps);
	float n_val = hash12(FRAGCOORD.xy + nt * 37.0) - 0.5;
	col += n_val * noise_strength * (1.0 + glitch_on * 4.0);

	// Flicker
	col *= 1.0 + (hash12(vec2(nt, 3.0)) - 0.5) * flicker;

	// Color grade
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, saturation) * tint * brightness;

	// Vignette
	float vig = 1.0 - dot(cc, cc) * vignette * 2.5;
	col *= clamp(vig, 0.0, 1.0);

	// Fake convex glass: center high, corners low
	vec3 nrm = normalize(vec3(cc * bulge, 1.0));
	vec3 L = normalize(light_dir);
	float diff = dot(nrm, L) / L.z;
	col *= mix(1.0, diff, bulge_shade);

	// Glass glare
	vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
	float spec = pow(max(dot(nrm, H), 0.0), glare_sharpness);
	col += spec * glare_strength;

	// Black outside the curved screen
	vec2 edge = step(vec2(0.0), uv) * step(uv, vec2(1.0));
	col *= edge.x * edge.y;

	COLOR = vec4(col, 1.0);
}
