class_name WeatherState
extends RefCounted
## One snapshot of the weather the sim flies in: a preset, or live data
## from Open-Meteo (see WeatherService). Pure data, no nodes.

enum Preset { CLEAR, BREEZY, WINDY, RAIN, THUNDERSTORM, LIVE }

const PRESET_NAMES := {
	Preset.CLEAR: "Clear",
	Preset.BREEZY: "Breezy",
	Preset.WINDY: "Strong wind",
	Preset.RAIN: "Rain",
	Preset.THUNDERSTORM: "Thunderstorm",
	Preset.LIVE: "Live (real weather)",
}

## Mean wind at 10 m above ground, m/s.
var wind_speed := 0.0
## Meteorological direction the wind blows FROM, degrees (0 = north, 90 = east).
## World axes: north = -Z, east = +X.
var wind_dir_deg := 0.0
## Peak gust speed at 10 m, m/s (>= wind_speed).
var gust_speed := 0.0
## Rain rate, mm per hour (0 = dry, 2 = light, 8 = heavy, 30+ = cloudburst).
var rain_mm_h := 0.0
## Cloud cover 0..1.
var cloud_cover := 0.0
var thunderstorm := false
var temperature_c := 18.0
## Horizontal visibility in metres.
var visibility_m := 20000.0
## WMO weather interpretation code (Open-Meteo "weather_code").
var weather_code := 0
## Human-readable place, e.g. "Loarre, Spain"; empty for presets.
var location_name := ""
## "preset" or "live".
var source := "preset"


static func preset(id: int) -> WeatherState:
	var w := WeatherState.new()
	match id:
		Preset.BREEZY:
			w.wind_speed = 4.0
			w.gust_speed = 6.5
			w.cloud_cover = 0.3
			w.weather_code = 2
		Preset.WINDY:
			w.wind_speed = 11.0
			w.gust_speed = 17.0
			w.cloud_cover = 0.6
			w.weather_code = 3
			w.visibility_m = 12000.0
		Preset.RAIN:
			w.wind_speed = 5.0
			w.gust_speed = 9.0
			w.rain_mm_h = 6.0
			w.cloud_cover = 0.95
			w.weather_code = 63
			w.temperature_c = 12.0
			w.visibility_m = 5000.0
		Preset.THUNDERSTORM:
			w.wind_speed = 9.0
			w.gust_speed = 19.0
			w.rain_mm_h = 18.0
			w.cloud_cover = 1.0
			w.thunderstorm = true
			w.weather_code = 95
			w.temperature_c = 16.0
			w.visibility_m = 2500.0
		_:
			w.cloud_cover = 0.05
	w.wind_dir_deg = 250.0
	return w


## Wind direction as a unit vector in the world the air moves TOWARDS
## (opposite of the meteorological "from" direction). y = 0.
func wind_direction() -> Vector3:
	var to_rad := deg_to_rad(wind_dir_deg + 180.0)
	return Vector3(sin(to_rad), 0.0, -cos(to_rad))


func is_raining() -> bool:
	return rain_mm_h > 0.05


## 0..1 overall "badness", for sky darkening and UI colour.
func severity() -> float:
	var s := clampf(gust_speed / 20.0, 0.0, 1.0) * 0.4
	s += clampf(rain_mm_h / 15.0, 0.0, 1.0) * 0.3
	s += cloud_cover * 0.1
	if thunderstorm:
		s += 0.3
	return clampf(s, 0.0, 1.0)


## Short text like "Thunderstorm, 9 m/s W, gusts 19, 18 mm/h rain".
func describe() -> String:
	var parts := PackedStringArray([condition_text()])
	parts.append("wind %.0f m/s %s" % [wind_speed, compass(wind_dir_deg)])
	if gust_speed > wind_speed + 0.5:
		parts.append("gusts %.0f" % gust_speed)
	if is_raining():
		parts.append("rain %.1f mm/h" % rain_mm_h)
	parts.append("%.0f°C" % temperature_c)
	return ", ".join(parts)


func condition_text() -> String:
	if thunderstorm:
		return "Thunderstorm"
	if rain_mm_h >= 8.0:
		return "Heavy rain"
	if is_raining():
		return "Rain"
	if wind_speed >= 10.0:
		return "Strong wind"
	if cloud_cover >= 0.8:
		return "Overcast"
	if cloud_cover >= 0.35:
		return "Partly cloudy"
	return "Clear"


static func compass(deg: float) -> String:
	const NAMES := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	return NAMES[int(round(fposmod(deg, 360.0) / 45.0)) % 8]
