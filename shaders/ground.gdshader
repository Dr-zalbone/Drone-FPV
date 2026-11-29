shader_type spatial;
// Flat land around a map (MapDressing "ground" surround). Own distance fade
// instead of depth fog: into the sky's below-horizon colour (haze_color /
// land_color), so the far-plane cut-off leaves no seam.
render_mode fog_disabled;

uniform vec4 ground_color : source_color = vec4(0.36, 0.42, 0.3, 1.0);
uniform sampler2D detail : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.02;   // tiles per metre
uniform float fade_begin = 300.0;
uniform float fade_end = 1000.0;
// The sky's below-horizon colours (SkyLook ground_horizon / ground_bottom),
// set by MapDressing.set_surround_sky(). source_color, like the sky's own
// uniforms, so both convert the same way in every renderer.
uniform vec4 haze_color : source_color = vec4(0.72, 0.8, 0.9, 1.0);
uniform vec4 land_color : source_color = vec4(0.52, 0.6, 0.55, 1.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 to = world_pos - CAMERA_POSITION_WORLD;
	float dist = length(to);
	float el = asin(clamp(to.y / max(dist, 0.001), -1.0, 1.0));
	float fade = smoothstep(fade_begin, fade_end, dist);
	vec3 tex = texture(detail, world_pos.xz * detail_scale).rgb;
	ALBEDO = ground_color.rgb * tex * (1.0 - fade);
	EMISSION = mix(haze_color.rgb, land_color.rgb, smoothstep(0.0, 0.35, -el)) * fade;
	ROUGHNESS = 1.0;
}
