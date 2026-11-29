shader_type spatial;
// Own distance fade instead of depth fog: into the sky's below-horizon colour
// (sky_haze / sky_land globals, set by SkyLook), so no seam at the far plane.
render_mode fog_disabled;
// Cheap open-water surface for the area around a map: two scrolling samples
// of one tiling noise normal map, glossy, with a little extra brightness at
// grazing angles. One texture, no depth/screen reads (fine for Quest).

uniform vec4 water_color : source_color = vec4(0.13, 0.3, 0.38, 1.0);
uniform sampler2D wave_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wave_scale = 0.025;   // tiles per metre
uniform float wave_speed = 0.015;
uniform float fade_begin = 300.0;
uniform float fade_end = 1000.0;
global uniform vec4 sky_haze;
global uniform vec4 sky_land;

// Global colours arrive as sRGB (no source_color hint on globals).
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

varying vec2 world_xz;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_xz = world_pos.xz;
}

void fragment() {
	vec2 uv = world_xz * wave_scale;
	vec3 n1 = texture(wave_normal, uv + vec2(TIME * wave_speed, 0.0)).xyz;
	vec3 n2 = texture(wave_normal, uv * 1.7 - vec2(0.0, TIME * wave_speed * 1.3)).xyz;
	NORMAL_MAP = normalize(n1 + n2 - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.6;
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 to = world_pos - CAMERA_POSITION_WORLD;
	float dist = length(to);
	float el = asin(clamp(to.y / max(dist, 0.001), -1.0, 1.0));
	float fade = smoothstep(fade_begin, fade_end, dist);
	ALBEDO = mix(water_color.rgb, vec3(0.55, 0.68, 0.78), fresnel * 0.5) * (1.0 - fade);
	EMISSION = mix(to_linear(sky_haze.rgb), to_linear(sky_land.rgb), smoothstep(0.0, 0.35, -el)) * fade;
	ROUGHNESS = 0.12;
	METALLIC = 0.0;
	SPECULAR = 0.6 * (1.0 - fade);
}
