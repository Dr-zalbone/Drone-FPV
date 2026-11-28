extends SceneTree
## Measuring tape: text, click sequence and the pause-menu flow in the main
## scene on Valley Town, measuring the lookout's height above the valley.
##   godot --headless --path . --script res://tests/test_measure.gd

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
	var tape_script: GDScript = load("res://scripts/ui/measure_tape.gd")
	var t: String = tape_script.distance_text(Vector3.ZERO, Vector3(3, 4, 0))
	check(t.begins_with("5.00 m") and t.contains("↕ 4.00 m") and t.contains("↔ 3.00 m"), "distance text: " + t)
	check(tape_script.distance_text(Vector3.ZERO, Vector3(0, 0, 250)).begins_with("250 m"), "long distances in whole metres")

	var game: Node = root.get_node("Game")
	game.selected_map = game.maps.size() - 1
	game.mission_enabled = true
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main._start_game()
	while main.state != main.State.PLAYING:
		await process_frame
	var tape: Node3D = main.tape
	check(not tape.visible, "tape hidden while flying")

	main._pause()
	main.pause_menu.measure_requested.emit()
	check(main._measuring and tape.active and not main.pause_panel.visible, "Measure opens the tape and hides the pause panel")
	# Lookout pad top to the valley floor below the town.
	var top := Vector3(TestField.LOOKOUT.x, TestField.LOOKOUT_HEIGHT, TestField.LOOKOUT.y)
	var low := Vector3(TestField.TOWN_CENTER.x, TestField.TOWN_HEIGHT, TestField.TOWN_CENTER.y)
	tape.place(top)
	check(tape.last.is_empty(), "one point is not a measurement yet")
	tape.place(low)
	check(tape.last.size() == 2, "two points make a measurement")
	var rise := absf(tape.last[0].y - tape.last[1].y)
	check(absf(rise - (TestField.LOOKOUT_HEIGHT - TestField.TOWN_HEIGHT)) < 0.01, "vertical part %.2f m" % rise)
	tape.place(low)
	check(tape.last[0] == top, "third click starts a new measurement")
	await process_frame
	await process_frame

	main._toggle_pause()
	check(not main._measuring and not tape.active and main.pause_panel.visible and main.state == main.State.PAUSED,
			"Menu / Esc goes back to the pause menu")
	main._toggle_pause()
	check(main.state == main.State.PLAYING, "and again resumes")
	main._pause()
	main.pause_menu.measure_requested.emit()
	main._exit_to_menu()
	check(not tape.active and not main._measuring, "leaving to the main menu puts the tape away")
	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
