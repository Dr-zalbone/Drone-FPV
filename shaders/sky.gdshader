shader_type sky;
// Sky for every map and the lobby: colour gradient, sun with glow, a cloud
// layer projected onto a flat ceiling (clouds shrink towards the horizon) and
// three layers of hazy mountain ridges on the horizon, so the edge of a
// scanned map fades into distant country instead of a blank void.
// Colour uniforms match ProceduralSkyMaterial's names (see SkyLook).
// No TIME: the radiance map only re-renders when a uniform changes.

uniform vec4 sky_top_color : source_color = vec4(0.32, 0.52, 0.85, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.72, 0.8, 0.9, 1.0);
uniform vec4 ground_horizon_color : source_color = vec4(0.72, 0.8, 0.9, 1.0);
uniform vec4 ground_bottom_color : source_color = vec4(0.72, 0.8, 0.9, 1.0);
// Sun glow radius in degrees; 0 hides the sun (night).
uniform float sun_angle_max = 30.0;
// Sun disc diameter in degrees (the real sun is 0.53; bigger reads better in VR).
uniform float sun_disc = 1.8;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
// 0 = clear blue, 1 = full overcast.
uniform float cloud_coverage = 0.4;
// 0..1: storm-grey clouds.
uniform float storm = 0.0;
// 0..1: night (dim clouds).
uniform float night = 0.0;
// 0 hides the mountain ridges.
uniform float mountains = 1.0;

float ridge(float az, float radius, vec2 offset) {
	vec2 p = vec2(cos(az), sin(az)) * radius + offset;
	float a = textureLod(noise, p, 0.0).r;
	float b = textureLod(noise, p * 3.7 + vec2(0.31, 0.83), 0.0).r;
	return a * 0.8 + b * 0.2;
}

// Below the horizon: haze at the horizon line, hazy far land looking down.
// The surround planes (ground.gdshader, sea.gdshader) fade into the same
// colour, so the far-plane cut-off leaves no seam.
vec3 below_horizon(float el) {
	return mix(ground_horizon_color.rgb, ground_bottom_color.rgb, smoothstep(0.0, 0.35, -el));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float el = asin(clamp(d.y, -1.0, 1.0));
	vec3 col;
	if (el >= 0.0) {
		float c = clamp(el / (PI * 0.5), 0.0, 1.0);
		col = mix(sky_horizon_color.rgb, sky_top_color.rgb, clamp(1.0 - pow(1.0 - c, 1.0 / 0.15), 0.0, 1.0));
	} else {
		col = below_horizon(el);
	}

	// Sun: broad glow, bright disc.
	float sunward = 0.0;
	if (LIGHT0_ENABLED && sun_angle_max > 0.0) {
		float cosang = clamp(dot(d, LIGHT0_DIRECTION), -1.0, 1.0);
		float ang = acos(cosang);
		vec3 sc = LIGHT0_COLOR * LIGHT0_ENERGY;
		float halo = radians(sun_angle_max);
		col += sc * vec3(1.0, 0.92, 0.75) * pow(max(1.0 - ang / halo, 0.0), 3.0) * 0.45;
		float r = radians(sun_disc) * 0.5;
		float disc = 1.0 - smoothstep(r * 0.85, r * 1.15, ang);
		col = mix(col, sc * vec3(1.0, 0.96, 0.86) * 7.0, disc);
		sunward = pow(max(cosang, 0.0), 8.0);
	}

	// Clouds on a flat ceiling.
	if (d.y > 0.0) {
		vec2 p = d.xz / max(d.y, 0.03) * 0.16;
		float dens = texture(noise, p).r * 0.72 + texture(noise, p * 3.3 + vec2(0.37, 0.71)).r * 0.28;
		float lo = 1.0 - clamp(cloud_coverage, 0.0, 1.0);
		float cl = smoothstep(lo - 0.04, lo + 0.18, dens) * smoothstep(0.0, 0.16, d.y);
		float thick = smoothstep(lo + 0.05, lo + 0.45, dens);
		vec3 lit = vec3(1.0, 0.99, 0.97) + vec3(0.3, 0.22, 0.1) * sunward;
		vec3 cc = mix(lit, vec3(0.64, 0.69, 0.78), thick * 0.75);
		cc = mix(cc, vec3(0.3, 0.32, 0.36), clamp(storm, 0.0, 1.0));
		cc = mix(cc, sky_top_color.rgb * 2.2 + vec3(0.02), clamp(night, 0.0, 1.0));
		// Distant clouds sink into the horizon haze.
		cc = mix(cc, sky_horizon_color.rgb, (1.0 - smoothstep(0.0, 0.35, d.y)) * 0.6);
		col = mix(col, cc, cl * mix(0.92, 1.0, storm));
	}

	// Mountain ridges, far to near; their feet fade into the ground fog.
	if (mountains > 0.0 && el < 0.16) {
		float az = atan(d.x, -d.z);
		for (int i = 0; i < 3; i++) {
			float t = float(i) * 0.5;
			float h = pow(ridge(az, mix(0.95, 0.4, t), vec2(0.13 + t * 0.58, 0.57 - t * 0.34)), 1.6);
			float top = mix(0.03, 0.006, t) + h * mix(0.1, 0.065, t);
			float haze = mix(0.5, 0.1, t);
			vec3 m = sky_horizon_color.rgb * mix(vec3(0.34, 0.42, 0.5), vec3(1.0), haze);
			m = mix(below_horizon(el), m, smoothstep(-0.05, top * 0.6, el));
			float a = (1.0 - smoothstep(top - 0.0015, top + 0.0015, el)) * mountains;
			col = mix(col, m, a);
		}
	}
	COLOR = col;
}
