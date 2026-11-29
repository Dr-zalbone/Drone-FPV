class_name SkyLook
extends ShaderMaterial
## The game's sky (shaders/sky.gdshader): sun, clouds and hazy mountain
## ridges on the horizon. Has the same colour properties as
## ProceduralSkyMaterial, so code that tints the sky (WeatherFx,
## WorldBuilder.apply_sky) works on either through set() / get().

## Cloud coverage with no weather: a few fair-weather clouds.
const CLEAR_COVERAGE := 0.38

var sky_top_color := Color(0.32, 0.52, 0.85):
	set(v):
		sky_top_color = v
		set_shader_parameter(&"sky_top_color", v)
var sky_horizon_color := Color(0.72, 0.8, 0.9):
	set(v):
		sky_horizon_color = v
		set_shader_parameter(&"sky_horizon_color", v)
var ground_horizon_color := Color(0.72, 0.8, 0.9):
	set(v):
		ground_horizon_color = v
		set_shader_parameter(&"ground_horizon_color", v)
		RenderingServer.global_shader_parameter_set(&"sky_haze", v)
## Hazy far land seen looking down past the far plane (see
## WorldBuilder.set_far_land); the surround planes fade into it too.
var ground_bottom_color := Color(0.52, 0.6, 0.55):
	set(v):
		ground_bottom_color = v
		set_shader_parameter(&"ground_bottom_color", v)
		RenderingServer.global_shader_parameter_set(&"sky_land", v)
## Sun glow radius in degrees; 0 hides the sun.
var sun_angle_max := 30.0:
	set(v):
		sun_angle_max = v
		set_shader_parameter(&"sun_angle_max", v)
var cloud_coverage := CLEAR_COVERAGE:
	set(v):
		cloud_coverage = clampf(v, 0.0, 1.0)
		set_shader_parameter(&"cloud_coverage", cloud_coverage)
var storm := 0.0:
	set(v):
		storm = clampf(v, 0.0, 1.0)
		set_shader_parameter(&"storm", storm)
var night := 0.0:
	set(v):
		night = clampf(v, 0.0, 1.0)
		set_shader_parameter(&"night", night)

static var _noise: NoiseTexture2D


func _init() -> void:
	shader = load("res://shaders/sky.gdshader")
	set_shader_parameter(&"noise", noise_texture())
	for p: StringName in [&"sky_top_color", &"sky_horizon_color", &"ground_horizon_color",
			&"ground_bottom_color", &"sun_angle_max", &"cloud_coverage", &"storm", &"night"]:
		set_shader_parameter(p, get(p))


## Cloud coverage for a weather state's cloud cover (0..1): never quite empty.
static func coverage_for(cloud_cover: float) -> float:
	return lerpf(CLEAR_COVERAGE, 1.0, clampf(cloud_cover, 0.0, 1.0))


## Tiling fractal noise shared by the clouds and the mountain ridges.
static func noise_texture() -> NoiseTexture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.008
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 5
		n.seed = 4127
		_noise = NoiseTexture2D.new()
		_noise.width = 512
		_noise.height = 512
		_noise.seamless = true
		_noise.generate_mipmaps = true
		_noise.noise = n
	return _noise
