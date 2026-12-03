
shader_type spatial;

render_mode unshaded,
    blend_mix,
    cull_disabled,
    depth_draw_never,
    shadows_disabled;

// Colours
uniform vec4 beam_color : source_color =
    vec4(0.05, 0.45, 1.0, 1.0);

uniform vec4 core_color : source_color =
    vec4(0.65, 0.95, 1.0, 1.0);

// Beam appearance
uniform float mesh_height = 1.0;
uniform float beam_strength : hint_range(0.0, 1.0) = 0.55;
uniform float brightness : hint_range(0.0, 5.0) = 1.0;
uniform float fade_strength : hint_range(0.1, 5.0) = 1.2;
uniform float edge_softness : hint_range(0.01, 1.0) = 0.4;

// Vertical energy streaks
uniform float wisp_strength : hint_range(0.0, 1.0) = 1.0;
uniform float wisp_speed : hint_range(0.0, 5.0) = 5.0;
uniform float wisp_count : hint_range(1.0, 40.0, 1.0) = 5.0;

// Travelling energy waves
uniform float ring_count : hint_range(1.0, 15.0) = 10.0;
uniform float ring_speed : hint_range(0.0, 10.0) = 1.8;
uniform float ring_strength : hint_range(0.0, 1.0) = 0.15;

// Emitter and bottom halo
uniform float emitter_strength : hint_range(0.0, 2.0) = 0.1;
uniform float halo_strength : hint_range(0.0, 1.0) = 0.0;

// Movement response
uniform float vertical_velocity : hint_range(-3.0, 3.0) = 0.0;
uniform float wave_speed : hint_range(0.1, 5.0) = 1.0;
uniform float doppler_strength : hint_range(0.0, 2.0) = 2.0;
uniform float power : hint_range(0.0, 1.0) = 1.0;

varying float beam_y;

void vertex() {
    beam_y = clamp(
        0.5 - VERTEX.y / max(mesh_height, 0.001),
        0.0,
        1.0
    );
}

void fragment() {
    float t = beam_y;
    float angle = UV.x * 6.2831853;

    // Soft fade down the beam.
    float fade = pow(1.0 - t, fade_strength);

    // Doppler-inspired wavelength adjustment.
    float motion = vertical_velocity / wave_speed;

    float wavelength = clamp(
        1.0 + motion * doppler_strength,
        0.3,
        2.5
    );

    float phase =
        t * ring_count / wavelength
        - TIME * ring_speed;

    float wave = pow(
        0.5 + 0.5 * cos(phase * 6.2831853),
        6.0
    );

    // Flowing vertical energy streaks.
    float distortion = sin(
        t * 9.0 - TIME * wisp_speed
    ) * 0.4;

    float wisps_a = pow(
        0.5 + 0.5 * sin(
            angle * wisp_count + distortion
        ),
        5.0
    );

    float wisps_b = pow(
        0.5 + 0.5 * sin(
            angle * (wisp_count + 5.0)
            - t * 4.0
            + TIME * wisp_speed
        ),
        4.0
    );

    float wisps = wisps_a * 0.7 + wisps_b * 0.3;

    // Gentle flickering along the streaks.
    float shimmer = 0.8 + 0.2 * sin(
        t * 25.0 - TIME * 6.0
        + sin(angle * 4.0)
    );

    // Bright cyan emitter.
    float emitter = exp(-t * 35.0);

    // Soft circular halo near the bottom.
    float halo = exp(
        -pow((t - 0.94) / 0.025, 2.0)
    );

    // Fade the silhouette of the cylinder.
    float facing = abs(dot(
        normalize(NORMAL),
        normalize(VIEW)
    ));

    float soft_edge = smoothstep(
        0.0,
        edge_softness,
        facing
    );

    // Increase apparent thrust when rising.
    float thrust = 1.0 + clamp(
        motion,
        0.0,
        1.0
    ) * 0.35;

    float energy =
        beam_strength
        + wisps * wisp_strength * shimmer
        + wave * ring_strength;

    float opacity =
        energy * fade
        + emitter * emitter_strength
        + halo * halo_strength;

    vec3 final_color = mix(
        beam_color.rgb,
        core_color.rgb,
        clamp(
            emitter + wisps * 0.35 + halo * 0.5,
            0.0,
            1.0
        )
    );

    ALBEDO = final_color * brightness;

    ALPHA = clamp(
        opacity * soft_edge * power * thrust,
        0.0,
        1.0
    );
}
