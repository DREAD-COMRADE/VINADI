shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;

group_uniforms Master;
uniform float speed : hint_range(0.1, 3.0) = 0.6;
uniform float intensity : hint_range(0.0, 2.0) = 1.0;

group_uniforms Shape;
uniform float curvature : hint_range(0.0, 0.5) = 0.06;
uniform float vignette : hint_range(0.0, 1.0) = 0.35;

group_uniforms Glass;
uniform float bulge : hint_range(0.0, 3.0) = 1.2;
uniform float bulge_shade : hint_range(0.0, 1.0) = 0.35;
uniform float glare_strength : hint_range(0.0, 1.0) = 0.12;
uniform float glare_sharpness : hint_range(4.0, 128.0) = 50.0;
uniform vec3 light_dir = vec3(-0.35, -0.45, 0.8);

group_uniforms Color;
uniform float chroma : hint_range(0.0, 0.01) = 0.0012;
uniform float brightness : hint_range(0.5, 2.0) = 1.08;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform vec3 tint : source_color = vec3(0.95, 1.0, 0.97);

group_uniforms Scanlines;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.12;
uniform float scanline_density : hint_range(100.0, 1080.0) = 540.0;
uniform float scanline_crawl : hint_range(0.0, 5.0) = 0.4;
uniform float mask_strength : hint_range(0.0, 1.0) = 0.06;

group_uniforms Sweep;
uniform float sweep_direction : hint_range(-1.0, 1.0) = 1.0; // >= 0 top to bottom, < 0 bottom to top
uniform float sweep_speed : hint_range(0.0, 1.0) = 0.12;
uniform float sweep_width : hint_range(0.02, 0.5) = 0.18;
uniform float sweep_brightness : hint_range(0.0, 0.3) = 0.06;
uniform float sweep_distort : hint_range(0.0, 0.01) = 0.0012;
uniform float hum : hint_range(0.0, 0.2) = 0.02;

group_uniforms Noise;
uniform float noise_strength : hint_range(0.0, 0.2) = 0.035;
uniform float noise_fps : hint_range(1.0, 60.0) = 20.0;
uniform float flicker : hint_range(0.0, 0.1) = 0.012;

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

	// Gentle barrel curvature
	vec2 cc = uv - 0.5;
	uv = 0.5 + cc * (1.0 + dot(cc, cc) * curvature * 2.0);
	vec2 uv_screen = uv;

	float t = TIME * speed;
	float nt = floor(TIME * noise_fps);

	// Slow sweep band (top to bottom or bottom to top)
	float dir = sweep_direction >= 0.0 ? 1.0 : -1.0;
	float y = dir > 0.0 ? uv.y : 1.0 - uv.y;
	float d = fract(y - t * sweep_speed * dir * dir + 0.5) - 0.5;
	float band = 1.0 - smoothstep(0.0, sweep_width, abs(d));
	band *= band;

	// Tiny horizontal ripple inside the band only
	uv.x += sin(uv.y * 220.0) * sweep_distort * band * intensity;

	// Chromatic aberration (mostly at the edges)
	float ca = chroma * (1.0 + dot(cc, cc) * 4.0) * intensity;
	vec3 col;
	col.r = texture(screen_tex, uv + vec2(ca, 0.0)).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - vec2(ca, 0.0)).b;

	// Soft scanlines with slow crawl
	float sl = 0.5 + 0.5 * sin(uv.y * scanline_density * 6.28318 + t * scanline_crawl);
	col *= 1.0 - scanline_strength * sl;

	// RGB phosphor mask
	float px = mod(FRAGCOORD.x, 3.0);
	vec3 mask = vec3(step(px, 1.0), step(1.0, px) * step(px, 2.0), step(2.0, px));
	col *= mix(vec3(1.0), 0.6 + mask * 0.8, mask_strength);

	// Subtle noise (slightly stronger inside the sweep)
	float n_val = hash12(FRAGCOORD.xy + nt * 37.0) - 0.5;
	col += n_val * noise_strength * intensity * (1.0 + band);

	// Sweep glow + slow hum bar
	col += band * sweep_brightness * intensity;
	col *= 1.0 + sin((uv.y - t * 0.1) * 6.28318) * hum * intensity;

	// Light flicker
	col *= 1.0 + (hash11(nt + 5.0) - 0.5) * flicker * intensity;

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

	vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
	float spec = pow(max(dot(nrm, H), 0.0), glare_sharpness);
	col += spec * glare_strength;

	// Black outside the curved screen
	vec2 edge = step(vec2(0.0), uv_screen) * step(uv_screen, vec2(1.0));
	col *= edge.x * edge.y;

	COLOR = vec4(col, 1.0);
}
