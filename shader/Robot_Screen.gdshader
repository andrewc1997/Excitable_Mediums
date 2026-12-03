
shader_type spatial;
render_mode unshaded;

uniform vec4 background_color : source_color =
    vec4(0.005, 0.008, 0.005, 1.0);

uniform vec4 grid_color : source_color =
    vec4(0.15, 0.85, 0.10, 1.0);

uniform int columns : hint_range(4, 100) = 32;
uniform int rows : hint_range(4, 100) = 28;

uniform float line_thickness : hint_range(0.005, 0.2) = 0.035;
uniform float brightness : hint_range(0.0, 5.0) = 0.8;

void fragment() {
    vec2 grid_uv = UV * vec2(float(columns), float(rows));

    vec2 cell = fract(grid_uv);
    vec2 edge = min(cell, 1.0 - cell);

    vec2 aa = max(fwidth(grid_uv), vec2(0.0001));

    vec2 lines = 1.0 - smoothstep(
        vec2(line_thickness),
        vec2(line_thickness) + aa,
        edge
    );

    float grid = max(lines.x, lines.y);

    ALBEDO = mix(
        background_color.rgb,
        grid_color.rgb * brightness,
        grid
    );
}
