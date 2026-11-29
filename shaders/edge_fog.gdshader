shader_type spatial;
// Fog bank around the edge of a map (MapBoundary): thick at the ground,
// thinning upwards, and see-through close to the camera so flying into it
// never feels like hitting a wall.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 fog_color : source_color = vec4(0.72, 0.8, 0.9, 1.0);
uniform float max_alpha = 0.9;

void fragment() {
	float h = clamp(UV.y, 0.0, 1.0);
	float wisps = 0.82 + 0.18 * sin(UV.x * 157.0 + h * 5.0) * sin(UV.x * 61.0 - h * 3.0);
	float a = pow(1.0 - h, 1.7) * max_alpha * wisps;
	a *= smoothstep(10.0, 110.0, length(VERTEX));
	ALBEDO = fog_color.rgb;
	ALPHA = clamp(a, 0.0, 1.0);
}
