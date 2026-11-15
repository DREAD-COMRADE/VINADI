shader_type canvas_item;

// Screen texture capture for lens distortion and chromatic aberration
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;

// Lens optics uniforms
uniform float lens_distortion : hint_range(0.0, 0.5) = 0.14;
uniform float chromatic_aberration : hint_range(0.0, 0.05) = 0.015;
uniform float vignette_intensity : hint_range(0.0, 2.0) = 0.7;
uniform float vignette_roundness : hint_range(0.1, 2.0) = 0.85;

// Glass look & reflections
uniform vec4 lens_tint : source_color = vec4(0.85, 0.95, 0.98, 1.0);
uniform float glass_reflection_strength : hint_range(0.0, 1.0) = 0.28;
uniform float condensation_breath : hint_range(0.0, 1.0) = 0.0;
uniform float scratch_intensity : hint_range(0.0, 1.0) = 0.35;

// Simple procedural noise for micro-scratches & glass imperfections without extra heavy textures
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
    vec3 color = vec3(r, g, b);
    
    // Curved glass subtle fresnel / interior glass reflection arc
    // Generates soft diagonal curved reflection highlight across visor glass
    float diag_reflection = sin((uv.x * 0.75 + uv.y * 0.5) * 6.28318 - 0.4);
    diag_reflection = smoothstep(0.7, 0.98, diag_reflection) * 0.12;
    
    // Circular peripheral visor reflection (light bouncing inside rubber frame rim)
    float rim_glow = smoothstep(0.28, 0.52, r_dist) * 0.15;
    
    vec3 glass_highlight = vec3(0.9, 0.96, 1.0) * (diag_reflection + rim_glow) * glass_reflection_strength;
    color += glass_highlight;
    
    // Micro-scratches & subtle glass dust/imperfections
    if (scratch_intensity > 0.01) {
        float grain = hash(uv * vec2(800.0, 450.0));
        float scratch = step(0.992, grain) * 0.18 * scratch_intensity;
        color += vec3(scratch);
    }
    
    // Apply tactical glass visor tint
    color *= lens_tint.rgb;
    
    // Visor edge vignette / peripheral darkness falloff
    vec2 dist_from_center = abs(centered) * 2.0;
    float vig = pow(dist_from_center.x, vignette_roundness * 2.0) + pow(dist_from_center.y, vignette_roundness * 2.0);
    float vignette = clamp(1.0 - vig * vignette_intensity * 0.55, 0.0, 1.0);
    color *= vignette;
    
    // Breathing condensation fogging in lower visor area (dynamic param)
    if (condensation_breath > 0.01) {
        float fog_zone = smoothstep(0.0, 0.5, uv.y) * smoothstep(0.5, 0.2, abs(uv.x - 0.5));
        vec3 fog_color = vec3(0.85, 0.9, 0.95);
        color = mix(color, fog_color, fog_zone * condensation_breath * 0.35);
    }
    
    COLOR = vec4(color, 1.0);
}
