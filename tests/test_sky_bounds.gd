extends SceneTree
## Sky (SkyLook) and map boundary (fog bank + out-of-bounds warning), unit
## level and in the main scene on Valley Town.
##   godot --headless --path . --script res://tests/test_sky_bounds.gd

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)


func _run() -> void:
	await process_frame
	_test_sky_look()
	_test_boundary_math()
	await _test_in_game()
	print("test_sky_bounds: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_sky_look() -> void:
	var sky := SkyLook.new()
	check(sky.shader != null and sky.shader.get_mode() == Shader.MODE_SKY, "sky shader loads as a sky shader")
	check(sky.get_shader_parameter(&"noise") is NoiseTexture2D, "noise texture bound")
	sky.set(&"sky_top_color", Color.RED)
	check(sky.get(&"sky_top_color") == Color.RED, "set()/get() like ProceduralSkyMaterial")
	check(sky.get_shader_parameter(&"sky_top_color") == Color.RED, "colour reaches the shader")
	sky.cloud_coverage = 3.0
	check(sky.get_shader_parameter(&"cloud_coverage") == 1.0, "coverage clamped")
	check(is_equal_approx(SkyLook.coverage_for(0.0), SkyLook.CLEAR_COVERAGE), "clear sky keeps a few clouds")
	check(is_equal_approx(SkyLook.coverage_for(1.0), 1.0), "storm = overcast")
	check(SkyLook.coverage_for(0.3) < SkyLook.coverage_for(0.6), "coverage grows with cloud cover")
	var env_nodes := WorldBuilder.make_environment()
	var env: Environment = (env_nodes[0] as WorldEnvironment).environment
	check(env.sky.sky_material is SkyLook, "environment uses SkyLook")
	var sun := env_nodes[1] as DirectionalLight3D
	check(sun.rotation_degrees.x > -40.0, "sun low enough to be seen")
	WorldBuilder.apply_sky(env, sun, true)
	check((env.sky.sky_material as SkyLook).night == 1.0 and (env.sky.sky_material as SkyLook).sun_angle_max == 0.0, "night: no sun, dim clouds")
	# Weather tints the shader sky and restores it.
	var fx := WeatherFx.new()
	root.add_child(fx)
	WorldBuilder.apply_sky(env, sun, false)
	fx.setup(env, sun)
	var storm := WeatherState.preset(WeatherState.Preset.THUNDERSTORM)
	fx.apply(storm)
	var mat := env.sky.sky_material as SkyLook
	check(mat.storm > 0.5 and mat.cloud_coverage > 0.95, "storm: grey overcast")
	check(mat.sky_top_color.get_luminance() < WorldBuilder.DAY_SKY_TOP.get_luminance(), "storm darkens the sky")
	fx.reset()
	check(mat.storm == 0.0 and mat.sky_top_color == WorldBuilder.DAY_SKY_TOP, "reset restores the sky")
	check(is_equal_approx(mat.cloud_coverage, SkyLook.CLEAR_COVERAGE), "reset restores clear clouds")
	fx.queue_free()
	for n in env_nodes:
		n.free()


func _test_boundary_math() -> void:
	check(is_equal_approx(MapBoundary.superellipse_r(0, 0, 10, 20), 0.0), "centre r = 0")
	check(is_equal_approx(MapBoundary.superellipse_r(10, 0, 10, 20), 1.0), "edge on x")
	check(is_equal_approx(MapBoundary.superellipse_r(0, -20, 10, 20), 1.0), "edge on z")
	check(MapBoundary.superellipse_r(9, 18, 10, 20) > 1.0, "corner of the box is outside")
	check(MapBoundary.superellipse_r(8, 16, 10, 20) < 1.0, "near corner inside")
	check(MapBoundary.next_out_state(1.01, false, false), "goes out past the edge")
	check(not MapBoundary.next_out_state(0.99, false, false), "inside stays in")
	check(MapBoundary.next_out_state(0.99, false, true), "hysteresis: still out just inside")
	check(not MapBoundary.next_out_state(0.9, false, true), "back in well inside")
	check(MapBoundary.next_out_state(0.1, true, false), "above ceiling is out")
	var b := MapBoundary.build(AABB(Vector3(-100, 0, -50), Vector3(200, 30, 100)), 0.0)
	check(b.half.x > 100.0 and b.half.y > 50.0, "boundary encloses the footprint")
	check(b.outside_by(Vector3(0, 10, 0)) == 0.0, "inside: 0 m")
	var out := b.outside_by(Vector3(b.half.x + 40.0, 10, 0))
	check(absf(out - 40.0) < 1.0, "40 m out on x: %.1f" % out)
	check(absf(b.outside_by(Vector3(0, b.ceiling + 25.0, 0)) - 25.0) < 0.01, "25 m above ceiling")
	var mi := b.get_node("EdgeFog") as MeshInstance3D
	check(mi.mesh.get_surface_count() == 1 and mi.get_aabb().size.y > 40.0, "fog bank mesh built")
	b.free()


func _test_in_game() -> void:
	var game: Node = root.get_node("Game")
	game.selected_map = game.maps.size() - 1  # Valley Town (built-in)
	game.mission_enabled = false
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main._start_game()
	while main.state != main.State.PLAYING:
		await process_frame
	var boundary: MapBoundary = main._boundary
	check(boundary != null and boundary.is_inside_tree(), "boundary added to the map")
	var drone: Node3D = main._drone
	check(boundary.outside_by(drone.global_position) == 0.0, "drone starts in bounds")
	var sky: SkyLook = main._env.sky.sky_material
	var ground_mat := (main._surround.get_node("SurroundMesh") as MeshInstance3D).material_override as ShaderMaterial
	check(ground_mat.get_shader_parameter(&"haze_color") == sky.ground_horizon_color, "ground fades into the sky's haze")
	check(ground_mat.get_shader_parameter(&"land_color") == sky.ground_bottom_color, "ground fades into the sky's far land")
	check(sky.ground_bottom_color == WorldBuilder.far_land_color("ground", false), "far land colour for a ground map")
	check(is_equal_approx(ground_mat.get_shader_parameter(&"fade_end"), main._env.fog_depth_end), "plane fade matches depth fog")
	var hud: Node = main.rig.hud
	main._check_bounds(0.016)
	check(not main._out_of_bounds, "no warning at spawn")
	drone.global_position = Vector3(boundary.center.x + boundary.half.x + 60.0, drone.global_position.y + 20.0, boundary.center.y)
	main._check_bounds(0.016)
	check(main._out_of_bounds, "out of bounds detected")
	check(hud._toast.visible and String(hud._toast.text).begins_with("OUT OF BOUNDS"), "warning shown: " + String(hud._toast.text))
	drone.global_position = Vector3(boundary.center.x, drone.global_position.y, boundary.center.y)
	main._check_bounds(0.016)
	check(not main._out_of_bounds and String(hud._toast.text) == "Back in bounds", "back in bounds")
	main._exit_to_menu()
	check(main._boundary == null, "boundary cleared on exit")
	main.queue_free()
	await process_frame
