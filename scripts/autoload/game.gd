extends Node
## Global game state and settings (autoload "Game").

signal view_mode_changed(mode: int)
signal flight_mode_changed(mode: int)
signal quality_changed
## Weather selection or live data changed (main applies it to the world).
signal weather_changed
## Live weather fetch finished: ok, message for the menu.
signal weather_status(ok: bool, text: String)

const MAP_MANIFEST := "res://assets/maps/manifest.json"
const CREDITS_FILE := "res://assets/credits.json"
const SETTINGS_FILE := "user://settings.cfg"

const VM := GameEnums.ViewMode
const WP := WeatherState.Preset

## Real-world coordinates of the scanned maps, for live weather.
const MAP_LOCATIONS := {
	"castle_of_loarre": {"name": "Loarre, Spain", "lat": 42.3256, "lon": -0.6117},
	"eze_village_france": {"name": "Eze, France", "lat": 43.7275, "lon": 7.3617},
	"leipzig_industrial_area": {"name": "Leipzig, Germany", "lat": 51.3397, "lon": 12.3731},
	"new_york_city_manhattan": {"name": "Manhattan, New York", "lat": 40.758, "lon": -73.9855},
	"osaka_downtown": {"name": "Osaka, Japan", "lat": 34.6937, "lon": 135.5023},
	"monastery_of_batalha": {"name": "Batalha, Portugal", "lat": 39.6593, "lon": -8.8256},
	"kokura_castle": {"name": "Kitakyushu, Japan", "lat": 33.8847, "lon": 130.8742},
}

var maps: Array[Dictionary] = []
var credits: Array[Dictionary] = []

var selected_map := 0
var selected_drone: StringName = &"mini5pro"
var view_mode: int = VM.THIRD_PERSON
var flight_mode: int = GameEnums.FlightMode.NORMAL
## FPV local view also follows drone pitch/roll (real goggles feel, less comfortable).
var fpv_follow_attitude := false
## Show the speed/altitude read-out at the bottom of the view (Hud).
var show_flight_data := true
var is_vr := false
var quality: int = GameEnums.Quality.MEDIUM
## Weather preset (WeatherState.Preset). LIVE uses live_weather.
var weather_preset: int = WP.CLEAR
## Live weather place: -1 = the map's real location (if it has one),
## otherwise an index into WeatherService.CITIES.
var weather_place := -1
var live_weather: WeatherState
## Built-in Valley Town: ring time-trial on/off.
var mission_enabled := true
var weather_service: WeatherService


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	maps = _load_json_array(MAP_MANIFEST)
	maps.append({"id": "test_field", "title": "Valley Town (built-in)", "scene": "", "surround": "ground"})
	credits = _load_json_array(CREDITS_FILE)
	weather_service = WeatherService.new()
	weather_service.name = "WeatherService"
	add_child(weather_service)
	weather_service.fetched.connect(_on_weather_fetched)
	weather_service.failed.connect(func(reason: String) -> void:
		weather_status.emit(false, "Could not get live weather: " + reason))
	_load_settings()


## Shown on the main menu. Bump application/config/version in project.godot
## with every change you hand over for testing.
func version_text() -> String:
	return "v" + str(ProjectSettings.get_setting("application/config/version", "?"))


func drone_spec() -> DroneSpec:
	return DroneCatalog.get_spec(selected_drone)


func current_map() -> Dictionary:
	if maps.is_empty():
		return {}
	return maps[clampi(selected_map, 0, maps.size() - 1)]


func set_drone(id: StringName) -> void:
	selected_drone = id
	var spec := drone_spec()
	if not spec.has_mode(flight_mode):
		flight_mode = spec.default_mode()
	if view_mode == VM.FLYER and not spec.allows_flyer:
		view_mode = VM.THIRD_PERSON


func available_views() -> Array[int]:
	var views: Array[int] = [VM.FPV, VM.THIRD_PERSON]
	if drone_spec().allows_flyer:
		views.append(VM.FLYER)
	return views


func set_view_mode(mode: int) -> void:
	if mode not in available_views():
		return
	view_mode = mode
	view_mode_changed.emit(mode)


func cycle_view_mode() -> void:
	var views := available_views()
	set_view_mode(views[(views.find(view_mode) + 1) % views.size()])


func set_flight_mode(mode: int) -> void:
	if not drone_spec().has_mode(mode):
		return
	flight_mode = mode
	flight_mode_changed.emit(mode)


func cycle_flight_mode() -> void:
	set_flight_mode(drone_spec().next_mode(flight_mode))


func quality_settings() -> Dictionary:
	return GameEnums.QUALITY_SETTINGS[quality]


func cycle_quality(dir := 1) -> void:
	quality = posmod(quality + dir, GameEnums.QUALITY_NAMES.size())
	quality_changed.emit()


# --------------------------------------------------------------------------
# Weather
# --------------------------------------------------------------------------
## The weather to fly in now. LIVE without data yet falls back to clear.
func current_weather() -> WeatherState:
	if weather_preset == WP.LIVE:
		return live_weather if live_weather else WeatherState.preset(WP.CLEAR)
	return WeatherState.preset(weather_preset)


func cycle_weather(dir := 1) -> void:
	weather_preset = posmod(weather_preset + dir, WeatherState.PRESET_NAMES.size())
	if weather_preset == WP.LIVE and live_weather == null:
		fetch_live_weather()
	weather_changed.emit()


## Places to pick from: the map's own location first (when known), then cities.
func weather_places() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var loc: Dictionary = MAP_LOCATIONS.get(current_map().get("id", ""), {})
	if not loc.is_empty():
		var here := loc.duplicate()
		here["name"] = "Map location (%s)" % loc.name
		out.append(here)
	out.append_array(WeatherService.CITIES)
	return out


func current_place() -> Dictionary:
	var places := weather_places()
	var has_map := MAP_LOCATIONS.has(current_map().get("id", ""))
	var i := weather_place
	if i < 0:
		i = 0
	elif has_map:
		i += 1
	return places[clampi(i, 0, places.size() - 1)]


func cycle_weather_place(dir := 1) -> void:
	var count := WeatherService.CITIES.size()
	var has_map := MAP_LOCATIONS.has(current_map().get("id", ""))
	var lo := -1 if has_map else 0
	var i := maxi(weather_place, lo) + dir
	if i >= count:
		i = lo
	elif i < lo:
		i = count - 1
	weather_place = i
	live_weather = null


func fetch_live_weather() -> void:
	var p := current_place()
	weather_status.emit(true, "Fetching weather for %s..." % p.name)
	weather_service.fetch(p.lat, p.lon, p.name)


func _on_weather_fetched(state: WeatherState) -> void:
	live_weather = state
	weather_status.emit(true, "%s: %s" % [state.location_name, state.describe()])
	if weather_preset == WP.LIVE:
		weather_changed.emit()


func credits_text() -> String:
	var lines: PackedStringArray = []
	var sections := {"map": "Worlds", "drone": "Drones", "pilot": "Pilot"}
	for kind: String in sections:
		var entries := credits.filter(func(c: Dictionary) -> bool: return c.get("kind") == kind)
		if entries.is_empty():
			continue
		lines.append("[b]%s[/b]" % sections[kind])
		for c: Dictionary in entries:
			lines.append("  " + Attribution.format_line(c))
		lines.append("")
	lines.append("[b]Licences[/b]")
	lines.append("  3D models are used under their creators' Sketchfab licences (shown above),")
	lines.append("  converted and split into chunks for VR. CC BY-SA works stay under CC BY-SA.")
	lines.append("  Valley Town and drones without an imported model are built in code.")
	lines.append("")
	lines.append("Made with Godot Engine (godotengine.org/license).")
	return "\n".join(lines)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "map", selected_map)
	cfg.set_value("game", "drone", String(selected_drone))
	cfg.set_value("game", "view", view_mode)
	cfg.set_value("game", "flight", flight_mode)
	cfg.set_value("game", "quality", quality)
	cfg.set_value("view", "fpv_attitude", fpv_follow_attitude)
	cfg.set_value("view", "flight_data", show_flight_data)
	cfg.set_value("weather", "preset", weather_preset)
	cfg.set_value("weather", "place", weather_place)
	cfg.set_value("game", "mission", mission_enabled)
	cfg.save(SETTINGS_FILE)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_FILE) != OK:
		return
	selected_map = cfg.get_value("game", "map", selected_map)
	var drone := StringName(cfg.get_value("game", "drone", String(selected_drone)))
	if drone in DroneCatalog.ORDER:
		selected_drone = drone
	view_mode = cfg.get_value("game", "view", view_mode)
	flight_mode = cfg.get_value("game", "flight", flight_mode)
	quality = clampi(cfg.get_value("game", "quality", quality), 0, GameEnums.QUALITY_NAMES.size() - 1)
	fpv_follow_attitude = cfg.get_value("view", "fpv_attitude", fpv_follow_attitude)
	show_flight_data = cfg.get_value("view", "flight_data", show_flight_data)
	weather_preset = clampi(cfg.get_value("weather", "preset", weather_preset), 0, WeatherState.PRESET_NAMES.size() - 1)
	weather_place = cfg.get_value("weather", "place", weather_place)
	mission_enabled = cfg.get_value("game", "mission", mission_enabled)
	set_drone(selected_drone)


static func _load_json_array(path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(path):
		return out
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Array:
		for item: Variant in data:
			if item is Dictionary:
				out.append(item)
	return out
