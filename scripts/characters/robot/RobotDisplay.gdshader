shader_type spatial;

render_mode unshaded, cull_disabled, shadows_disabled;

uniform sampler2D screen_tex :
    source_color, repeat_disable, filter_nearest;

// ==========================================
// DISPLAY SETTINGS
// ==========================================

uniform vec2 logical_grid = vec2(32.0, 24.0);

// Tint now controls inactive pixels only.
uniform vec4 tint : source_color =
    vec4(0.35, 1.0, 0.28, 1.0);

uniform vec4 background_color : source_color =
    vec4(0.0, 0.0, 0.0, 1.0);

uniform float brightness :
    hint_range(0.1, 5.0) = 1.2;

// ==========================================
// PIXEL APPEARANCE
// ==========================================

uniform float pixel_gap :
    hint_range(0.0, 0.45) = 0.10;

uniform float corner_roundness :
    hint_range(0.0, 0.4) = 0.03;

uniform float inactive_brightness :
    hint_range(0.0, 0.2) = 0.015;

// ==========================================
// SCREEN EFFECTS
// ==========================================

uniform float flicker_strength :
    hint_range(0.0, 0.2) = 0.0;

uniform bool flip_vertical = true;
uniform bool flip_horizontal = false;

// ==========================================
// MAIN SHADER
// ==========================================

void fragment() {

    vec2 uv = UV;

    if (flip_vertical) {
        uv.y = 1.0 - uv.y;
    }

    if (flip_horizontal) {
        uv.x = 1.0 - uv.x;
    }

    uv = clamp(
        uv,
        vec2(0.0),
        vec2(0.99999)
    );

    vec2 grid = max(
        floor(logical_grid + vec2(0.5)),
        vec2(1.0)
    );

    // Identify the current logical pixel.
    vec2 grid_position = uv * grid;
    vec2 cell = floor(grid_position);

    // Sample the centre of each logical pixel.
    vec2 sample_uv = (
        cell + vec2(0.5)
    ) / grid;

    // Preserve the full RGB colour.
    vec3 source = texture(
        screen_tex,
        sample_uv
    ).rgb;

    float intensity = max(
        source.r,
        max(source.g, source.b)
    );

    // Position inside the logical pixel.
    vec2 local_pixel = fract(grid_position);

    vec2 centered = abs(
        local_pixel - vec2(0.5)
    );

    // Rounded pixel shape.
    float half_size = 0.5 - pixel_gap;

    float radius = min(
        corner_roundness,
        half_size
    );

    vec2 rounded = centered - vec2(
        half_size - radius
    );

    float distance_to_edge =
        length(max(rounded, vec2(0.0)))
        + min(max(rounded.x, rounded.y), 0.0)
        - radius;

    float pixel_mask = 1.0 - step(
        0.0,
        distance_to_edge
    );

    // Optional electronic flicker.
    float flicker = 1.0 +
        sin(TIME * 37.0) * flicker_strength;

    // Faint background illumination.
    vec3 inactive_color = tint.rgb * max(
        0.0,
        inactive_brightness - intensity
    );

    // Preserve expression colours.
    vec3 pixel_color =
        (source + inactive_color)
        * brightness
        * flicker;

    vec3 final_color = mix(
        background_color.rgb,
        pixel_color,
        pixel_mask
    );

    ALBEDO = final_color;
}