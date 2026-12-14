shader_type canvas_item;
render_mode unshaded;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec2 origin_uv = vec2(0.62, 0.52);
uniform float aspect = 1.7778;
uniform float feather = 0.22;
void fragment() {
	vec2 scale_uv = vec2(aspect, 1.0);
	vec2 far_corner = max(origin_uv, vec2(1.0) - origin_uv);
	float farthest = length(far_corner * scale_uv);
	float distance_from_goal = length((UV - origin_uv) * scale_uv);
	float radius = mix(-feather, farthest + feather, progress);
	float darkness = smoothstep(radius - feather, radius + feather, distance_from_goal);
	COLOR = vec4(0.0, 0.0, 0.0, darkness);
}
