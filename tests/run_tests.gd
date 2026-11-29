extends SceneTree
## Headless unit tests. Run:
##   godot --headless --path . --script res://tests/run_tests.gd

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_test_attribution()
	_test_shape_axis()
	_test_drone_catalog()
	_test_desired_velocity()
	_test_target_attitude()
	_test_attitude_correction()
	_test_manual_throttle()
	_test_orbit()
	_test_game_views()
	_test_quality()
	_test_pilot_body()
	_test_map_lod()
	_test_facade_detail()
	_test_unshaded()
	_test_spawn_score()
	_test_valley_terrain()
	await _test_valley_world()
	_test_fpv_look_math()
	await _test_fpv_look_steers()
	await _test_drone_physics()
	_test_drone_models()
	_test_map_scale()
	_test_menu_info()
	_test_game_weather()
	await _test_wind_and_lightning()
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


func _test_attribution() -> void:
	var a := Attribution.parse("cathedral_attribution-patrix_on_sketchfab.glb")
	check(a.title == "Cathedral" and a.author == "patrix" and a.site == "Sketchfab", "attribution cathedral %s" % a)
	var b := Attribution.parse("new_york_city._manhattan_attribiution-truekit_on_sketchfab.glb")
	check(b.title == "New York City Manhattan" and b.author == "truekit", "attribution misspelled %s" % b)
	var c := Attribution.parse("eze_village_-_france_attribution-Azad_Balabanian_on_sketchfab.glb")
	check(c.title == "Eze Village - France" and c.author == "Azad Balabanian", "attribution eze %s" % c)
	check(Attribution.parse("icon.svg").is_empty(), "attribution none")
	var folder := Attribution.parse("lakeside_-_exterior_scene_attribution-aurelien_martel_on_sketchfab")
	check(folder.title == "Lakeside - Exterior Scene" and folder.author == "aurelien martel", "attribution folder %s" % folder)
	var line := Attribution.format_line({"title": "Cathedral", "author": "patrix", "site": "Sketchfab", "license": "CC BY-SA 4.0"})
	check(line == "\"Cathedral\" by patrix (Sketchfab), CC BY-SA 4.0", "credit line with licence: " + line)
	check(not Attribution.format_line({"title": "X"}).contains(", "), "credit line without licence")


func _test_shape_axis() -> void:
	check(FlightMath.shape_axis(0.05) == 0.0, "deadzone")
	check(near(FlightMath.shape_axis(1.0), 1.0), "full deflection")
	check(near(FlightMath.shape_axis(-1.0), -1.0), "full negative")
	check(FlightMath.shape_axis(0.5) < 0.5 and FlightMath.shape_axis(0.5) > 0.0, "expo softens centre")


func _test_drone_catalog() -> void:
	var mini := DroneCatalog.get_spec(&"mini5pro")
	var fpv := DroneCatalog.get_spec(&"dji_fpv")
	var cart := DroneCatalog.get_spec(&"flycart")
	var fm := GameEnums.FlightMode
	check(fpv.flight_modes == [fm.NORMAL, fm.SPORT, fm.MANUAL], "FPV has normal/sport/manual")
	check(not mini.has_mode(fm.MANUAL) and not cart.has_mode(fm.MANUAL), "only FPV has manual")
	check(cart.mass > 10.0 * fpv.mass and fpv.mass > mini.mass, "mass ordering")
	var n := fm.NORMAL
	check(cart.mode_params(n).max_speed < mini.mode_params(n).max_speed, "flycart slower than mini")
	check(fpv.mode_params(fm.SPORT).max_speed > mini.mode_params(fm.SPORT).max_speed, "fpv fastest")
	check(cart.mode_params(n).accel < fpv.mode_params(n).accel, "flycart sluggish")
	check(mini.mode_params(fm.CINE).max_speed < mini.mode_params(n).max_speed, "cine slow")
	check(fpv.allows_flyer and mini.allows_flyer and cart.allows_flyer, "flyer view for every drone")
	check(fpv.next_mode(fm.MANUAL) == fm.NORMAL, "mode cycling wraps")


func _test_desired_velocity() -> void:
	var p := DroneCatalog.get_spec(&"mini5pro").mode_params(GameEnums.FlightMode.NORMAL)
	var fwd := FlightMath.desired_velocity(0.0, 0.0, 1.0, 0.0, p)
	check(near(fwd.z, -10.0) and near(fwd.x, 0.0), "pitch forward -> -Z %s" % fwd)
	var right := FlightMath.desired_velocity(0.0, 1.0, 0.0, 0.0, p)
	check(near(right.x, 10.0), "roll right -> +X")
	var turned := FlightMath.desired_velocity(PI / 2.0, 0.0, 1.0, 0.0, p)
	check(near(turned.x, -10.0, 0.01), "yawed 90 deg left -> forward is -X %s" % turned)
	var up := FlightMath.desired_velocity(0.0, 0.0, 0.0, 1.0, p)
	check(near(up.y, 5.0), "throttle up climbs")
	var diag := FlightMath.desired_velocity(0.0, 1.0, 1.0, 0.0, p)
	check(Vector2(diag.x, diag.z).length() <= 10.001, "diagonal capped")
	var acc := FlightMath.velocity_accel(Vector3.ZERO, Vector3(0, 0, -100), p)
	check(near(Vector2(acc.x, acc.z).length(), p.accel), "accel capped")


func _test_target_attitude() -> void:
	var b := FlightMath.target_attitude(0.0, Vector3(0, 0, -5), 30.0)
	check((-b.z).y < -0.05, "forward accel pitches nose down")
	var r := FlightMath.target_attitude(0.0, Vector3(5, 0, 0), 30.0)
	check(r.x.y < -0.05, "right accel lowers right side")
	var capped := FlightMath.target_attitude(0.0, Vector3(0, 0, -1000), 20.0)
	check(near(acos(capped.y.dot(Vector3.UP)), deg_to_rad(20.0), 0.01), "tilt capped")
	check(near(FlightMath.basis_yaw(Basis(Vector3.UP, 1.2)), 1.2), "basis_yaw round trip")


func _test_attitude_correction() -> void:
	var w := FlightMath.attitude_correction(Basis.IDENTITY, Basis(Vector3.UP, 0.5), 2.0)
	check(near(w.y, 1.0, 0.01), "yaw correction %s" % w)
	check(FlightMath.attitude_correction(Basis.IDENTITY, Basis.IDENTITY, 2.0) == Vector3.ZERO, "no error -> zero")


func _test_manual_throttle() -> void:
	check(near(FlightMath.manual_throttle(0.0, 4.0), 0.25), "centre = hover")
	check(near(FlightMath.manual_throttle(1.0, 4.0), 1.0), "top = max")
	check(near(FlightMath.manual_throttle(-1.0, 4.0), 0.0), "bottom = idle")


func _test_orbit() -> void:
	var target := Vector3(10, 5, 0)
	var p := FlightMath.chase_camera_position(target, 0.0, 3.0)
	check(p.is_equal_approx(Vector3(10, 5, 3)), "chase camera behind a drone facing -Z %s" % p)
	var turned := FlightMath.chase_camera_position(target, PI / 2.0, 3.0)
	check(turned.is_equal_approx(Vector3(13, 5, 0)), "drone turned left: camera swings behind it %s" % turned)


func _test_game_views() -> void:
	var game: Node = root.get_node("Game")
	game.set_drone(&"dji_fpv")
	check(GameEnums.ViewMode.FLYER in game.available_views(), "flyer for FPV drone too")
	check(game.flight_mode in game.drone_spec().flight_modes, "flight mode valid after drone change")
	game.set_drone(&"flycart")
	game.set_flight_mode(GameEnums.FlightMode.MANUAL)
	check(game.flight_mode != GameEnums.FlightMode.MANUAL, "flycart rejects manual")
	game.set_drone(&"mini5pro")
	check(GameEnums.ViewMode.FLYER in game.available_views(), "flyer for mini")
	check(game.version_text() == "v" + str(ProjectSettings.get_setting("application/config/version")) \
		and game.version_text() != "v?", "version shown: " + game.version_text())


func _test_quality() -> void:
	var game: Node = root.get_node("Game")
	var start: int = game.quality
	for i in GameEnums.QUALITY_NAMES.size():
		game.cycle_quality()
	check(game.quality == start, "quality cycle wraps")
	var low: Dictionary = GameEnums.QUALITY_SETTINGS[GameEnums.Quality.LOW]
	var high: Dictionary = GameEnums.QUALITY_SETTINGS[GameEnums.Quality.HIGH]
	check(low.lod_threshold > high.lod_threshold and low.view_distance < high.view_distance, "low preset is cheaper")


func _test_pilot_body() -> void:
	var head := Node3D.new()
	root.add_child(head)
	var body := PilotBody.new()
	body.head = head
	root.add_child(body)
	# Head turned 90 deg left and pitched 60 deg down, standing 1.7 m tall.
	head.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-60), PI / 2.0, 0)), Vector3(0.1, 1.7, 0.2))
	body.snap_to_head()
	check(near(FlightMath.basis_yaw(body.transform.basis), PI / 2.0), "body follows head yaw")
	check(body.transform.basis.y.dot(Vector3.UP) > 0.999, "body ignores head pitch/roll")
	check(near(body.position.x, 0.1) and near(body.position.z, 0.2) and near(body.position.y, 0.0), "body stands under head")
	var rc := body.rc_holder.global_position
	var to_rc := (rc - head.global_position).normalized()
	check(to_rc.dot(-head.global_basis.z) > 0.9, "RC is where you look when looking down (%.2f)" % to_rc.dot(-head.global_basis.z))
	body.queue_free()
	head.queue_free()


func _test_map_lod() -> void:
	check(MapLod.parse_name("nyc_chunk_3_4_lod2") == ["nyc_chunk_3_4", 2], "parse lod name")
	check(MapLod.parse_name("Ground")[1] == -1, "non-lod node")
	var sw := MapLod.switch_distances(186.0, 1.0)
	check(near(sw[0], 558.0) and near(sw[1], 1395.0), "switch distances %s" % [sw])
	check(MapLod.switch_distances(10.0, 1.0)[0] == MapLod.MIN_SWITCH, "min switch distance")
	check(MapLod.switch_distances(186.0, 0.6)[0] < sw[0], "low quality switches sooner")
	var r0 := MapLod.range_for(0, 2, sw, 1500.0, 50.0)
	var r1 := MapLod.range_for(1, 2, sw, 1500.0, 50.0)
	var r2 := MapLod.range_for(2, 2, sw, 1500.0, 50.0)
	check(r0 == Vector2(0, sw[0]) and r1 == Vector2(sw[0], sw[1]) and r2 == Vector2(sw[1], 1550.0), "contiguous ranges")
	check(MapLod.range_for(0, 0, sw, 1500.0, 50.0) == Vector2(0, 1550.0), "single-LOD chunk spans to view distance")
	# No hysteresis: margins let chunks stay hidden on a stale state (holes).
	var lod_root := Node3D.new()
	for lv in 3:
		var mi := MeshInstance3D.new()
		mi.name = "m_chunk_0_0_lod%d" % lv
		mi.mesh = BoxMesh.new()
		lod_root.add_child(mi)
	MapLod.apply(lod_root, 48.0, 0.6, 700.0)
	var no_margin := true
	for c in lod_root.get_children():
		var gi := c as GeometryInstance3D
		no_margin = no_margin and gi.visibility_range_begin_margin == 0.0 and gi.visibility_range_end_margin == 0.0
	check(no_margin, "no visibility range margins")
	lod_root.free()


func _test_facade_detail() -> void:
	var root_node := Node3D.new()
	var textured := StandardMaterial3D.new()
	textured.albedo_texture = ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var plain := StandardMaterial3D.new()
	for mat in [textured, textured, plain]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.material = mat
		mi.mesh = box
		root_node.add_child(mi)
	check(FacadeDetail.apply(root_node) == 2, "only textured surfaces converted")
	var a := (root_node.get_child(0) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	var b := (root_node.get_child(1) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	check(a != null and a == b, "converted material shared")
	check(a.get_shader_parameter(&"albedo_tex") == textured.albedo_texture, "keeps original texture")
	check((root_node.get_child(2) as MeshInstance3D).get_surface_override_material(0) == null, "untextured untouched")
	root_node.free()


func _test_unshaded() -> void:
	var root_node := Node3D.new()
	var lit := StandardMaterial3D.new()
	for i in 2:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.material = lit
		mi.mesh = box
		root_node.add_child(mi)
	check(MapDressing.make_unshaded(root_node) == 1, "one shared material converted once")
	var a := (root_node.get_child(0) as MeshInstance3D).get_active_material(0) as BaseMaterial3D
	var b := (root_node.get_child(1) as MeshInstance3D).get_active_material(0) as BaseMaterial3D
	check(a.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and a == b, "unshaded copy shared")
	check(lit.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED, "source material untouched")
	root_node.free()
	# Baked light in the emissive texture (Cathedral): becomes the colour.
	var tex := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var baked := StandardMaterial3D.new()
	baked.emission_enabled = true
	baked.emission_texture = tex
	var glass := StandardMaterial3D.new()
	glass.albedo_texture = tex
	glass.albedo_color = Color.BLACK
	glass.emission_enabled = true
	glass.emission_texture = tex
	root_node = Node3D.new()
	for mat in [baked, glass]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.material = mat
		mi.mesh = box
		root_node.add_child(mi)
	MapDressing.make_unshaded(root_node)
	var b0 := (root_node.get_child(0) as MeshInstance3D).get_active_material(0) as BaseMaterial3D
	check(b0.albedo_texture == tex and not b0.emission_enabled and b0.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED,
		"emissive-baked material uses its emissive texture as colour")
	check((root_node.get_child(1) as MeshInstance3D).get_active_material(0) == glass, "black-base glass left lit")
	root_node.free()


func _test_spawn_score() -> void:
	var lookout := WorldBuilder.spawn_score(1.0, 0.9, 0.2)
	var street := WorldBuilder.spawn_score(0.0, 0.3, 0.2)
	var far_edge := WorldBuilder.spawn_score(1.0, 0.9, 1.0)
	check(lookout > street, "high open lookout beats low street")
	check(lookout > far_edge, "centre beats map edge")
	check(WorldBuilder.facing_value(0.9, 1.0) > WorldBuilder.facing_value(1.0, -1.0), "face the scenery, not the void")
	check(WorldBuilder.facing_value(1.0, 0.5) > WorldBuilder.facing_value(0.2, 0.5), "prefer open views")


func _test_valley_terrain() -> void:
	check(near(TestField.height_at(123.4, -56.7), TestField.height_at(123.4, -56.7)), "terrain deterministic")
	var flat := true
	for i in 24:
		var a := i * TAU / 24.0
		var r := (TestField.TOWN_RADIUS - 10.0) * (0.3 + 0.7 * float(i % 3) / 2.0)
		var p := TestField.TOWN_CENTER + Vector2(cos(a), sin(a)) * r
		flat = flat and near(TestField.height_at(p.x, p.y), TestField.TOWN_HEIGHT, 0.01)
	check(flat, "town plateau is flat")
	check(near(TestField.height_at(TestField.LOOKOUT.x, TestField.LOOKOUT.y), TestField.LOOKOUT_HEIGHT, 0.01), "lookout pad at its height")
	check(TestField.height_at(TestField.river_x(100.0), 100.0) < TestField.WATER_LEVEL, "river bed under water")
	check(TestField.height_at(0.0, 0.0) > TestField.WATER_LEVEL, "town side is dry land")
	var xf := TestField.spawn_transform()
	var to_town := (Vector3(TestField.TOWN_CENTER.x, 0, TestField.TOWN_CENTER.y) - xf.origin).normalized()
	check((-xf.basis.z).dot(to_town) > 0.95, "pilot faces the town")


## Integration: Valley Town builds, has collision where it is drawn, and the
## spawn search on a real map finds a flat lookout spot with a drone pad.
func _test_valley_world() -> void:
	var world := TestField.build()
	root.add_child(world)
	for i in 3:
		await physics_frame
	var space := world.get_world_3d().direct_space_state
	var spawn: Transform3D = world.get_meta(&"spawn")
	var hit := WorldBuilder.ground_at(space, spawn.origin + Vector3(0, 20, 0), spawn.origin.y - 50.0)
	check(not hit.is_empty() and near((hit.position as Vector3).y, spawn.origin.y, 0.6), "lookout has collision (%s)" % hit.get("position"))
	var town := Vector3(TestField.TOWN_CENTER.x + 22.0, 200.0, TestField.TOWN_CENTER.y + 22.0)
	check(not WorldBuilder.ground_at(space, town, -50.0).is_empty(), "town has collision")
	check(WorldBuilder.has_drone_pad(space, spawn.origin, -spawn.basis.z), "drone pad in front of lookout")
	var bounds := WorldBuilder.visual_bounds(world)
	var found := WorldBuilder.find_pilot_spawn(space, bounds)
	check(found.origin.y > TestField.WATER_LEVEL, "spawn search lands on dry ground (%s)" % found.origin)
	var pad := WorldBuilder.pad_direction(space, found.origin, FlightMath.basis_yaw(found.basis))
	check(WorldBuilder.has_drone_pad(space, found.origin, pad), "spawn search keeps a drone pad")
	check(world.find_children("*", "MeshInstance3D", true, false).size() < 90, "few draw calls")
	world.queue_free()
	await physics_frame


## PlayerRig uses the Game autoload, which does not exist yet when this
## script compiles, so it is loaded at runtime instead of named.
func _rig_script() -> GDScript:
	return load("res://scripts/player/player_rig.gd")


func _test_fpv_look_math() -> void:
	var rig_script := _rig_script()
	check(rig_script.fpv_look_steers(GameEnums.FlightMode.NORMAL), "look steers in angle modes")
	check(not rig_script.fpv_look_steers(GameEnums.FlightMode.MANUAL), "manual mode: view follows drone")
	check(near(rig_script.fpv_look_yaw(0.5, Basis(Vector3.UP, 0.3)), 0.8), "look yaw = reference + head yaw")
	var pitched := Basis.from_euler(Vector3(-0.6, 0.3, 0.0))
	check(near(rig_script.fpv_look_yaw(0.0, pitched), 0.3), "looking down does not change the heading")
	check(near(rig_script.fpv_stick_yaw(0.0, 1.0, 90.0, 1.0), -PI / 2.0), "full right yaw stick turns right at the mode rate")


## Integration: in FPV, looking 60 deg left turns the drone to face there,
## then it holds that heading (no feedback spin); the view stays where you look.
func _test_fpv_look_steers() -> void:
	var world := WorldBuilder.make_test_field()
	root.add_child(world)
	var drone := Drone.new()
	root.add_child(drone)
	drone.setup(DroneCatalog.get_spec(&"mini5pro"), Transform3D(Basis.IDENTITY, Vector3(0, 5, 0)), -100.0)
	drone.set_flight_mode(GameEnums.FlightMode.NORMAL)
	var rig: Node3D = _rig_script().new()
	root.add_child(rig)
	rig.drone = drone
	rig.set_view_mode(GameEnums.ViewMode.FPV)
	rig.desktop_look(Vector2(-deg_to_rad(60.0) / rig.MOUSE_SENS, 0.0))  # mouse left
	for i in 120:
		await physics_frame
	var yaw := FlightMath.basis_yaw(drone.global_basis)
	check(near(yaw, deg_to_rad(60.0), 0.05), "drone turned to the look direction (%.1f deg)" % rad_to_deg(yaw))
	for i in 60:
		await physics_frame
	check(near(FlightMath.basis_yaw(drone.global_basis), yaw, 0.02), "heading holds, no feedback spin")
	var cam: Node3D = rig.camera
	check(near(FlightMath.basis_yaw(cam.global_basis), deg_to_rad(60.0), 0.05), "view stays where you look")
	drone.spec = DroneCatalog.get_spec(&"dji_fpv")  # the only drone with Manual
	drone.set_flight_mode(GameEnums.FlightMode.MANUAL)
	for i in 2:
		await process_frame
	check(is_nan(drone.look_yaw), "manual mode ignores the look")
	rig.set_view_mode(GameEnums.ViewMode.THIRD_PERSON)
	drone.set_flight_mode(GameEnums.FlightMode.NORMAL)
	for i in 2:
		await process_frame
	check(is_nan(drone.look_yaw), "3rd person does not steer with the look")
	# Paused: turning the head must not orbit the rig (pause menu stays put).
	var before: Transform3D = rig.global_transform
	rig.desktop_look(Vector2(deg_to_rad(90.0) / rig.MOUSE_SENS, 0.0))
	paused = true
	for i in 2:
		await process_frame
	check(rig.global_transform.is_equal_approx(before), "paused: head turn does not orbit the rig")
	paused = false
	for i in 2:
		await process_frame
	# Chase camera: behind the drone whatever the head does (no orbit).
	var local_cam: Vector3 = drone.global_transform.affine_inverse() * cam.global_position
	check(local_cam.z > 1.0 and absf(local_cam.x) < 0.2,
		"3rd person: camera stays behind the drone after a 90 deg head turn %s" % local_cam)
	check(near(FlightMath.basis_yaw(rig.global_basis), FlightMath.basis_yaw(drone.global_basis), 0.05),
		"3rd person: rig turns with the drone")
	rig.queue_free()
	drone.queue_free()
	world.queue_free()
	await physics_frame


## Integration: drone hovers, climbs and moves forward in a real physics world.
func _test_drone_physics() -> void:
	var world := WorldBuilder.make_test_field()
	root.add_child(world)
	var drone := Drone.new()
	root.add_child(drone)
	drone.setup(DroneCatalog.get_spec(&"mini5pro"), Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 0)), -100.0)
	drone.input = Vector4(0, 1, 0, 0)  # climb
	for i in 90:
		await physics_frame
	check(drone.global_position.y > 2.0, "drone climbs (y=%.2f)" % drone.global_position.y)
	drone.input = Vector4(0, 0, 0, 1)  # forward
	for i in 120:
		await physics_frame
	check(drone.global_position.z < -5.0, "drone flies forward (z=%.2f)" % drone.global_position.z)
	check(not drone.is_crashed, "no false crash")
	var y := drone.global_position.y
	drone.input = Vector4.ZERO
	for i in 180:
		await physics_frame
	check(drone.linear_velocity.length() < 0.5, "angle mode brakes to hover (v=%.2f)" % drone.linear_velocity.length())
	check(absf(drone.global_position.y - y) < 1.0, "holds altitude")
	check(drone.global_basis.y.dot(Vector3.UP) > 0.99, "levels out")
	# Manual mode: centred throttle ~ hover, full roll flips the drone.
	drone.spec = DroneCatalog.get_spec(&"dji_fpv")
	drone.set_flight_mode(GameEnums.FlightMode.MANUAL)
	drone.input = Vector4(0, 0, 1, 0)
	for i in 30:
		await physics_frame
	check(drone.global_basis.y.dot(Vector3.UP) < 0.9, "manual roll rotates freely")
	drone.queue_free()
	world.queue_free()


# --------------------------------------------------------------------------
# v5.0: drone models, menus, weather and missions working together
# --------------------------------------------------------------------------
func _test_drone_models() -> void:
	# Real sizes (with props, m): Mini 5 Pro 0.304 x 0.380, DJI FPV 0.255 x 0.312, FlyCart 30 2.8 x 3.085.
	var want := {&"mini5pro": [0.38, 4], &"dji_fpv": [0.31, 4], &"flycart": [3.1, 8]}
	for id: StringName in want:
		var spec := DroneCatalog.get_spec(id)
		var vis := DroneVisual.build(spec)
		var props := DroneVisual.find_props(vis)
		check(props.size() == want[id][1], "%s has %d props (%d)" % [id, want[id][1], props.size()])
		var box := AABB()
		var first := true
		for mi: MeshInstance3D in vis.find_children("*", "MeshInstance3D", true, false):
			var xf := DroneVisual._relative_transform(vis, mi)
			box = xf * mi.get_aabb() if first else box.merge(xf * mi.get_aabb())
			first = false
		var width := maxf(box.size.x, box.size.z)
		check(absf(width - want[id][0]) < want[id][0] * 0.15, "%s width %.3f m ~ real %.3f" % [id, width, want[id][0]])
		check(box.position.y > -spec.body_size.y * 0.5 - 0.02, "%s sits on its collision box (bottom %.3f)" % [id, box.position.y])
		check(vis.has_meta(DroneVisual.BLUR_META), "%s has prop blur materials" % id)
		var mats: Array = vis.get_meta(DroneVisual.BLUR_META)
		DroneVisual.set_prop_blur(vis, 1.0)
		var blur_on: float = (mats[1] as StandardMaterial3D).albedo_color.a
		DroneVisual.set_prop_blur(vis, 0.0)
		check(blur_on > 0.2 and (mats[1] as StandardMaterial3D).albedo_color.a == 0.0, "%s blur disc fades with speed" % id)
		# Draw calls stay low for Quest: few batched meshes besides the props.
		var batched := vis.get_children().filter(func(c: Node) -> bool: return c is MeshInstance3D).size()
		check(batched <= 10, "%s body is %d batched meshes" % [id, batched])
		vis.free()
	# Blob shells face outwards and wind like Godot's own primitives.
	var blob := MeshKit.blob(Vector3(1, 0.5, 2), 3.0)
	var arr := blob.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var outward := 0
	for i in verts.size():
		if verts[i].dot(normals[i]) > 0.0:
			outward += 1
	check(outward == verts.size(), "blob normals outward (%d/%d)" % [outward, verts.size()])
	var sphere := MeshKit.sphere(1.0).get_mesh_arrays()
	var sv: PackedVector3Array = sphere[Mesh.ARRAY_VERTEX]
	var si: PackedInt32Array = sphere[Mesh.ARRAY_INDEX]
	var bi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var ref_sign := 0.0
	for t in range(0, si.size(), 3):
		var c0 := (sv[si[t + 1]] - sv[si[t]]).cross(sv[si[t + 2]] - sv[si[t]])
		if c0.length() > 1e-6:
			ref_sign = signf(c0.dot(sv[si[t]] + sv[si[t + 1]] + sv[si[t + 2]]))
			break
	var ok := true
	for t in range(0, bi.size(), 3):
		var a := verts[bi[t]]
		var c := (verts[bi[t + 1]] - a).cross(verts[bi[t + 2]] - a)
		if c.length() > 1e-9 and signf(c.dot(a + verts[bi[t + 1]] + verts[bi[t + 2]])) != ref_sign:
			ok = false
			break
	check(ok, "blob winding matches Godot's SphereMesh")


func _test_menu_info() -> void:
	var cart := DroneCatalog.get_spec(&"flycart")
	var mini := DroneCatalog.get_spec(&"mini5pro")
	var fpv := DroneCatalog.get_spec(&"dji_fpv")
	# DJI rates the FlyCart 30 for 12 m/s wind; the Mini series for 10.7 m/s.
	check(absf(MenuInfo.wind_limit(cart) - 12.0) < 2.0, "FlyCart wind limit ~12 m/s (%.1f)" % MenuInfo.wind_limit(cart))
	check(MenuInfo.wind_limit(mini) > 9.0 and MenuInfo.wind_limit(mini) < MenuInfo.wind_limit(fpv), "Mini holds less wind than FPV")
	check(MenuInfo.top_speed(fpv) == 39.0 and MenuInfo.top_speed(mini) == 18.0, "top speeds")
	check(MenuInfo.ease(mini) > MenuInfo.ease(fpv), "Mini easier than FPV")
	check(MenuInfo.agility(fpv) > MenuInfo.agility(cart), "FPV more agile than FlyCart")
	check(MenuInfo.map_size_text({}) == "1.4 × 1.4 km", "valley size text")
	check(MenuInfo.map_size_text({"bounds": {"min": [0, 0, 0], "max": [200, 30, 100]}}) == "200 × 100 m, 30 m tall", "map size text")
	var fast := RaceCourse.valley_medals(39.0)
	var slow := RaceCourse.valley_medals(MenuInfo.top_speed(cart))
	check(fast[0] < fast[1] and fast[1] < fast[2], "medals ordered")
	check(slow[0] > fast[0] * 2.0, "slow drones get more time (%.1f vs %.1f)" % [slow[0], fast[0]])
	for id in ["castle_of_loarre", "test_field"]:
		check(MenuBase.load_preview(id) != null, "preview image for %s" % id)


func _test_game_weather() -> void:
	var game: Node = root.get_node("Game")
	var saved: Array = [game.weather_preset, game.weather_place, game.live_weather, game.selected_map]
	game.weather_preset = WeatherState.Preset.THUNDERSTORM
	check(game.current_weather().thunderstorm, "preset weather used")
	game.weather_preset = WeatherState.Preset.LIVE
	game.live_weather = null
	check(not game.current_weather().thunderstorm and game.current_weather().wind_speed == 0.0, "live without data = clear")
	var live := WeatherService.parse_open_meteo({"current": {"wind_speed_10m": 7.0, "weather_code": 95}}, "Here")
	game.live_weather = live
	check(game.current_weather() == live, "live data used")
	# Places: a scanned map adds its own location in front of the city list.
	var castle := -1
	for i in game.maps.size():
		if game.maps[i].get("id", "") == "castle_of_loarre":
			castle = i
	game.selected_map = castle
	game.weather_place = -1
	check(String(game.current_place().name).contains("Loarre"), "map location first")
	var seen := {}
	for i in WeatherService.CITIES.size() + 1:
		seen[game.current_place().name] = true
		game.cycle_weather_place(1)
	check(seen.size() == WeatherService.CITIES.size() + 1 and game.weather_place == -1, "places cycle through all and wrap")
	game.selected_map = game.maps.size() - 1
	game.weather_place = -1
	check(game.current_place().name == WeatherService.CITIES[0].name, "valley (no location) starts at first city")
	game.weather_preset = saved[0]
	game.weather_place = saved[1]
	game.live_weather = saved[2]
	game.selected_map = saved[3]


func _test_wind_and_lightning() -> void:
	var world := WorldBuilder.make_test_field()
	root.add_child(world)
	var results := {}
	for windy in [false, true]:
		var drone := Drone.new()
		root.add_child(drone)
		drone.setup(DroneCatalog.get_spec(&"mini5pro"), Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 0)), -100.0)
		if windy:
			drone.weather = WeatherState.preset(WeatherState.Preset.WINDY)
		drone.input = Vector4(0, 1, 0, 0)
		for i in 90:
			await physics_frame
		drone.input = Vector4.ZERO
		var start := drone.global_position
		for i in 270:
			await physics_frame
		var drift := (drone.global_position - start) * Vector3(1, 0, 1)
		results[windy] = drift
		if windy:
			check(drone.wind.length() > 5.0, "wind felt at the drone (%.1f m/s)" % drone.wind.length())
			check(drone.height_agl > 1.0, "height above ground measured (%.1f)" % drone.height_agl)
		drone.queue_free()
	var downwind := WeatherState.preset(WeatherState.Preset.WINDY).wind_direction()
	check((results[false] as Vector3).length() < 0.5, "no drift in still air (%.2f)" % (results[false] as Vector3).length())
	check((results[true] as Vector3).dot(downwind) > 1.0, "wind pushes the Mini downwind (%.2f m)" % (results[true] as Vector3).dot(downwind))
	# Lightning: a strike downs the drone and reports where.
	var d := Drone.new()
	root.add_child(d)
	d.setup(DroneCatalog.get_spec(&"dji_fpv"), Transform3D(Basis.IDENTITY, Vector3(0, 80, 0)), -100.0)
	var hits := []
	d.struck.connect(func(at: Vector3) -> void: hits.append(at))
	d.strike_by_lightning()
	await process_frame
	check(d.is_crashed and hits.size() == 1, "lightning crashes the drone and emits struck")
	check(WeatherPhysics.lightning_rate(WeatherState.preset(WeatherState.Preset.THUNDERSTORM), 30.0) == 0.0, "no strikes low down")
	d.queue_free()
	world.queue_free()


## Map sizes after scaling (tools/process_models.py "scale"), from real
## references measured with tools/survey_map.gd. Catches scale regressions.
const MAP_SIZES := {
	"cathedral": Vector3(105, 151, 125),               # 1 Minecraft block = 1 m
	"eze_village_france": Vector3(731, 304, 638),      # cars / parking bays
	"leipzig_industrial_area": Vector3(214, 32, 165),  # cars / storeys
	"new_york_city_manhattan": Vector3(1453, 401, 2147),  # 40 Wall St 283 m
	"monastery_of_batalha": Vector3(249, 57, 212),     # church 80 m, nave 32.5 m
	"kokura_castle": Vector3(97, 55, 95),              # keep + base 47.5 m
	"castle_of_loarre": Vector3(220, 75, 182),         # towers / wall loop
	"osaka_downtown": Vector3(589, 201, 706),          # tower floors / helipad
}


func _test_map_scale() -> void:
	var game: Node = root.get_node("Game")
	for id: String in MAP_SIZES:
		var entry: Dictionary = {}
		for m: Dictionary in game.maps:
			if m.get("id", "") == id:
				entry = m
		check(not entry.is_empty(), "map %s in manifest" % id)
		if entry.is_empty():
			continue
		var mn: Array = entry.bounds.min
		var mx: Array = entry.bounds.max
		var size := Vector3(mx[0] - mn[0], mx[1] - mn[1], mx[2] - mn[2])
		var want: Vector3 = MAP_SIZES[id]
		var ok := true
		for i in 3:
			ok = ok and absf(size[i] - want[i]) <= want[i] * 0.05
		check(ok, "%s size %s ~ %s" % [id, size, want])
	check(game.MAP_LOCATIONS.has("monastery_of_batalha") and game.MAP_LOCATIONS.has("kokura_castle"), "new maps have live-weather locations")

