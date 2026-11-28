extends SceneTree
## Headless tests for WeatherFx. Run:
##   godot --headless --path . --script res://tests/test_weather_fx.gd

const ORIG_SUN := 1.1
const ORIG_TOP := Color(0.32, 0.52, 0.85)
const ORIG_HORIZON := Color(0.72, 0.8, 0.9)

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_test_pure_helpers()
	_test_thunder_stream()
	await _test_apply_before_setup()
	var scene := _make_scene()
	var env: Environment = scene[0]
	var sun: DirectionalLight3D = scene[1]
	var sky_mat: ProceduralSkyMaterial = scene[2]
	var fx: WeatherFx = scene[3]
	await _test_storm_and_clear(sun, sky_mat, fx)
	await _test_strike(fx)
	await _test_reset(sun, sky_mat, fx)
	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)


func _make_scene() -> Array:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = ORIG_TOP
	sky_mat.sky_horizon_color = ORIG_HORIZON
	sky_mat.ground_horizon_color = ORIG_HORIZON
	sky_mat.ground_bottom_color = Color(0.5, 0.5, 0.6)
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_energy = 0.8
	env.fog_enabled = true
	env.fog_light_color = ORIG_HORIZON
	env.fog_density = 0.002
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = ORIG_SUN
	sun.light_color = Color(1.0, 0.97, 0.9)
	root.add_child(sun)
	var target := Node3D.new()
	root.add_child(target)
	var fx := WeatherFx.new()
	fx.follow_target = target
	root.add_child(fx)
	fx.setup(env, sun)
	return [env, sun, sky_mat, fx]


func _bolt_count(fx: Node) -> int:
	var n := 0
	for c in fx.get_children():
		if String(c.name).begins_with("Bolt"):
			n += 1
	return n


func _rain_node(fx: WeatherFx) -> CPUParticles3D:
	return fx.get_node("Rain") as CPUParticles3D


func _test_pure_helpers() -> void:
	check(WeatherFx.rain_amount(0.0) == 0, "rain_amount(0) == 0")
	var a := WeatherFx.rain_amount(1.0)
	var b := WeatherFx.rain_amount(4.0)
	var c := WeatherFx.rain_amount(8.0)
	check(a == 150, "rain_amount(1 mm/h) == 150, got %d" % a)
	check(a < b and b < c, "rain_amount monotonic: %d %d %d" % [a, b, c])
	check(WeatherFx.rain_amount(100.0) == 900, "rain_amount capped at 900")
	check(WeatherFx.rain_amount(1000.0) == 900, "rain_amount stays capped")
	check(WeatherFx.rain_amount(0.02) == 0, "drizzle below threshold is dry")
	var tests_ok := true
	for mm in [0.1, 0.5, 2.0, 6.0, 18.0, 30.0]:
		var n := WeatherFx.rain_amount(mm)
		if n < 0 or n > 900:
			tests_ok = false
	check(tests_ok, "rain_amount always within 0..900")

	var base := Color(0.32, 0.52, 0.85)
	check(WeatherFx.storm_tint(base, 0.0) == base, "storm_tint(c, 0) == c")
	var dark := WeatherFx.storm_tint(base, 1.0)
	check(dark.get_luminance() < base.get_luminance(), "storm_tint(c, 1) darker")
	check(WeatherFx.storm_tint(base, 0.5).get_luminance() < base.get_luminance(), "storm_tint(c, 0.5) darker")
	check(WeatherFx.storm_tint(base, 1.0) != WeatherFx.storm_tint(base, 0.5), "storm_tint grows with severity")


func _test_thunder_stream() -> void:
	var s := WeatherFx.thunder_stream()
	check(s != null, "thunder stream created")
	check(s.mix_rate == 22050, "thunder mix rate 22050")
	check(s.format == AudioStreamWAV.FORMAT_16_BITS, "thunder 16-bit")
	check(not s.stereo, "thunder mono")
	check(s.data.size() == 22050 * 2 * 5 / 2, "thunder 2.5 s of 16-bit PCM, got %d bytes" % s.data.size())
	check(WeatherFx.thunder_stream() == s, "thunder stream cached")
	var nonzero := 0
	for i in range(0, s.data.size(), 2000):
		if s.data[i] != 0 or s.data[i + 1] != 0:
			nonzero += 1
	check(nonzero > 10, "thunder has audible samples")


func _test_apply_before_setup() -> void:
	var fx := WeatherFx.new()
	root.add_child(fx)
	fx.apply(WeatherState.preset(WeatherState.Preset.THUNDERSTORM))
	await process_frame
	await process_frame
	fx.strike(Vector3(10, 0, 10))
	await process_frame
	check(fx.get_node("Rain") != null, "apply before setup: rain exists, no crash")
	fx.reset()
	var bare := WeatherFx.new()
	root.add_child(bare)
	bare.setup(null, null)
	bare.apply(WeatherState.preset(WeatherState.Preset.THUNDERSTORM))
	await process_frame
	check(true, "setup(null, null) and apply survive")
	fx.queue_free()
	bare.queue_free()


func _test_storm_and_clear(sun: DirectionalLight3D, sky_mat: ProceduralSkyMaterial, fx: WeatherFx) -> void:
	fx.apply(WeatherState.preset(WeatherState.Preset.THUNDERSTORM))
	check(sun.light_energy < ORIG_SUN - 0.3, "thunderstorm dims sun: %f" % sun.light_energy)
	check(sun.light_energy > 0.2, "sun not black in storm")
	check(sky_mat.sky_top_color.get_luminance() < ORIG_TOP.get_luminance(), "storm darkens sky top")
	var rain := _rain_node(fx)
	check(rain.emitting, "storm: rain emitting")
	check(rain.amount == 900, "storm: rain at cap, got %d" % rain.amount)
	check(not rain.local_coords, "rain uses global coords")

	fx.apply(WeatherState.preset(WeatherState.Preset.CLEAR))
	check(absf(sun.light_energy - ORIG_SUN) < 0.000001, "clear restores sun energy")
	check(sky_mat.sky_top_color == ORIG_TOP, "clear restores sky top exactly")
	check(sky_mat.sky_horizon_color == ORIG_HORIZON, "clear restores sky horizon exactly")
	check(not rain.emitting, "clear: rain stopped")


func _test_strike(fx: WeatherFx) -> void:
	var counter := [0]
	var strengths := [0.0]
	var cb := func(s: float) -> void:
		counter[0] += 1
		strengths[0] = s
	fx.flashed.connect(cb)
	var before := _bolt_count(fx)
	fx.strike(Vector3(50, 0, 50))
	check(_bolt_count(fx) > before, "strike creates bolt nodes")
	check(counter[0] == 1, "strike emits flashed once")
	check(is_equal_approx(strengths[0], 1.0), "strike flashed(1.0)")
	fx.flashed.disconnect(cb)

	await create_timer(1.0).timeout
	check(_bolt_count(fx) == before, "bolt nodes freed after 1 s")


func _test_reset(sun: DirectionalLight3D, sky_mat: ProceduralSkyMaterial, fx: WeatherFx) -> void:
	fx.apply(WeatherState.preset(WeatherState.Preset.THUNDERSTORM))
	check(sun.light_energy < ORIG_SUN, "storm applied before reset")
	fx.reset()
	check(absf(sun.light_energy - ORIG_SUN) < 0.000001, "reset restores sun energy")
	check(sky_mat.sky_top_color == ORIG_TOP, "reset restores sky top")
	check(not _rain_node(fx).emitting, "reset stops rain")
	fx.apply(WeatherState.preset(WeatherState.Preset.RAIN))
	check(_rain_node(fx).emitting and _rain_node(fx).amount == 150 * 6, "rain preset: 6 mm/h -> 900 capped by rain_amount, got %d" % _rain_node(fx).amount)
	fx.reset()
	fx.queue_free()
