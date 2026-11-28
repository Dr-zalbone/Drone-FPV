extends SceneTree
## Landing detection, pilot walk-over and in-flight drone swap, in the real
## main scene on Valley Town:
##   godot --headless --path . --script res://tests/test_landing.gd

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


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	await process_frame
	var game: Node = root.get_node("Game")
	game.selected_map = game.maps.size() - 1
	game.set_drone(&"dji_fpv")
	game.weather_preset = WeatherState.Preset.CLEAR
	game.mission_enabled = false
	check(GameEnums.ViewMode.FLYER in game.available_views(), "flyer view offered for the DJI FPV")
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main._start_game()
	while main.state != main.State.PLAYING:
		await process_frame
	var drone: Drone = main._drone
	await _frames(90)
	check(drone.landed, "drone on its pad counts as landed")
	var pilot_start: Vector3 = main.rig.pilot_transform.origin

	# Take off: no longer landed.
	main.set_physics_process(false)  # keep FlightInput from overriding the test input
	drone.input = Vector4(0, 1, 0, 0)
	await _frames(60)
	check(not drone.landed, "climbing drone is not landed")

	# Put it down 40 m away on open ground and cut the throttle.
	var spot := pilot_start + Vector3(40, 0, -10)
	spot.y = TestField.height_at(spot.x, spot.z) + 3.0
	drone.global_position = spot
	drone.linear_velocity = Vector3.ZERO
	drone.reset_physics_interpolation()
	main.set_physics_process(false)  # keep FlightInput from overriding the test input
	drone.input = Vector4(0, -1, 0, 0)
	await _frames(240)
	drone.input = Vector4.ZERO
	await _frames(90)
	check(drone.landed, "drone landed at the new spot (v=%.2f)" % drone.linear_velocity.length())
	await process_frame
	var pilot_now: Vector3 = main.rig.pilot_transform.origin
	var gap := Vector2(pilot_now.x - drone.global_position.x, pilot_now.z - drone.global_position.z).length()
	check(pilot_now.distance_to(pilot_start) > 20.0, "pilot walked over (moved %.1f m)" % pilot_now.distance_to(pilot_start))
	check(gap > 1.5 and gap < 6.0, "pilot stands next to the drone (%.1f m)" % gap)
	var to_drone := (drone.global_position - pilot_now) * Vector3(1, 0, 1)
	var facing: Vector3 = -main.rig.pilot_transform.basis.z
	check(facing.dot(to_drone.normalized()) > 0.9, "pilot faces the drone")
	check(absf(pilot_now.y - TestField.height_at(pilot_now.x, pilot_now.z)) < 1.0, "pilot stands on the ground")

	# Swap while landed, from the pause menu.
	main._pause()
	check(main.pause_menu.can_swap_drone.call(), "pause menu allows swapping while landed")
	var before: Vector3 = drone.global_position
	main.pause_menu.swap_drone_requested.emit(1)
	await process_frame
	var swapped: Drone = main._drone
	check(swapped != drone and swapped.spec.id == &"flycart", "swapped to the next drone (%s)" % swapped.spec.id)
	check(Vector2(swapped.global_position.x - before.x, swapped.global_position.z - before.z).length() < 0.1, "new drone in the same spot")
	check(main.rig.drone == swapped and main.rig.hud.drone == swapped, "rig and HUD follow the new drone")
	main._resume()

	# Flying drones cannot be swapped.
	swapped.input = Vector4(0, 1, 0, 0)
	main.set_physics_process(false)
	await _frames(60)
	main._pause()
	check(not main.pause_menu.can_swap_drone.call(), "no swap while flying")
	main.pause_menu.swap_drone_requested.emit(1)
	await process_frame
	check(main._drone == swapped, "swap request ignored in the air")
	main._resume()

	game.mission_enabled = true
	game.save_settings()
	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
