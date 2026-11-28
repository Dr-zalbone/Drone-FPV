class_name PauseMenu
extends MenuBase
## In-flight menu: flight options on the left, mission and weather on the
## right, big Resume button.

signal resume_requested
signal reset_requested
signal exit_requested
signal restart_mission_requested
## Swap to the previous/next drone (only while the drone is landed).
signal swap_drone_requested(dir: int)
## Open the measuring tape (map scale checks).
signal measure_requested

## Set by main while a race course exists.
var course: RaceCourse
## Set by main: returns true while the drone sits landed.
var can_swap_drone := func() -> bool: return false


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	panel.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	header.add_child(make_label("❚❚  PAUSED", 42, TEXT, true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var where := make_label("", 22, MUTED)
	where.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(where)
	bind(func() -> void:
		where.text = "%s  ·  %s" % [Game.current_map().get("title", ""), Game.drone_spec().display_name])

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 14)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.15
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 14)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)

	var flight := add_card(left, "Flight", true)
	add_cycler(flight, "Drone", func() -> String: return Game.drone_spec().display_name,
		func(dir: int) -> void:
			if can_swap_drone.call():
				swap_drone_requested.emit(dir))
	var swap_hint := make_label("Land the drone to swap it", 20, WARM)
	swap_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flight.add_child(swap_hint)
	bind(func() -> void: swap_hint.visible = not can_swap_drone.call())
	add_cycler(flight, "View", func() -> String: return GameEnums.VIEW_NAMES[Game.view_mode],
			func(_dir: int) -> void: Game.cycle_view_mode())
	add_cycler(flight, "Mode", func() -> String: return GameEnums.FLIGHT_NAMES[Game.flight_mode],
			func(_dir: int) -> void: Game.cycle_flight_mode())
	add_cycler(flight, "Graphics", func() -> String: return GameEnums.QUALITY_NAMES[Game.quality],
			func(dir: int) -> void: Game.cycle_quality(dir))
	add_cycler(flight, "Weather", func() -> String: return WeatherState.PRESET_NAMES[Game.weather_preset],
			func(dir: int) -> void: Game.cycle_weather(dir))
	add_toggle(flight, "Show flight data",
			func() -> bool: return Game.show_flight_data,
			func(on: bool) -> void: Game.show_flight_data = on)
	add_toggle(flight, "FPV horizon tilts with drone",
			func() -> bool: return Game.fpv_follow_attitude,
			func(on: bool) -> void: Game.fpv_follow_attitude = on)

	var mission := add_card(right, "Mission")
	var mission_card := mission.get_parent() as Control
	var status := make_label("", 26, TEXT, true)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mission.add_child(status)
	add_button(mission, "↺  Restart run", func() -> void: restart_mission_requested.emit())
	bind(func() -> void:
		mission_card.visible = course != null and is_instance_valid(course)
		if mission_card.visible:
			status.text = course.status_text())

	var weather := add_card(right, "Weather", true)
	var cond := make_label("", 30, TEXT, true)
	weather.add_child(cond)
	var detail := make_label("", 21, MUTED)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	weather.add_child(detail)
	bind(func() -> void:
		var w := Game.current_weather()
		cond.text = w.condition_text() + (("  ·  " + w.location_name) if w.location_name != "" else "")
		cond.add_theme_color_override("font_color", TEXT.lerp(WARM, w.severity()))
		detail.text = w.describe()
		if w.thunderstorm:
			detail.text += "\n⚡ Lightning risk above %d m." % int(WeatherPhysics.LIGHTNING_MIN_HEIGHT))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	root.add_child(row)
	add_button(row, "Main menu", func() -> void: exit_requested.emit()).custom_minimum_size = Vector2(220, 72)
	add_button(row, "Reset drone", func() -> void: reset_requested.emit()).custom_minimum_size = Vector2(220, 72)
	add_button(row, "📏 Measure", func() -> void: measure_requested.emit()).custom_minimum_size = Vector2(200, 72)
	var resume := add_button(row, "RESUME  ▶", func() -> void: resume_requested.emit(), &"PrimaryButton")
	resume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resume.custom_minimum_size = Vector2(0, 72)
	resume.add_theme_font_size_override("font_size", 32)
	refresh()
