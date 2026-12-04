shader_type spatial;

render_mode unshaded, cull_disabled, shadows_disabled;

uniform sampler2D screen_tex : source_color;

uniform vec4 tint : source_color = vec4(0.45, 1.0, 0.35, 1.0);
uniform float brightness : hint_range(0.1, 5.0) = 1.4;
uniform float glow_strength : hint_range(0.0, 5.0) = 1.1;

uniform vec2 grid_size = vec2(64.0, 48.0);
uniform float pixel_gap : hint_range(0.0, 0.45) = 0.08;

uniform float scanline_strength : hint_range(0.0, 0.4) = 0.08;
uniform float flicker_strength : hint_range(0.0, 0.2) = 0.02;

uniform bool flip_vertical = true;

void fragment() {
    vec2 uv = UV;

    if (flip_vertical) {
        uv.y = 1.0 - uv.y;
    }

    vec4 src = texture(screen_tex, uv);

    vec2 cell_uv = fract(uv * grid_size);

    float pixel_mask =
        step(pixel_gap, cell_uv.x) *
        step(pixel_gap, cell_uv.y) *
        step(cell_uv.x, 1.0 - pixel_gap) *
        step(cell_uv.y, 1.0 - pixel_gap);

    float scan =
        1.0 - (0.5 + 0.5 * sin(uv.y * grid_size.y * 6.28318))
        * scanline_strength;

    float flicker =
        1.0 + sin(TIME * 37.0) * flicker_strength;

    vec3 base_col = src.rgb * tint.rgb;
    vec3 lit_col = base_col * brightness * scan * flicker;

    vec3 final_col = mix(base_col * 0.08, lit_col, pixel_mask);

    ALBEDO = final_col;
    EMISSION = final_col * glow_strength;
    ALPHA = 1.0;
}