class_name WeatherService
extends Node
## Fetches current weather for a place from Open-Meteo (no API key, only
## latitude/longitude are sent) and turns the reply into a WeatherState.

signal fetched(state: WeatherState)
signal failed(reason: String)

const CITIES: Array[Dictionary] = [
	{"name": "Tel Aviv, Israel", "lat": 32.08, "lon": 34.78},
	{"name": "London, UK", "lat": 51.51, "lon": -0.13},
	{"name": "New York, USA", "lat": 40.71, "lon": -74.01},
	{"name": "Tokyo, Japan", "lat": 35.68, "lon": 139.69},
	{"name": "Reykjavik, Iceland", "lat": 64.15, "lon": -21.94},
	{"name": "Miami, USA", "lat": 25.76, "lon": -80.19},
	{"name": "Mumbai, India", "lat": 19.08, "lon": 72.88},
	{"name": "Sydney, Australia", "lat": -33.87, "lon": 151.21},
	{"name": "Denver, USA", "lat": 39.74, "lon": -104.99},
	{"name": "Cape Town, South Africa", "lat": -33.92, "lon": 18.42},
]

const URL_TEMPLATE := "https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s&current=temperature_2m,precipitation,rain,showers,weather_code,cloud_cover,wind_speed_10m,wind_direction_10m,wind_gusts_10m,visibility&wind_speed_unit=ms"
const TIMEOUT_S := 8.0

var _http: HTTPRequest
var _busy := false
var _place := ""


func _ready() -> void:
	_ensure_http()


## Requests current weather for a point. Ignored while a request is in flight.
func fetch(lat: float, lon: float, place_name := "") -> void:
	if _busy:
		return
	_ensure_http()
	_place = place_name
	var url := URL_TEMPLATE % ["%.4f" % lat, "%.4f" % lon]
	_busy = true
	var err := _http.request(url)
	if err != OK:
		_busy = false
		failed.emit("request error %d" % err)


func _ensure_http() -> void:
	if _http != null:
		return
	_http = HTTPRequest.new()
	_http.timeout = TIMEOUT_S
	_http.request_completed.connect(_on_request_completed)
	add_child(_http)


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	if result != HTTPRequest.RESULT_SUCCESS:
		failed.emit("network error %d" % result)
		return
	if response_code != 200:
		failed.emit("HTTP %d" % response_code)
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		failed.emit("unreadable reply")
		return
	fetched.emit(parse_open_meteo(parsed, _place))


## Builds a WeatherState from an Open-Meteo reply. Missing keys fall back to
## calm defaults; a reply without "current" yields a clear-sky live state.
static func parse_open_meteo(data: Dictionary, place_name := "") -> WeatherState:
	var cur: Variant = data.get("current", null)
	if typeof(cur) != TYPE_DICTIONARY:
		var fallback := WeatherState.preset(WeatherState.Preset.CLEAR)
		fallback.source = "live"
		fallback.location_name = place_name
		return fallback
	var c: Dictionary = cur

	var w := WeatherState.new()
	w.wind_speed = _num(c, "wind_speed_10m", 0.0)
	w.wind_dir_deg = _num(c, "wind_direction_10m", 0.0)
	w.gust_speed = maxf(_num(c, "wind_gusts_10m", w.wind_speed), w.wind_speed)
	w.rain_mm_h = maxf(_num(c, "precipitation", 0.0), _num(c, "rain", 0.0) + _num(c, "showers", 0.0))
	w.cloud_cover = clampf(_num(c, "cloud_cover", 0.0) / 100.0, 0.0, 1.0)
	w.weather_code = int(_num(c, "weather_code", 0.0))
	w.temperature_c = _num(c, "temperature_2m", 18.0)
	w.visibility_m = _num(c, "visibility", 20000.0)
	w.thunderstorm = [95, 96, 99].has(w.weather_code)
	if w.thunderstorm and w.rain_mm_h < 2.0:
		w.rain_mm_h = 4.0
	var is_rain_code := (w.weather_code >= 51 and w.weather_code <= 67) or (w.weather_code >= 80 and w.weather_code <= 82)
	if is_rain_code and w.rain_mm_h <= 0.0:
		w.rain_mm_h = 1.0
	w.source = "live"
	w.location_name = place_name
	return w


## Numeric value from a JSON dictionary, or `fallback` if absent or not a number.
static func _num(c: Dictionary, key: String, fallback: float) -> float:
	var v: Variant = c.get(key, null)
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return float(v)
	return fallback
