extends Node3D
## Entry point: XR start-up, lobby + menu, threaded map loading, spawning and
## routing controller / keyboard actions.

enum State { MENU, LOADING, PLAYING, PAUSED }

const VM := GameEnums.ViewMode
const TARGET_REFRESH_RATE := 90.0
## A landing at least this far (m) from the pilot moves the pilot to the drone.
const WALK_OVER_DISTANCE := 8.0

var state := State.MENU
var rig: PlayerRig
var pointer: UIPointer
var menu_panel: Panel3D
var main_menu: MainMenu
var pause_panel: Panel3D
var pause_menu: PauseMenu

var _world: Node3D
var _lobby: Node3D
var _map: Node3D
var _drone: Drone
var _pilot: Node3D
var _loading_path := ""
var _xr: OpenXRInterface
var _env: Environment
var _sun: DirectionalLight3D
var _night := false
var _weather_fx: WeatherFx
## True while _weather_fx has a weather look applied to the environment.
var _fx_on := false
var _course: RaceCourse
var _prev_drone_pos := Vector3.ZERO
var _showcase: Node3D
var _showcase_visual: Node3D
var _showcase_id := &""
var _kill_y := -500.0
var tape: MeasureTape
## Paused with the measuring tape out instead of the pause panel.
var _measuring := false
## Edge of the playable area (fog bank + out-of-bounds warning).
var _boundary: MapBoundary
var _surround: Node3D
var _out_of_bounds := false
var _oob_toast_timer := 0.0
## Seconds between repeats of the out-of-bounds warning.
const OOB_REPEAT := 2.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_xr()
	for node in WorldBuilder.make_environment():
		add_child(node)
		if node is WorldEnvironment:
			_env = (node as WorldEnvironment).environment
		elif node is DirectionalLight3D:
			_sun = node
	_world = Node3D.new()
	_world.name = "World"
	_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_world)

	rig = PlayerRig.new()
	rig.name = "PlayerRig"
	add_child(rig)
	rig.left_hand.button_pressed.connect(_on_left_button)
	rig.right_hand.button_pressed.connect(_on_right_button)
	rig.right_hand.button_released.connect(_on_right_released)

	pointer = UIPointer.new()
	pointer.rig = rig
	add_child(pointer)
	tape = MeasureTape.new()
	tape.name = "MeasureTape"
	tape.rig = rig
	add_child(tape)

	main_menu = MainMenu.new()
	main_menu.start_requested.connect(_start_game)
	main_menu.quit_requested.connect(func() -> void: get_tree().quit())
	menu_panel = Panel3D.new(main_menu, Vector2(2.0, 1.25), Vector2i(1600, 1000))
	add_child(menu_panel)

	pause_menu = PauseMenu.new()
	pause_menu.resume_requested.connect(_resume)
	pause_menu.reset_requested.connect(func() -> void:
		_resume()
		_reset_drone())
	pause_menu.exit_requested.connect(_exit_to_menu)
	pause_menu.restart_mission_requested.connect(func() -> void:
		_resume()
		_reset_drone()
		if _course:
			_course.reset_race()
			rig.hud.toast("Run restarted - fly through START", 2.5))
	pause_menu.can_swap_drone = func() -> bool: return _drone != null and _drone.landed
	pause_menu.swap_drone_requested.connect(_swap_drone)
	pause_menu.measure_requested.connect(_start_measuring)
	pause_panel = Panel3D.new(pause_menu, Vector2(1.6, 1.14), Vector2i(1360, 970))
	pause_panel.visible = false
	add_child(pause_panel)

	Game.view_mode_changed.connect(_on_view_mode_changed)
	Game.flight_mode_changed.connect(_on_flight_mode_changed)
	Game.quality_changed.connect(_apply_quality)
	Game.weather_changed.connect(_apply_weather)

	_weather_fx = WeatherFx.new()
	_weather_fx.name = "WeatherFx"
	_weather_fx.process_mode = Node.PROCESS_MODE_PAUSABLE
	_weather_fx.follow_target = rig.camera
	add_child(_weather_fx)
	_enter_lobby()
	_apply_quality()


# --------------------------------------------------------------------------
# XR
# --------------------------------------------------------------------------
func _init_xr() -> void:
	_xr = XRServer.find_interface("OpenXR") as OpenXRInterface
	if _xr and _xr.is_initialized():
		Game.is_vr = true
		get_viewport().use_xr = true
		# The headset paces frames; vsync on the desktop window would stall it.
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		_xr.session_begun.connect(_on_xr_session_begun)
		_xr.pose_recentered.connect(_on_xr_recentered)
		print("OpenXR initialised")
	else:
		Game.is_vr = false
		print("OpenXR not available - desktop mode")


func _on_xr_session_begun() -> void:
	var rates := _xr.get_available_display_refresh_rates()
	if TARGET_REFRESH_RATE in rates:
		_xr.display_refresh_rate = TARGET_REFRESH_RATE
	var rate := _xr.display_refresh_rate if _xr.display_refresh_rate > 0.0 else TARGET_REFRESH_RATE
	Engine.physics_ticks_per_second = int(rate)


func _on_xr_recentered() -> void:
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
	rig.recenter()


# --------------------------------------------------------------------------
# Quality / LOD
# --------------------------------------------------------------------------
## LOD system (see MapLod):
## 1. Maps are split into spatial chunks by tools/process_models.py, so each
##    chunk is frustum-culled on its own.
## 2. Each chunk has LOD0 (original), LOD1 (50 %) and LOD2 (20 %) meshes,
##    swapped by distance with visibility ranges scaled by the preset.
## 3. Chunks beyond the preset's view distance are culled and depth fog
##    hides the cut-off. mesh_lod_threshold drives Godot's auto-LOD on
##    everything else (drones, props).
func _apply_quality() -> void:
	var q := Game.quality_settings()
	var vp := get_viewport()
	vp.mesh_lod_threshold = q.lod_threshold
	vp.msaa_3d = q.msaa
	if Game.is_vr and _xr:
		_xr.render_target_size_multiplier = q.render_scale
	var dist: float = q.view_distance
	rig.camera.far = dist + 100.0
	if _map:
		var cell: float = Game.current_map().get("chunk_size", 64.0)
		MapLod.apply(_map, cell, q.lod_distance, dist)
	_apply_weather()


## Fog for the quality preset, then the weather look on top (low visibility
## pulls the fog in, rain, lightning) and the wind physics on the drone.
func _apply_weather() -> void:
	_clear_weather()
	var dist: float = Game.quality_settings().view_distance
	var w := Game.current_weather()
	if _env:
		_env.fog_enabled = _map != null
		_env.fog_mode = Environment.FOG_MODE_DEPTH
		_env.fog_light_color = WorldBuilder.fog_color(_night)
		_env.fog_density = 1.0
		var murky := w.visibility_m < dist
		var reach := maxf(minf(dist, w.visibility_m), 300.0)
		_env.fog_depth_begin = reach * (0.25 if murky else 0.55)
		_env.fog_depth_end = reach
		_env.fog_depth_curve = 1.5
		_env.fog_sky_affect = 0.5 if murky else 0.0
	if _map and state in [State.PLAYING, State.PAUSED, State.LOADING]:
		_weather_fx.setup(_env, _sun)
		_weather_fx.apply(w)
		_fx_on = true
	if _boundary and _env:
		_boundary.set_fog_color(_env.fog_light_color)
	if _surround and _env:
		MapDressing.set_surround_fade(_surround, _env.fog_depth_begin, _env.fog_depth_end)
		var sky := _env.sky.sky_material
		MapDressing.set_surround_sky(_surround, sky.get(&"ground_horizon_color"), sky.get(&"ground_bottom_color"))
	if _drone:
		var calm := w.wind_speed <= 0.0 and w.gust_speed <= 0.0 and not w.thunderstorm and not w.is_raining()
		_drone.weather = null if calm else w
		if state == State.PLAYING or state == State.PAUSED:
			rig.hud.toast("Weather: " + w.condition_text(), 2.0)


func _clear_weather() -> void:
	if _fx_on:
		_weather_fx.reset()
		_fx_on = false


# --------------------------------------------------------------------------
# Lobby / menu
# --------------------------------------------------------------------------
func _enter_lobby() -> void:
	state = State.MENU
	get_tree().paused = false
	_set_night(false)
	if _env:
		WorldBuilder.set_far_land(_env, "ground", false)
	_lobby = WorldBuilder.make_lobby()
	_world.add_child(_lobby)
	rig.enter_lobby(Transform3D.IDENTITY)
	rig.hud.visible = false
	menu_panel.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.45, -2.0))
	menu_panel.visible = true
	main_menu.show_loading(false)
	main_menu.refresh()
	pause_panel.visible = false
	_set_mouse_for_ui(true)
	_make_showcase()
	if Game.weather_preset == WeatherState.Preset.LIVE and Game.live_weather == null:
		Game.fetch_live_weather()


## Display pad to the right of the menu with the selected drone turning on it.
func _make_showcase() -> void:
	_showcase = Node3D.new()
	_showcase.name = "Showcase"
	_lobby.add_child(_showcase)
	_showcase.position = Vector3(2.0, 0.0, -2.1)
	_showcase.rotation.y = deg_to_rad(35.0)
	var stand := MeshInstance3D.new()
	stand.mesh = MeshKit.cylinder(0.32, 0.38, 0.9, 32)
	var stand_mat := StandardMaterial3D.new()
	stand_mat.albedo_color = Color(0.12, 0.14, 0.17)
	stand_mat.roughness = 0.35
	stand.material_override = stand_mat
	stand.position.y = 0.45
	_showcase.add_child(stand)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.33
	torus.outer_radius = 0.355
	ring.mesh = torus
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = MenuBase.ACCENT
	ring.material_override = ring_mat
	ring.position.y = 0.905
	_showcase.add_child(ring)
	_showcase_id = &""


func _update_showcase(delta: float) -> void:
	if _showcase == null or not is_instance_valid(_showcase):
		return
	if _showcase_id != Game.selected_drone:
		_showcase_id = Game.selected_drone
		if _showcase_visual:
			_showcase_visual.queue_free()
		var spec := Game.drone_spec()
		_showcase_visual = DroneVisual.build(spec)
		var s := 0.5 / (spec.span * 1.45)
		_showcase_visual.scale = Vector3.ONE * s
		_showcase_visual.position.y = 0.92 + spec.body_size.y * 0.5 * s
		_showcase.add_child(_showcase_visual)
	_showcase_visual.rotate_y(delta * 0.45)
	for prop in DroneVisual.find_props(_showcase_visual):
		prop.rotate_object_local(Vector3.UP, delta * (3.0 if prop.get_meta("cw", true) else -3.0))


func _start_game() -> void:
	Game.save_settings()
	var entry := Game.current_map()
	main_menu.show_loading(true, "Loading %s..." % entry.get("title", "world"))
	state = State.LOADING
	_loading_path = entry.get("scene", "")
	if _loading_path == "":
		_finish_loading.call_deferred(TestField.build(), entry)
		return
	var err := ResourceLoader.load_threaded_request(_loading_path, "PackedScene", true)
	if err != OK:
		push_error("Cannot load %s (%s)" % [_loading_path, error_string(err)])
		main_menu.show_loading(false)
		state = State.MENU


func _process(delta: float) -> void:
	if state == State.MENU:
		_update_showcase(delta)
	if state == State.LOADING and _loading_path != "":
		var progress := []
		var status := ResourceLoader.load_threaded_get_status(_loading_path, progress)
		match status:
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				main_menu.set_progress(progress[0] if progress.size() > 0 else 0.0)
			ResourceLoader.THREAD_LOAD_LOADED:
				var packed := ResourceLoader.load_threaded_get(_loading_path) as PackedScene
				_loading_path = ""
				main_menu.set_progress(1.0, "Building world...")
				_finish_loading(packed.instantiate() as Node3D, Game.current_map())
			ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				push_error("Failed to load " + _loading_path)
				_loading_path = ""
				main_menu.show_loading(false)
				state = State.MENU


func _physics_process(delta: float) -> void:
	if state == State.PLAYING and _drone:
		_drone.input = FlightInput.read(rig)
		if _course:
			var pos := _drone.global_position
			_course.update_racer(_prev_drone_pos, pos, delta)
			_prev_drone_pos = pos
		if _boundary:
			_check_bounds(delta)


## Warns while the drone is outside the map boundary or above its ceiling.
func _check_bounds(delta: float) -> void:
	var pos := _drone.global_position
	var was_out := _out_of_bounds
	_out_of_bounds = MapBoundary.next_out_state(_boundary.edge_ratio(pos), pos.y > _boundary.ceiling, was_out)
	if _out_of_bounds:
		_oob_toast_timer -= delta
		if not was_out or _oob_toast_timer <= 0.0:
			_oob_toast_timer = OOB_REPEAT
			var what := "TOO HIGH" if pos.y > _boundary.ceiling else "OUT OF BOUNDS"
			rig.hud.toast("%s
Turn back - %d m" % [what, ceili(_boundary.outside_by(pos))], OOB_REPEAT + 0.2)
	elif was_out:
		rig.hud.toast("Back in bounds", 1.5)


func _finish_loading(map: Node3D, entry: Dictionary) -> void:
	if _lobby:
		_lobby.queue_free()
		_lobby = null
		_showcase = null
		_showcase_visual = null
	_map = map
	_map.name = "Map"
	_clear_weather()
	_set_night(entry.get("night", false))
	if _env:
		WorldBuilder.set_far_land(_env, entry.get("surround", "ground"), _night)
	if entry.get("facade_detail", false):
		FacadeDetail.apply(_map)
	elif entry.get("unshaded", false):
		MapDressing.make_unshaded(_map)
	_world.add_child(_map)
	# Let the physics server register the new collision shapes.
	await get_tree().physics_frame
	await get_tree().physics_frame

	var bounds := WorldBuilder.visual_bounds(_map)
	var space := get_world_3d().direct_space_state
	# Both use raycasts, so they run before the (infinite) surround plane exists.
	var surround_y := MapDressing.surround_level(space, bounds) if entry.has("surround") else 0.0
	var pilot_xf: Transform3D
	if _map.has_meta(&"spawn"):
		pilot_xf = _map.get_meta(&"spawn")
	elif entry.has("spawn"):
		var s: Array = entry.spawn
		var at := Vector3(s[0], s[1], s[2])
		var yaw := WorldBuilder.open_yaw(space, at + Vector3(0, 1.6, 0))
		if entry.has("spawn_face"):
			var f: Array = entry.spawn_face
			yaw = atan2(-(float(f[0]) - at.x), -(float(f[1]) - at.z))
		pilot_xf = Transform3D(Basis(Vector3.UP, yaw), at)
	else:
		pilot_xf = WorldBuilder.find_pilot_spawn(space, bounds, entry.get("spawn_low", false))
	if entry.has("surround"):
		var radius := Vector2(bounds.size.x, bounds.size.z).length() + 5000.0
		_surround = MapDressing.make_surround(entry.surround, surround_y, bounds.get_center(), radius)
		_map.add_child(_surround)
		await get_tree().physics_frame

	var spec := Game.drone_spec()
	# Drone sits on flat ground a few metres from the pilot: straight ahead if
	# possible, else the nearest flat spot to the side. It faces the same way
	# as the pilot.
	var ahead_dist := minf(2.0 + spec.span * 1.5, WorldBuilder.DRONE_PAD_AHEAD)
	var pad_dir := WorldBuilder.pad_direction(space, pilot_xf.origin, FlightMath.basis_yaw(pilot_xf.basis))
	var ahead := pilot_xf.origin + pad_dir * ahead_dist
	var hit := WorldBuilder.ground_at(space, ahead + Vector3(0, 5, 0), bounds.position.y - 20.0)
	var ground_y: float = hit.position.y if not hit.is_empty() else pilot_xf.origin.y
	var drone_xf := Transform3D(pilot_xf.basis, Vector3(ahead.x, ground_y + spec.body_size.y * 0.5 + 0.05, ahead.z))

	_pilot = WorldBuilder.make_pilot()
	_world.add_child(_pilot)
	_pilot.global_transform = pilot_xf

	_kill_y = bounds.position.y - 100.0
	_boundary = MapBoundary.build(bounds, surround_y if entry.has("surround") else bounds.position.y)
	_map.add_child(_boundary)
	_out_of_bounds = false
	_make_drone(spec, drone_xf)
	_prev_drone_pos = drone_xf.origin
	if entry.get("scene", "") == "" and Game.mission_enabled:
		_make_course(spec)

	rig.drone = _drone
	rig.pilot_transform = pilot_xf
	rig.hud.drone = _drone
	rig.hud.origin_height = ground_y
	rig.hud.visible = true
	menu_panel.visible = false
	state = State.PLAYING
	_apply_quality()
	_apply_view_mode()
	_set_mouse_for_ui(false)
	var hello := "%s - %s" % [spec.display_name, GameEnums.FLIGHT_NAMES[_drone.flight_mode]]
	if _course:
		hello += "\nFly through the START ring!"
	rig.hud.toast(hello, 4.0)


func _make_drone(spec: DroneSpec, xf: Transform3D) -> void:
	_drone = Drone.new()
	_world.add_child(_drone)
	_drone.setup(spec, xf, _kill_y)
	_drone.set_flight_mode(Game.flight_mode)
	_drone.crashed.connect(func() -> void: rig.hud.toast("CRASH! Press B / R to reset", 3.0))
	_drone.struck.connect(_on_lightning)
	_drone.landed_changed.connect(_on_drone_landed)
	var w := Game.current_weather()
	var calm := w.wind_speed <= 0.0 and w.gust_speed <= 0.0 and not w.thunderstorm and not w.is_raining()
	_drone.weather = null if calm else w
	rig.drone = _drone
	rig.hud.drone = _drone


## Landed away from the pilot: the pilot walks over and stands a few metres
## behind the drone, facing it, so the Flyer view picks it up from there.
func _on_drone_landed(is_landed: bool) -> void:
	if not is_landed or _drone == null or _pilot == null:
		return
	var at := _drone.global_position
	var from := rig.pilot_transform.origin
	if Vector2(at.x - from.x, at.z - from.z).length() < WALK_OVER_DISTANCE:
		return
	var back := Vector3(from.x - at.x, 0.0, from.z - at.z).normalized()
	var spot := at + back * (2.5 + _drone.spec.span * 1.5)
	var hit := WorldBuilder.ground_at(get_world_3d().direct_space_state, spot + Vector3(0, 5, 0), at.y - 50.0)
	if not hit.is_empty():
		spot.y = (hit.position as Vector3).y
	else:
		spot.y = at.y - _drone.spec.body_size.y * 0.5
	var yaw := atan2(back.x, back.z)
	var xf := Transform3D(Basis(Vector3.UP, yaw), spot)
	_pilot.global_transform = xf
	rig.pilot_transform = xf
	if Game.view_mode == VM.FLYER:
		rig.recenter()
	rig.hud.toast("Landed - pilot walked over.\nPause to swap drones.", 2.5)


## Swaps the landed drone for the previous/next one in the same spot.
func _swap_drone(dir: int) -> void:
	if _drone == null or not _drone.landed:
		return
	var ids := DroneCatalog.ORDER
	Game.set_drone(ids[posmod(ids.find(Game.selected_drone) + dir, ids.size())])
	var spec := Game.drone_spec()
	var old := _drone.global_transform
	var ground_y := old.origin.y - _drone.spec.body_size.y * 0.5
	var yaw := FlightMath.basis_yaw(old.basis)
	_drone.queue_free()
	_make_drone(spec, Transform3D(Basis(Vector3.UP, yaw), Vector3(old.origin.x, ground_y + spec.body_size.y * 0.5 + 0.05, old.origin.z)))
	_prev_drone_pos = _drone.global_position
	if _course:
		_course.drone_id = String(spec.id)
		_course.logic.medal_times = RaceCourse.valley_medals(MenuInfo.top_speed(spec))
		_course.reset_race()
	_apply_view_mode()
	pause_menu.refresh()
	rig.hud.toast(spec.display_name, 2.0)


func _make_course(spec: DroneSpec) -> void:
	_course = RaceCourse.new()
	_course.name = "RaceCourse"
	_course.drone_id = String(spec.id)
	_map.add_child(_course)
	_course.build(RaceCourse.valley_course(), RaceCourse.valley_medals(MenuInfo.top_speed(spec)))
	rig.hud.course = _course
	pause_menu.course = _course
	_course.race_started.connect(func() -> void: rig.hud.toast("GO!", 1.2))
	_course.gate_passed.connect(func(index: int, count: int, split: float) -> void:
		if index > 0 and index < count - 1:
			rig.hud.toast("Ring %d/%d   %s" % [index + 1, count, RaceLogic.format_time(split)], 1.2))
	_course.wrong_gate.connect(func(_index: int, expected: int) -> void:
		rig.hud.toast("Wrong ring - next is %d" % (expected + 1), 1.5))
	_course.race_finished.connect(func(time: float, medal: int, record: bool) -> void:
		var text := "FINISH  %s\n%s" % [RaceLogic.format_time(time), RaceLogic.medal_name(medal)]
		if record:
			text += "  -  NEW RECORD!"
		rig.hud.toast(text + "\nFly through START to go again", 6.0))


func _on_lightning(at: Vector3) -> void:
	_weather_fx.strike(at, 500.0)
	rig.hud.toast("LIGHTNING STRIKE!\nDrone down - press B / R to reset", 4.0)


func _set_night(night: bool) -> void:
	_night = night
	if _env and _sun:
		WorldBuilder.apply_sky(_env, _sun, night)


func _exit_to_menu() -> void:
	get_tree().paused = false
	_measuring = false
	tape.active = false
	_clear_weather()
	_course = null
	rig.hud.course = null
	pause_menu.course = null
	if _drone:
		_drone.queue_free()
		_drone = null
	if _pilot:
		_pilot.queue_free()
		_pilot = null
	if _map:
		_map.queue_free()
		_map = null
	_boundary = null
	_surround = null
	_out_of_bounds = false
	_enter_lobby()
	_apply_quality()


# --------------------------------------------------------------------------
# In-flight actions
# --------------------------------------------------------------------------
func _apply_view_mode() -> void:
	rig.set_view_mode(Game.view_mode)
	if _pilot:
		_pilot.visible = Game.view_mode != VM.FLYER


func _on_view_mode_changed(_mode: int) -> void:
	if state in [State.PLAYING, State.PAUSED]:
		_apply_view_mode()
		rig.hud.toast("View: " + GameEnums.VIEW_NAMES[Game.view_mode])


func _on_flight_mode_changed(mode: int) -> void:
	if _drone:
		_drone.set_flight_mode(mode)
		rig.hud.toast("Mode: " + GameEnums.FLIGHT_NAMES[mode])


func _reset_drone() -> void:
	if _drone:
		_drone.reset_to_spawn()
		_prev_drone_pos = _drone.global_position
		rig.recenter()
		rig.hud.toast("Drone reset")


func _pause() -> void:
	if state != State.PLAYING:
		return
	state = State.PAUSED
	get_tree().paused = true
	pause_menu.refresh()
	# The HUD draws on top of everything (no depth test): hide it behind the menu.
	rig.hud.visible = false
	pause_panel.visible = true
	pause_panel.face_camera(rig.camera, 1.5, 0.1)
	_set_mouse_for_ui(true)


func _resume() -> void:
	if state != State.PAUSED:
		return
	state = State.PLAYING
	get_tree().paused = false
	pause_panel.visible = false
	rig.hud.visible = true
	_set_mouse_for_ui(false)
	Game.save_settings()


func _start_measuring() -> void:
	if state != State.PAUSED:
		return
	_measuring = true
	pause_panel.visible = false
	tape.active = true


func _stop_measuring() -> void:
	_measuring = false
	tape.active = false
	pause_panel.visible = true
	pause_panel.face_camera(rig.camera, 1.5, 0.1)


func _toggle_pause() -> void:
	if _measuring:
		_stop_measuring()
		return
	if state == State.PLAYING:
		_pause()
	elif state == State.PAUSED:
		_resume()


func _set_mouse_for_ui(ui: bool) -> void:
	if Game.is_vr:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if ui else Input.MOUSE_MODE_CAPTURED


# --------------------------------------------------------------------------
# Input routing
# --------------------------------------------------------------------------
func _handle_action(action: StringName) -> void:
	match action:
		&"pause_menu":
			_toggle_pause()
		&"cycle_view":
			if state == State.PLAYING:
				Game.cycle_view_mode()
		&"cycle_flight_mode":
			if state == State.PLAYING:
				Game.cycle_flight_mode()
		&"reset_drone":
			if state == State.PLAYING:
				_reset_drone()
		&"recenter":
			rig.recenter()


func _on_left_button(button: String) -> void:
	match button:
		"menu_button":
			_handle_action(&"pause_menu")
		"by_button":
			_handle_action(&"cycle_view")


func _on_right_button(button: String) -> void:
	match button:
		"trigger_click":
			if _measuring:
				tape.click(true)
			else:
				pointer.click(true)
		"ax_button":
			_handle_action(&"cycle_flight_mode")
		"by_button":
			_handle_action(&"reset_drone")
		"grip_click":
			_handle_action(&"recenter")


func _on_right_released(button: String) -> void:
	if button == "trigger_click":
		pointer.click(false)


func _unhandled_input(event: InputEvent) -> void:
	for action: StringName in [&"pause_menu", &"cycle_view", &"cycle_flight_mode", &"reset_drone"]:
		if event.is_action_pressed(action):
			_handle_action(action)
			get_viewport().set_input_as_handled()
			return
	if Game.is_vr:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rig.desktop_look((event as InputEventMouseMotion).relative)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if _measuring:
					tape.click(mb.pressed)
				else:
					pointer.click(mb.pressed)
			elif mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				pointer.scroll(mb.button_index == MOUSE_BUTTON_WHEEL_UP)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_MIDDLE:
			rig.recenter()
