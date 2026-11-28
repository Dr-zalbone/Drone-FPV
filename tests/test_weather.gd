extends SceneTree
## Headless weather tests. No network calls. Run:
##   godot --headless --path . --script res://tests/test_weather.gd

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_test_parse_full()
	_test_parse_codes()
	_test_parse_missing()
	_test_wind_direction()
	_test_height_factor()
	_test_gust()
	_test_zero_wind()
	_test_thunderstorm_downdraft()
	_test_drag()
	_test_rain_drag()
	_test_lightning()
	_test_roll_lightning()
	_test_gust_label()
	_test_cities()
	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)


func near(a: float, b: float, eps := 0.001) -> bool:
	return absf(a - b) <= eps


func _sample_reply() -> Dictionary:
	return {
		"latitude": 32.125,
		"longitude": 34.875,
		"generationtime_ms": 0.042,
		"utc_offset_seconds": 0,
		"timezone": "GMT",
		"timezone_abbreviation": "GMT",
		"elevation": 22.0,
		"current_units": {"time": "iso8601", "interval": "seconds", "temperature_2m": "°C", "wind_speed_10m": "m/s"},
		"current": {
			"time": "2026-11-28T12:00",
			"interval": 900,
			"temperature_2m": 21.3,
			"precipitation": 0.4,
			"rain": 0.2,
			"showers": 0.0,
			"weather_code": 61,
			"cloud_cover": 87,
			"wind_speed_10m": 6.8,
			"wind_direction_10m": 290,
			"wind_gusts_10m": 11.2,
			"visibility": 15000,
		},
	}


func _parse_code(code: int, precip: float, rain := 0.0, showers := 0.0) -> WeatherState:
	var data := {"current": {
		"weather_code": code,
		"precipitation": precip,
		"rain": rain,
		"showers": showers,
		"wind_speed_10m": 5.0,
		"wind_gusts_10m": 9.0,
	}}
	return WeatherService.parse_open_meteo(data, "Test")


func _test_parse_full() -> void:
	var w := WeatherService.parse_open_meteo(_sample_reply(), "Tel Aviv, Israel")
	check(near(w.wind_speed, 6.8), "parse wind_speed")
	check(near(w.wind_dir_deg, 290.0), "parse wind_dir")
	check(near(w.gust_speed, 11.2), "parse gust")
	check(near(w.rain_mm_h, 0.4), "parse rain = max(precip, rain+showers)")
	check(near(w.cloud_cover, 0.87), "parse cloud percent -> 0..1")
	check(w.weather_code == 61, "parse weather_code")
	check(near(w.temperature_c, 21.3), "parse temperature")
	check(near(w.visibility_m, 15000.0), "parse visibility")
	check(not w.thunderstorm, "parse code 61 not thunderstorm")
	check(w.source == "live", "parse source live")
	check(w.location_name == "Tel Aviv, Israel", "parse location name")


func _test_parse_codes() -> void:
	for code in [95, 96, 99]:
		var s := _parse_code(code, 0.0)
		check(s.thunderstorm and near(s.rain_mm_h, 4.0), "storm code %d -> thunder, rain 4" % code)
	check(not _parse_code(2, 0.0).thunderstorm, "code 2 not thunderstorm")
	check(near(_parse_code(95, 10.0).rain_mm_h, 10.0), "storm keeps rain >= 2")
	check(near(_parse_code(63, 0.0).rain_mm_h, 1.0), "rain code 63 with 0 rain -> 1.0")
	check(near(_parse_code(80, 0.0).rain_mm_h, 1.0), "shower code 80 with 0 rain -> 1.0")
	check(near(_parse_code(3, 0.0).rain_mm_h, 0.0), "overcast code 3 stays dry")
	check(near(_parse_code(61, 0.0, 0.5).rain_mm_h, 0.5), "rain field used when precip 0")
	check(near(_parse_code(61, 0.0, 0.0, 3.0).rain_mm_h, 3.0), "showers counted in rain")
	check(near(_parse_code(61, 6.0, 1.0, 1.0).rain_mm_h, 6.0), "precip wins when larger")
	var gust_fix := WeatherService.parse_open_meteo({"current": {"wind_speed_10m": 8.0, "wind_gusts_10m": 5.0}})
	check(near(gust_fix.gust_speed, 8.0), "gust >= wind")


func _test_parse_missing() -> void:
	var empty := WeatherService.parse_open_meteo({})
	check(near(empty.wind_speed, 0.0) and near(empty.gust_speed, 0.0), "no current -> calm")
	check(empty.source == "live", "no current -> source live")
	check(not empty.thunderstorm and near(empty.rain_mm_h, 0.0), "no current -> dry, no storm")
	var bare := WeatherService.parse_open_meteo({"current": {}}, "Bare")
	check(near(bare.visibility_m, 20000.0), "missing visibility -> 20000")
	check(near(bare.temperature_c, 18.0), "missing temperature -> 18")
	check(bare.location_name == "Bare", "location kept without current keys")
	var nulls := WeatherService.parse_open_meteo({"current": {"wind_speed_10m": null}})
	check(near(nulls.wind_speed, 0.0), "null wind -> 0 without crash")
	var bad := WeatherService.parse_open_meteo({"current": "oops"})
	check(bad.source == "live" and near(bad.wind_speed, 0.0), "non-dict current -> clear live state")


func _test_wind_direction() -> void:
	var w := WeatherState.new()
	w.wind_speed = 5.0
	w.gust_speed = 5.0
	w.wind_dir_deg = 0.0
	var from_north := WeatherPhysics.wind_at(w, 0.0, 10.0)
	check(near(from_north.x, 0.0) and from_north.z > 0.0, "wind from north blows +Z")
	check(near(from_north.z, 5.0), "wind speed 5 from north")
	w.wind_dir_deg = 270.0
	var from_west := WeatherPhysics.wind_at(w, 0.0, 10.0)
	check(from_west.x > 0.0 and near(from_west.z, 0.0), "wind from west blows +X")
	w.wind_dir_deg = 90.0
	check(WeatherPhysics.wind_at(w, 0.0, 10.0).x < 0.0, "wind from east blows -X")


func _test_height_factor() -> void:
	check(near(WeatherPhysics.height_factor(10.0), 1.0), "height_factor(10) = 1")
	check(WeatherPhysics.height_factor(80.0) > WeatherPhysics.height_factor(10.0), "wind grows with height")
	check(near(WeatherPhysics.height_factor(0.0), WeatherPhysics.height_factor(1.0)), "height clamped low at 1")
	check(near(WeatherPhysics.height_factor(-50.0), WeatherPhysics.height_factor(1.0)), "negative height clamped")
	check(near(WeatherPhysics.height_factor(1000.0), WeatherPhysics.height_factor(400.0)), "height clamped high at 400")
	check(WeatherPhysics.height_factor(5.0) < 1.0, "below 10 m is weaker")


func _test_gust() -> void:
	var w := WeatherState.new()
	w.wind_speed = 6.0
	w.gust_speed = 12.0
	var lo := 1.0
	var hi := 0.0
	var t := 0.0
	while t < 600.0:
		var g := WeatherPhysics.gust_factor(w, t)
		lo = minf(lo, g)
		hi = maxf(hi, g)
		t += 0.1
	check(lo >= 0.0 and hi <= 1.0, "gust_factor in [0,1] (lo %f hi %f)" % [lo, hi])
	check(hi > 0.5, "gust_factor reaches > 0.5 (max %f)" % hi)
	check(lo < 0.1, "gust_factor drops near 0 between gusts")
	check(WeatherPhysics.gust_factor(w, 3.0) == WeatherPhysics.gust_factor(w, 3.0), "gust_factor deterministic")
	var calm_gust := WeatherState.new()
	calm_gust.wind_speed = 6.0
	calm_gust.gust_speed = 6.0
	check(WeatherPhysics.gust_factor(calm_gust, 5.0) == 0.0, "no gust -> factor 0")
	var storm := WeatherState.preset(WeatherState.Preset.WINDY)
	var peak_speed := 0.0
	var max_speed := 0.0
	t = 0.0
	while t < 300.0:
		var air := WeatherPhysics.wind_at(storm, t, 10.0)
		var horiz := Vector2(air.x, air.z).length()
		max_speed = maxf(max_speed, horiz)
		peak_speed = maxf(peak_speed, horiz)
		t += 0.1
	check(max_speed <= storm.gust_speed + 0.001, "wind at 10 m never exceeds gust speed")
	check(max_speed > storm.wind_speed + 1.0, "wind reaches above mean in gusts")


func _test_zero_wind() -> void:
	var clear := WeatherState.preset(WeatherState.Preset.CLEAR)
	check(WeatherPhysics.wind_at(clear, 5.0, 10.0) == Vector3.ZERO, "calm -> zero wind vector")
	check(WeatherPhysics.wind_at(clear, 5.0, 300.0) == Vector3.ZERO, "calm at altitude -> zero")


func _test_thunderstorm_downdraft() -> void:
	var storm := WeatherState.preset(WeatherState.Preset.THUNDERSTORM)
	var min_y := 0.0
	var max_y := -10.0
	var t := 0.0
	while t < 23.0:
		var y := WeatherPhysics.wind_at(storm, t, 10.0).y
		min_y = minf(min_y, y)
		max_y = maxf(max_y, y)
		t += 0.05
	check(min_y >= -2.0001 and max_y <= 0.0001, "downdraft within [-2, 0] m/s")
	check(min_y < -1.5, "downdraft reaches strong values")
	var no_storm := WeatherState.preset(WeatherState.Preset.WINDY)
	check(WeatherPhysics.wind_at(no_storm, 3.0, 10.0).y == 0.0, "no downdraft outside storms")


func _test_drag() -> void:
	var f := WeatherPhysics.drag_force(Vector3(10, 0, 0), Vector3.ZERO, 0.5)
	check(near(f.x, 33.6875, 0.001) and near(f.y, 0.0) and near(f.z, 0.0), "drag magnitude 33.69 N (%s)" % f)
	var rel := Vector3(3, 1, -4)
	var g := WeatherPhysics.drag_force(Vector3(0, 0, 0), rel * -1.0, 0.2)
	check(g.normalized().dot(rel.normalized()) > 0.9999, "drag direction equals relative velocity")
	check(WeatherPhysics.drag_force(Vector3(4, 0, 2), Vector3(4, 0, 2), 0.3) == Vector3.ZERO, "moving with the air -> no drag")
	var h := WeatherPhysics.drag_force(Vector3(0, 0, 0), Vector3(0, 0, -5), 0.3)
	check(h.z > 0.0, "drag opposes motion")


func _test_rain_drag() -> void:
	var dry := WeatherState.preset(WeatherState.Preset.CLEAR)
	check(near(WeatherPhysics.rain_drag_factor(dry), 1.0), "dry drag factor 1")
	var light := WeatherState.new()
	light.rain_mm_h = 15.0
	check(near(WeatherPhysics.rain_drag_factor(light), 1.075), "15 mm/h -> 1.075")
	var heavy := WeatherState.new()
	heavy.rain_mm_h = 30.0
	check(near(WeatherPhysics.rain_drag_factor(heavy), 1.15), "30 mm/h -> 1.15")
	var cloudburst := WeatherState.new()
	cloudburst.rain_mm_h = 100.0
	check(near(WeatherPhysics.rain_drag_factor(cloudburst), 1.15), "clamped at 1.15")


func _test_lightning() -> void:
	var storm := WeatherState.preset(WeatherState.Preset.THUNDERSTORM)
	var clear := WeatherState.preset(WeatherState.Preset.CLEAR)
	check(WeatherPhysics.lightning_rate(clear, 200.0) == 0.0, "no lightning outside storms")
	check(WeatherPhysics.lightning_rate(storm, 30.0) == 0.0, "no lightning below 60 m")
	check(WeatherPhysics.lightning_rate(storm, 59.9) == 0.0, "no lightning just below 60 m")
	check(near(WeatherPhysics.lightning_rate(storm, 60.0), 0.004, 0.000001), "min rate at 60 m")
	check(WeatherPhysics.lightning_rate(storm, 100.0) > 0.004, "positive above 60 m")
	check(near(WeatherPhysics.lightning_rate(storm, 130.0), 0.017, 0.000001), "linear midpoint at 130 m")
	check(near(WeatherPhysics.lightning_rate(storm, 200.0), 0.03, 0.000001), "max rate at 200 m")
	check(near(WeatherPhysics.lightning_rate(storm, 500.0), 0.03, 0.000001), "max rate clamped above 200 m")
	check(WeatherPhysics.lightning_rate(storm, 100.0) < WeatherPhysics.lightning_rate(storm, 150.0), "rate rises with height")


func _test_roll_lightning() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var storm := WeatherState.preset(WeatherState.Preset.THUNDERSTORM)
	var hits := 0
	for _i in 10000:
		if WeatherPhysics.roll_lightning(rng, storm, 200.0, 1.0):
			hits += 1
	var frac := float(hits) / 10000.0
	var expected := 1.0 - exp(-0.03)
	check(absf(frac - expected) <= 0.01, "lightning hit fraction %f near %f" % [frac, expected])
	var none := 0
	for _i in 1000:
		if WeatherPhysics.roll_lightning(rng, storm, 30.0, 1.0):
			none += 1
	check(none == 0, "no strikes below 60 m")


func _test_gust_label() -> void:
	var w := WeatherState.new()
	w.wind_speed = 7.2
	w.gust_speed = 7.2
	w.wind_dir_deg = 270.0
	check(WeatherPhysics.gust_label(w, 0.0, 10.0) == "Wind 7.2 m/s W", "label %s" % WeatherPhysics.gust_label(w, 0.0, 10.0))


func _test_cities() -> void:
	check(WeatherService.CITIES.size() >= 10, "at least 10 cities")
	var ok := true
	for city in WeatherService.CITIES:
		if not (city.has("name") and city.has("lat") and city.has("lon")):
			ok = false
		elif absf(float(city["lat"])) > 90.0 or absf(float(city["lon"])) > 180.0:
			ok = false
	check(ok, "every city has name, valid lat and lon")
