extends SceneTree
## Desktop (non-headless) look check of the menus, loading screen, pause
## menu and a stormy ring run on Valley Town:
##   godot --path . --script res://tests/screenshot_ui.gd -- <out_dir>

var _out := "user://"


func _initialize() -> void:
	_run.call_deferred()


func _shot(name: String, frames := 30) -> void:
	for i in frames:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/ui_%s.png" % [_out, name])


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_out = args[0]
	await process_frame
	var game: Node = root.get_node("Game")
	game.selected_map = game.maps.size() - 1  # Valley Town
	game.set_drone(&"dji_fpv")
	game.view_mode = GameEnums.ViewMode.THIRD_PERSON
	game.weather_preset = WeatherState.Preset.THUNDERSTORM
	game.mission_enabled = true
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	var tabs: Array = main.main_menu.find_children("*", "Button", true, false).filter(
			func(b: Button) -> bool: return b.theme_type_variation == &"TabButton")
	for i in tabs.size():
		(tabs[i] as Button).button_pressed = true
		await _shot("menu_%d" % i)
	(tabs[0] as Button).button_pressed = true
	# Desktop look to the right at the drone display pad.
	main.rig._desktop_yaw = deg_to_rad(-38)
	await _shot("showcase")
	main.rig._desktop_yaw = 0.0
	main.main_menu.show_loading(true, "Loading Valley Town (built-in)...")
	main.main_menu.set_progress(0.62)
	await _shot("loading", 90)
	main.main_menu.show_loading(false)
	main._start_game()
	while main.state != main.State.PLAYING:
		await process_frame
	var drone: Drone = main._drone
	drone.global_position += Vector3(0, 8, 0)
	await _shot("storm_third", 60)
	drone.global_position = main._course.gate_transform(1).origin + Vector3(0, 2, 12)
	await _shot("course", 40)
	drone.strike_by_lightning()
	await _shot("lightning", 2)
	main._pause()
	await _shot("pause", 30)
	quit()
