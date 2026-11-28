class_name MainMenu
extends MenuBase
## Start menu (tabs: Fly / Drone / Weather / Settings / Credits) and the
## loading screen: an aerial preview of the map slowly panning, with map,
## drone, weather and mission stats and a rotating tip.

signal start_requested
signal quit_requested

const WP := WeatherState.Preset

var _body: VBoxContainer
var _loading: HBoxContainer
var _loading_label: Label
var _progress: ProgressBar
var _percent: Label
var _tip: Label
var _footer_tip: Label
var _weather_status: Label
var _load_preview: TextureRect
var _load_clip: Control
var _load_time := 0.0
var _tip_index := 0


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	panel.add_child(root)

	# Header: logo, subtitle, version.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 18)
	root.add_child(header)
	var logo := make_label("◢◤", 44, ACCENT, true)
	header.add_child(logo)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", -6)
	titles.add_child(make_label("DRONE FPV", 46, TEXT, true))
	titles.add_child(make_label("VR flight simulator", 20, MUTED))
	header.add_child(titles)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var version := make_label(Game.version_text(), 30, Color(1.0, 0.85, 0.3), true)
	version.name = "Version"
	version.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(version)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 14)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_body)
	var tab_row := VBoxContainer.new()
	_body.add_child(tab_row)
	var pages_box := VBoxContainer.new()
	pages_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var pages := add_tabs(tab_row, pages_box, PackedStringArray(["FLY", "DRONE", "WEATHER", "SETTINGS", "CREDITS"]))
	_body.add_child(pages_box)
	_build_fly(pages[0])
	_build_drone(pages[1])
	_build_weather(pages[2])
	_build_settings(pages[3])
	_build_credits(pages[4])

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 16)
	_body.add_child(footer)
	_footer_tip = make_label("", 20, MUTED)
	_footer_tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer_tip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(_footer_tip)
	add_button(footer, "Quit", func() -> void: quit_requested.emit()).custom_minimum_size = Vector2(150, 76)
	var start := add_button(footer, "START FLIGHT  ▶", func() -> void: start_requested.emit(), &"PrimaryButton")
	start.custom_minimum_size = Vector2(440, 76)
	start.add_theme_font_size_override("font_size", 34)

	_build_loading(root)
	Game.weather_status.connect(_on_weather_status)
	_tip_index = randi() % MenuInfo.TIPS.size()
	refresh()


# --------------------------------------------------------------------------
# Pages
# --------------------------------------------------------------------------
func _columns(page: Control, left_ratio := 1.0) -> Array[VBoxContainer]:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	page.add_child(row)
	var out: Array[VBoxContainer] = []
	for ratio in [left_ratio, 1.0]:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 14)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.size_flags_stretch_ratio = ratio
		row.add_child(col)
		out.append(col)
	return out


func _build_fly(page: Control) -> void:
	var cols := _columns(page, 0.95)
	var world := add_card(cols[0], "World")
	add_cycler(world, "Map", func() -> String: return Game.current_map().get("title", "?"), _step_map)
	add_info(world, "Size", func() -> String: return MenuInfo.map_size_text(Game.current_map()))

	var flight := add_card(cols[0], "Flight")
	add_cycler(flight, "View", func() -> String: return GameEnums.VIEW_NAMES[Game.view_mode], _step_view)
	add_cycler(flight, "Mode", func() -> String: return GameEnums.FLIGHT_NAMES[Game.flight_mode], _step_flight)

	var mission := add_card(cols[0], "Mission")
	var mission_card := mission.get_parent() as Control
	add_toggle(mission, "Ring time-trial (16 rings)",
			func() -> bool: return Game.mission_enabled, func(on: bool) -> void: Game.mission_enabled = on)
	add_info(mission, "Medals", func() -> String:
		var m := RaceCourse.valley_medals(MenuInfo.top_speed(Game.drone_spec()))
		return "Gold %s · Silver %s · Bronze %s" % [RaceLogic.format_time(m[0]), RaceLogic.format_time(m[1]), RaceLogic.format_time(m[2])], WARM)
	add_info(mission, "Your best with this drone", func() -> String:
		return RaceLogic.format_time(RaceLogic.best_time("valley_rings", String(Game.selected_drone))))
	bind(func() -> void: mission_card.visible = _is_valley())
	var no_mission := add_card(cols[0], "Free flight")
	var no_mission_card := no_mission.get_parent() as Control
	var free := make_label("Explore the scan at your own pace. Missions are on Valley Town.", 22, MUTED)
	free.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	no_mission.add_child(free)
	bind(func() -> void: no_mission_card.visible = not _is_valley())

	var inset := PanelContainer.new()
	inset.theme_type_variation = &"Inset"
	inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols[1].add_child(inset)
	var preview := TextureRect.new()
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	preview.clip_contents = true
	inset.add_child(preview)
	var overlay := VBoxContainer.new()
	overlay.alignment = BoxContainer.ALIGNMENT_END
	overlay.add_theme_constant_override("separation", 0)
	inset.add_child(overlay)
	var title := make_label("", 40, Color.WHITE, true)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	overlay.add_child(title)
	var sub := make_label("", 22, Color(0.9, 0.93, 0.97))
	sub.add_theme_constant_override("outline_size", 8)
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	overlay.add_child(sub)
	bind(func() -> void:
		var e := Game.current_map()
		preview.texture = load_preview(e.get("id", ""))
		title.text = "  " + str(e.get("title", ""))
		sub.text = "   %s   ·   %s   ·   %s" % [MenuInfo.map_kind_text(e), Game.drone_spec().display_name,
				Game.current_weather().condition_text()])


func _build_drone(page: Control) -> void:
	var cols := _columns(page, 1.1)
	var card := add_card(cols[0], "Aircraft", true)
	add_cycler(card, "Drone", func() -> String: return Game.drone_spec().display_name, _step_drone)
	var blurb := make_label("", 23, Color(0.8, 0.84, 0.9))
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(0, 96)
	card.add_child(blurb)
	bind(func() -> void: blurb.text = MenuInfo.drone_blurb(Game.drone_spec()))
	add_info(card, "Weight / size", func() -> String: return MenuInfo.size_text(Game.drone_spec()))
	add_info(card, "Top speed", func() -> String:
		var v := MenuInfo.top_speed(Game.drone_spec())
		return "%d m/s  (%d km/h)" % [int(v), int(v * 3.6)])
	add_info(card, "Holds position in wind up to", func() -> String:
		return "%d m/s" % int(MenuInfo.wind_limit(Game.drone_spec())))
	add_info(card, "Flight modes", func() -> String: return MenuInfo.modes_text(Game.drone_spec()))
	add_info(card, "Flyer (line of sight) view", func() -> String:
		return "yes" if Game.drone_spec().allows_flyer else "goggles only")

	var stats := add_card(cols[1], "Performance", true)
	add_stat_bar(stats, "Top speed", func() -> float: return MenuInfo.top_speed(Game.drone_spec()) / 40.0)
	add_stat_bar(stats, "Agility", func() -> float: return MenuInfo.agility(Game.drone_spec()), Color(0.75, 0.5, 1.0))
	add_stat_bar(stats, "Wind resistance", func() -> float: return MenuInfo.wind_limit(Game.drone_spec()) / 30.0, GOOD)
	add_stat_bar(stats, "Easy to fly", func() -> float: return MenuInfo.ease(Game.drone_spec()), WARM)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats.add_child(gap)
	var hint := make_label("Look right ▶  your drone is on the display pad.", 22, ACCENT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats.add_child(hint)


func _build_weather(page: Control) -> void:
	var cols := _columns(page)
	var pick := add_card(cols[0], "Conditions", true)
	add_cycler(pick, "Weather", func() -> String: return WeatherState.PRESET_NAMES[Game.weather_preset],
			func(dir: int) -> void: Game.cycle_weather(dir))
	var live := VBoxContainer.new()
	live.add_theme_constant_override("separation", 12)
	pick.add_child(live)
	add_cycler(live, "Place", func() -> String: return Game.current_place().name,
			func(dir: int) -> void: Game.cycle_weather_place(dir))
	add_button(live, "⟳  Get live weather now", func() -> void: Game.fetch_live_weather())
	_weather_status = make_label("Live weather uses the free Open-Meteo service (only the place's coordinates are sent).", 20, MUTED)
	_weather_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	live.add_child(_weather_status)
	bind(func() -> void: live.visible = Game.weather_preset == WP.LIVE)
	var presets_note := make_label("Presets are repeatable test conditions. Pick Live to fly in the real weather of the map's location or a city.", 21, MUTED)
	presets_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pick.add_child(presets_note)
	bind(func() -> void: presets_note.visible = Game.weather_preset != WP.LIVE)

	var now := add_card(cols[1], "Now", true)
	var cond := make_label("", 40, TEXT, true)
	now.add_child(cond)
	bind(func() -> void:
		var w := Game.current_weather()
		cond.text = w.condition_text()
		cond.add_theme_color_override("font_color", TEXT.lerp(WARM, w.severity())))
	add_info(now, "Wind", func() -> String:
		var w := Game.current_weather()
		return "%.1f m/s from %s" % [w.wind_speed, WeatherState.compass(w.wind_dir_deg)])
	add_info(now, "Gusts", func() -> String: return "%.1f m/s" % Game.current_weather().gust_speed)
	add_info(now, "Rain", func() -> String:
		var r := Game.current_weather().rain_mm_h
		return "%.1f mm/h" % r if r > 0.05 else "none")
	add_info(now, "Clouds", func() -> String: return "%d %%" % int(Game.current_weather().cloud_cover * 100.0))
	add_info(now, "Temperature", func() -> String: return "%.0f °C" % Game.current_weather().temperature_c)
	add_info(now, "Your drone holds up to", func() -> String:
		var lim := MenuInfo.wind_limit(Game.drone_spec())
		var gust := Game.current_weather().gust_speed
		return "%d m/s  %s" % [int(lim), "✔" if gust < lim * 0.8 else "⚠ risky"])
	var warn := make_label("⚡ Thunderstorm: above %d m lightning can strike your drone." % int(WeatherPhysics.LIGHTNING_MIN_HEIGHT), 22, WARM)
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	now.add_child(warn)
	bind(func() -> void: warn.visible = Game.current_weather().thunderstorm)


func _build_settings(page: Control) -> void:
	var cols := _columns(page)
	var display := add_card(cols[0], "Display", true)
	add_cycler(display, "Graphics", func() -> String: return GameEnums.QUALITY_NAMES[Game.quality],
			func(dir: int) -> void: Game.cycle_quality(dir))
	add_toggle(display, "Show flight data",
			func() -> bool: return Game.show_flight_data, func(on: bool) -> void: Game.show_flight_data = on)
	add_toggle(display, "FPV horizon tilts with drone (intense)",
			func() -> bool: return Game.fpv_follow_attitude, func(on: bool) -> void: Game.fpv_follow_attitude = on)
	var controls := add_card(cols[1], "Controls", true)
	for pair: Array in _controls_help():
		add_info(controls, pair[0], func() -> String: return pair[1])


func _build_credits(page: Control) -> void:
	var card := add_card(page, "Credits", true)
	var credits := RichTextLabel.new()
	credits.bbcode_enabled = true
	credits.size_flags_vertical = Control.SIZE_EXPAND_FILL
	credits.scroll_active = true
	credits.text = Game.credits_text()
	card.add_child(credits)


# --------------------------------------------------------------------------
# Loading screen
# --------------------------------------------------------------------------
func _build_loading(root: Container) -> void:
	_loading = HBoxContainer.new()
	_loading.add_theme_constant_override("separation", 26)
	_loading.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_loading.visible = false
	root.add_child(_loading)

	var inset := PanelContainer.new()
	inset.theme_type_variation = &"Inset"
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.size_flags_stretch_ratio = 1.45
	_loading.add_child(inset)
	_load_clip = Control.new()
	_load_clip.clip_contents = true
	inset.add_child(_load_clip)
	_load_preview = TextureRect.new()
	_load_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_load_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_load_clip.add_child(_load_preview)

	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 14)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loading.add_child(side)
	side.add_child(make_caption("Loading", ACCENT))
	var title := make_label("", 44, TEXT, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(title)
	var kind := make_label("", 22, MUTED)
	side.add_child(kind)
	bind(func() -> void:
		title.text = str(Game.current_map().get("title", ""))
		kind.text = MenuInfo.map_kind_text(Game.current_map()))
	var card := add_card(side, "Flight plan")
	add_info(card, "Area", func() -> String: return MenuInfo.map_size_text(Game.current_map()))
	add_info(card, "Detail", func() -> String: return MenuInfo.map_detail_text(Game.current_map()))
	add_info(card, "Drone", func() -> String: return Game.drone_spec().display_name, ACCENT)
	add_info(card, "Mode / view", func() -> String:
		return "%s · %s" % [GameEnums.FLIGHT_NAMES[Game.flight_mode], GameEnums.VIEW_NAMES[Game.view_mode]])
	add_info(card, "Weather", func() -> String:
		var w := Game.current_weather()
		return "%s · %d m/s" % [w.condition_text(), int(w.wind_speed)])
	add_info(card, "Mission", func() -> String:
		if not (_is_valley() and Game.mission_enabled):
			return "Free flight"
		var best := RaceLogic.best_time("valley_rings", String(Game.selected_drone))
		return "16 rings · best %s" % RaceLogic.format_time(best), WARM)

	var tip_card := add_card(side, "Tip")
	_tip = make_label("", 22, TEXT)
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_card.add_child(_tip)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(gap)
	_loading_label = make_label("Loading...", 24, MUTED)
	side.add_child(_loading_label)
	var bar_row := HBoxContainer.new()
	bar_row.add_theme_constant_override("separation", 14)
	side.add_child(bar_row)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(0, 22)
	_progress.max_value = 1.0
	_progress.step = 0.001
	_progress.show_percentage = false
	_progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar_row.add_child(_progress)
	_percent = make_label("0 %", 26, ACCENT, true)
	_percent.custom_minimum_size = Vector2(90, 0)
	_percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar_row.add_child(_percent)


func show_loading(active: bool, text := "Loading...") -> void:
	_body.visible = not active
	_loading.visible = active
	_loading_label.text = text
	_progress.value = 0.0
	_percent.text = "0 %"
	_load_time = 0.0
	if active:
		_load_preview.texture = load_preview(Game.current_map().get("id", ""))
		_next_tip()
		refresh()


func set_progress(value: float, text := "") -> void:
	_progress.value = value
	_percent.text = "%d %%" % int(value * 100.0)
	if text != "":
		_loading_label.text = text


func _process(delta: float) -> void:
	if _loading == null or not _loading.visible:
		return
	_load_time += delta
	# Slow "Ken Burns" drift over the aerial preview.
	var size := _load_clip.size
	var z := 1.12 + 0.08 * sin(_load_time * 0.25)
	_load_preview.size = size * z
	_load_preview.position = -(size * (z - 1.0)) * Vector2(0.5 + 0.45 * sin(_load_time * 0.31), 0.5 + 0.45 * cos(_load_time * 0.23))
	if fmod(_load_time, 6.0) < delta:
		_next_tip()


func _next_tip() -> void:
	_tip_index = (_tip_index + 1) % MenuInfo.TIPS.size()
	_tip.text = MenuInfo.TIPS[_tip_index]
	_footer_tip.text = "Tip: " + MenuInfo.TIPS[_tip_index]


# --------------------------------------------------------------------------
# Actions
# --------------------------------------------------------------------------
func _on_weather_status(ok: bool, text: String) -> void:
	_weather_status.text = text
	_weather_status.add_theme_color_override("font_color", MUTED if ok else BAD)
	refresh()


func _is_valley() -> bool:
	return Game.current_map().get("scene", "x") == ""


func _step_map(dir: int) -> void:
	var count := Game.maps.size()
	if count > 0:
		Game.selected_map = posmod(Game.selected_map + dir, count)
		if Game.weather_preset == WP.LIVE:
			Game.weather_place = -1
			Game.live_weather = null
			Game.fetch_live_weather()


func _step_drone(dir: int) -> void:
	var ids := DroneCatalog.ORDER
	Game.set_drone(ids[posmod(ids.find(Game.selected_drone) + dir, ids.size())])


func _step_view(dir: int) -> void:
	var views := Game.available_views()
	Game.set_view_mode(views[posmod(views.find(Game.view_mode) + dir, views.size())])


func _step_flight(dir: int) -> void:
	var modes := Game.drone_spec().flight_modes
	Game.set_flight_mode(modes[posmod(modes.find(Game.flight_mode) + dir, modes.size())])


static func _controls_help() -> Array:
	return [
		["Left stick", "throttle / yaw"],
		["Right stick", "pitch / roll  (Mode 2)"],
		["A  /  B", "flight mode  /  reset drone"],
		["Y", "change view"],
		["Right grip", "recenter view"],
		["Menu", "pause"],
		["Desktop", "WASD + arrows · V M R · Esc"],
	]
