shader_type canvas_item;

// Screen texture capture
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;

// ==========================================
// 1. OPTICS & DISTORTION
// ==========================================
uniform float lens_distortion : hint_range(0.0, 0.5) = 0.12;
uniform float chromatic_aberration : hint_range(0.0, 0.05) = 0.016;
uniform float vignette_intensity : hint_range(0.0, 2.0) = 0.85;
uniform float vignette_roundness : hint_range(0.1, 2.0) = 0.85;

// ==========================================
// 2. RETRO 2000s COLOR GRADE (Authentic Channel Weighting)
// ==========================================
// Need for Speed: Most Wanted & RE5 authentic channel ratios
// R: 1.05, G: 0.98, B: 0.72 creates the warm golden/amber cast without destroying blacks
uniform vec3 color_filter_weights : source_color = vec3(1.06, 0.98, 0.76);
uniform float filter_strength : hint_range(0.0, 1.0) = 0.65;
uniform float contrast : hint_range(0.5, 2.0) = 1.06;
uniform float saturation : hint_range(0.0, 2.0) = 0.88;
uniform float exposure_boost : hint_range(0.5, 2.5) = 1.08;

// ==========================================
// 3. RETRO BLOOM BLOWOUT (Highlights Bleed)
// ==========================================
uniform float bloom_threshold : hint_range(0.0, 2.0) = 0.78;
uniform float bloom_intensity : hint_range(0.0, 3.0) = 0.45;

// ==========================================
// 4. FILM GRAIN, SCANLINES & LENS IMPERFECTIONS
// ==========================================
uniform float grain_intensity : hint_range(0.0, 0.5) = 0.04;
uniform float scanline_intensity : hint_range(0.0, 0.3) = 0.02;
uniform float scratch_intensity : hint_range(0.0, 1.0) = 0.25;
uniform float glass_reflection_strength : hint_range(0.0, 1.0) = 0.18;
uniform float condensation_breath : hint_range(0.0, 1.0) = 0.0;

// Noise helper
float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// Fast barrel distortion helper
vec2 barrel_distort(vec2 coord, float amt) {
    vec2 cc = coord - 0.5;
    float dist = dot(cc, cc);
    return coord + cc * dist * amt;
}

void fragment() {
    vec2 uv = SCREEN_UV;
    vec2 centered = uv - 0.5;
    float r_dist = length(centered);
    
    // Barrel distortion around center (curved glass optics)
    vec2 distorted_uv = barrel_distort(uv, lens_distortion);
    
    // Chromatic aberration (RGB splitting stronger towards periphery)
    vec2 offset = centered * chromatic_aberration * (r_dist * 2.0);
    float r = texture(screen_texture, distorted_uv + offset).r;
    float g = texture(screen_texture, distorted_uv).g;
    float b = texture(screen_texture, distorted_uv - offset).b;
    vec3 base_color = vec3(r, g, b);
    
    // -------------------------------------------------------------
    // EARLY 2000s HIGHLIGHT BLOOM BLEED
    // -------------------------------------------------------------
    // 4-tap blur for highlights around ceiling fixtures
    vec2 blur_off = (vec2(1.0) / vec2(textureSize(screen_texture, 0))) * 3.0;
    vec3 blur_sample = (
        texture(screen_texture, distorted_uv + vec2(-blur_off.x, -blur_off.y)).rgb +
        texture(screen_texture, distorted_uv + vec2( blur_off.x, -blur_off.y)).rgb +
        texture(screen_texture, distorted_uv + vec2(-blur_off.x,  blur_off.y)).rgb +
        texture(screen_texture, distorted_uv + vec2( blur_off.x,  blur_off.y)).rgb
    ) * 0.25;
    
    vec3 bloom_high = max(vec3(0.0), blur_sample - vec3(bloom_threshold));
    vec3 blown_highlights = bloom_high * bloom_intensity * vec3(1.15, 1.05, 0.85);
    
    // Base lighting with slight exposure lift
    vec3 working_color = (base_color * exposure_boost) + blown_highlights;
    
    // -------------------------------------------------------------
    // CHANNEL MULTIPLIER COLOR GRADING (NFS MW / RE5 Method)
    // -------------------------------------------------------------
    // Apply warm channel matrix
    vec3 filtered_color = working_color * color_filter_weights;
    
    // Subtle gentle contrast that preserves shadow detail (pivot at 0.35 instead of 0.5)
    filtered_color = (filtered_color - 0.35) * contrast + 0.35;
    
    // Saturation adjustment using standard luminance
    float lum = dot(filtered_color, vec3(0.2126, 0.7152, 0.0722));
    filtered_color = mix(vec3(lum), filtered_color, saturation);
    
    // Blend graded look with original
    vec3 color = mix(base_color, filtered_color, filter_strength);
    
    // -------------------------------------------------------------
    // RETRO CRT SCANLINES & FILM GRAIN
    // -------------------------------------------------------------
    if (scanline_intensity > 0.001) {
        float scanline = sin(uv.y * 800.0) * 0.5 + 0.5;
        color *= (1.0 - scanline * scanline_intensity);
    }
    
    if (grain_intensity > 0.001) {
        float grain_noise = hash(uv * vec2(1920.0, 1080.0) + vec2(fract(TIME * 29.41), fract(TIME * 53.17)));
        color += (grain_noise - 0.5) * grain_intensity;
    }
    
    // -------------------------------------------------------------
    // GLASS OPTICS, SCRATCHES & CONDENSATION
    // -------------------------------------------------------------
    // Curved glass subtle fresnel / interior glass reflection arc
    float diag_reflection = sin((uv.x * 0.75 + uv.y * 0.5) * 6.28318 - 0.4);
    diag_reflection = smoothstep(0.7, 0.98, diag_reflection) * 0.12;
    float rim_glow = smoothstep(0.28, 0.52, r_dist) * 0.15;
    vec3 glass_highlight = vec3(0.95, 0.92, 0.80) * (diag_reflection + rim_glow) * glass_reflection_strength;
    color += glass_highlight;
    
    // Micro-scratches & glass grime
    if (scratch_intensity > 0.01) {
        float sc_noise = hash(uv * vec2(800.0, 450.0));
        float scratch = step(0.992, sc_noise) * 0.22 * scratch_intensity;
        color += vec3(scratch);
    }
    
    // Visor edge vignette / peripheral darkness falloff
    vec2 dist_from_center = abs(centered) * 2.0;
    float vig = pow(dist_from_center.x, vignette_roundness * 2.0) + pow(dist_from_center.y, vignette_roundness * 2.0);
    float vignette = clamp(1.0 - vig * vignette_intensity * 0.55, 0.0, 1.0);
    color *= vignette;
    
    // Breathing condensation fogging in lower visor area
    if (condensation_breath > 0.01) {
        float fog_zone = smoothstep(0.0, 0.5, uv.y) * smoothstep(0.5, 0.2, abs(uv.x - 0.5));
        vec3 fog_color = vec3(0.85, 0.88, 0.80);
        color = mix(color, fog_color, fog_zone * condensation_breath * 0.35);
    }
    
    COLOR = vec4(clamp(color, 0.0, 1.5), 1.0);
}
