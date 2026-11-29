shader_type spatial;
// Flat land around a map (MapDressing "ground" surround). Own distance fade
// instead of depth fog: into the sky's below-horizon colour (sky_haze /
// sky_land globals, set by SkyLook), so the far-plane cut-off leaves no seam.
render_mode fog_disabled;

uniform vec4 ground_color : source_color = vec4(0.36, 0.42, 0.3, 1.0);
uniform sampler2D detail : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.02;   // tiles per metre
uniform float fade_begin = 300.0;
uniform float fade_end = 1000.0;
global uniform vec4 sky_haze;
global uniform vec4 sky_land;

// Global colours arrive as sRGB (no source_color hint on globals).
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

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
	EMISSION = mix(to_linear(sky_haze.rgb), to_linear(sky_land.rgb), smoothstep(0.0, 0.35, -el)) * fade;
	ROUGHNESS = 1.0;
}
