class_name MenuBase
extends Control
## Shared VR-friendly look and widgets: dark glass panels, cards, tabs,
## big buttons and "< value >" cyclers instead of popups (popups are
## awkward with a laser pointer).

const BG := Color(0.035, 0.045, 0.06, 0.94)
const CARD := Color(0.085, 0.1, 0.13, 0.95)
const CARD_HI := Color(0.12, 0.145, 0.185)
const LINE := Color(0.22, 0.27, 0.34)
const ACCENT := Color(0.25, 0.8, 1.0)
const ACCENT_DIM := Color(0.12, 0.42, 0.56)
const WARM := Color(1.0, 0.62, 0.2)
const GOOD := Color(0.35, 0.95, 0.55)
const BAD := Color(1.0, 0.35, 0.3)
const TEXT := Color(0.93, 0.95, 0.98)
const MUTED := Color(0.56, 0.62, 0.7)

var _refreshers: Array[Callable] = []


func _init() -> void:
	theme = make_theme()


static func _box(bg: Color, radius := 14, border := Color.TRANSPARENT, border_w := 0, margin := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	if border_w > 0:
		s.border_color = border
		s.set_border_width_all(border_w)
	s.anti_aliasing = true
	return s


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 28
	var bold := FontVariation.new()
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 0.6
	t.set_font("font", "HeaderLabel", bold)
	t.set_type_variation("HeaderLabel", "Label")
	t.set_color("font_color", "Label", TEXT)

	var panel := _box(BG, 30, Color(ACCENT, 0.35), 2, 34)
	panel.shadow_color = Color(0, 0, 0, 0.35)
	panel.shadow_size = 12
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_type_variation("Card", "PanelContainer")
	t.set_stylebox("panel", "Card", _box(CARD, 18, LINE, 1, 18))
	t.set_type_variation("Inset", "PanelContainer")
	t.set_stylebox("panel", "Inset", _box(Color(0, 0, 0, 0.35), 14, Color.TRANSPARENT, 0, 6))

	# Buttons: quiet by default, accent outline on hover, filled when pressed.
	var normal := _box(CARD_HI, 14, LINE, 1, 12)
	var hover := _box(Color(0.14, 0.2, 0.26), 14, ACCENT, 2, 12)
	var pressed := _box(ACCENT_DIM, 14, ACCENT, 2, 12)
	var disabled := _box(Color(0.07, 0.08, 0.1), 14, Color.TRANSPARENT, 0, 12)
	for type in ["Button", "CheckButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("hover_pressed", type, pressed)
		t.set_stylebox("disabled", type, disabled)
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, Color.WHITE)
	t.set_stylebox("normal", "CheckButton", _box(Color(0, 0, 0, 0), 14, Color.TRANSPARENT, 0, 12))
	t.set_stylebox("pressed", "CheckButton", _box(Color(0, 0, 0, 0), 14, Color.TRANSPARENT, 0, 12))
	t.set_stylebox("hover_pressed", "CheckButton", hover)

	# Primary call-to-action.
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", _box(Color(0.1, 0.55, 0.78), 16, ACCENT, 2, 14))
	t.set_stylebox("hover", "PrimaryButton", _box(Color(0.16, 0.68, 0.94), 16, Color.WHITE, 2, 14))
	t.set_stylebox("pressed", "PrimaryButton", _box(Color(0.06, 0.4, 0.6), 16, ACCENT, 2, 14))
	t.set_font("font", "PrimaryButton", bold)

	# Round arrow buttons for cyclers.
	t.set_type_variation("ArrowButton", "Button")
	t.set_stylebox("normal", "ArrowButton", _box(CARD_HI, 32, LINE, 1, 6))
	t.set_stylebox("hover", "ArrowButton", _box(Color(0.14, 0.2, 0.26), 32, ACCENT, 2, 6))
	t.set_stylebox("pressed", "ArrowButton", _box(ACCENT_DIM, 32, ACCENT, 2, 6))

	# Tabs: flat text, accent underline when selected.
	t.set_type_variation("TabButton", "Button")
	var tab := StyleBoxFlat.new()
	tab.bg_color = Color(0, 0, 0, 0)
	tab.set_content_margin_all(12)
	tab.content_margin_left = 26
	tab.content_margin_right = 26
	var tab_hover := tab.duplicate() as StyleBoxFlat
	tab_hover.bg_color = Color(1, 1, 1, 0.05)
	tab_hover.set_corner_radius_all(12)
	var tab_on := tab.duplicate() as StyleBoxFlat
	tab_on.bg_color = Color(ACCENT, 0.1)
	tab_on.border_color = ACCENT
	tab_on.border_width_bottom = 4
	tab_on.corner_radius_top_left = 12
	tab_on.corner_radius_top_right = 12
	t.set_stylebox("normal", "TabButton", tab)
	t.set_stylebox("hover", "TabButton", tab_hover)
	t.set_stylebox("pressed", "TabButton", tab_on)
	t.set_stylebox("hover_pressed", "TabButton", tab_on)
	t.set_color("font_color", "TabButton", MUTED)
	t.set_color("font_pressed_color", "TabButton", Color.WHITE)
	t.set_color("font_hover_pressed_color", "TabButton", Color.WHITE)
	t.set_font("font", "TabButton", bold)

	var bar_bg := _box(Color(0, 0, 0, 0.45), 10, Color.TRANSPARENT, 0, 0)
	var bar_fill := _box(ACCENT, 10, Color.TRANSPARENT, 0, 0)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)
	t.set_color("font_color", "ProgressBar", Color.WHITE)
	t.set_font_size("normal_font_size", "RichTextLabel", 22)
	t.set_font_size("bold_font_size", "RichTextLabel", 24)
	t.set_font("bold_font", "RichTextLabel", bold)
	t.set_color("default_color", "RichTextLabel", TEXT)
	return t


func refresh() -> void:
	for r in _refreshers:
		r.call()


## Re-run `fn` on every refresh() (after any button press).
func bind(fn: Callable) -> void:
	_refreshers.append(fn)
	fn.call()


func make_label(text: String, size := 28, color := TEXT, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.theme_type_variation = &"HeaderLabel"
	return l


## Small spaced caps heading, e.g. "WORLD".
func make_caption(text: String, color := MUTED) -> Label:
	var l := make_label(" ".join(text.to_upper().split("")), 18, color, true)
	return l


func add_button(parent: Container, text: String, on_press: Callable, variation := &"") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 64)
	b.theme_type_variation = variation
	b.pressed.connect(func() -> void:
		on_press.call()
		refresh())
	parent.add_child(b)
	return b


## A rounded card with an optional caption; returns its content box.
func add_card(parent: Container, caption := "", expand := false) -> VBoxContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	if expand:
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	if caption != "":
		box.add_child(make_caption(caption))
	return box


## Row "LABEL      (<)  value  (>)". step(dir) is called with -1 / +1.
func add_cycler(parent: Container, label: String, value: Callable, step: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var name_label := make_label(label, 24, MUTED)
	name_label.custom_minimum_size = Vector2(170, 0)
	row.add_child(name_label)
	var prev := add_button(row, "‹", func() -> void: step.call(-1), &"ArrowButton")
	prev.custom_minimum_size = Vector2(64, 64)
	prev.add_theme_font_size_override("font_size", 40)
	var value_label := make_label("", 30, TEXT, true)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.clip_text = true
	value_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(value_label)
	var next := add_button(row, "›", func() -> void: step.call(1), &"ArrowButton")
	next.custom_minimum_size = Vector2(64, 64)
	next.add_theme_font_size_override("font_size", 40)
	parent.add_child(row)
	_refreshers.append(func() -> void: value_label.text = str(value.call()))


func add_toggle(parent: Container, label: String, getter: Callable, setter: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = label
	c.add_theme_font_size_override("font_size", 26)
	c.custom_minimum_size = Vector2(0, 58)
	c.toggled.connect(func(on: bool) -> void:
		setter.call(on)
		refresh())
	parent.add_child(c)
	_refreshers.append(func() -> void: c.set_pressed_no_signal(getter.call()))
	return c


## "Label  [=====-----]" with a 0..1 getter.
func add_stat_bar(parent: Container, label: String, getter: Callable, color := ACCENT) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var l := make_label(label, 22, MUTED)
	l.custom_minimum_size = Vector2(210, 0)
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.001
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 16)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := _box(color, 8, Color.TRANSPARENT, 0, 0)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	parent.add_child(row)
	_refreshers.append(func() -> void: bar.value = clampf(getter.call(), 0.0, 1.0))


## "Key ............ value" line; value from a getter.
func add_info(parent: Container, key: String, value: Callable, value_color := TEXT) -> Label:
	var row := HBoxContainer.new()
	var k := make_label(key, 22, MUTED)
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(k)
	var v := make_label("", 24, value_color, true)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	parent.add_child(row)
	_refreshers.append(func() -> void: v.text = str(value.call()))
	return v


## Horizontal tab bar; returns the page containers in order. Only the
## selected page is visible.
func add_tabs(bar_parent: Container, page_parent: Container, names: PackedStringArray) -> Array[Control]:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	bar_parent.add_child(bar)
	var group := ButtonGroup.new()
	var pages: Array[Control] = []
	for i in names.size():
		var page := MarginContainer.new()
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.visible = i == 0
		page_parent.add_child(page)
		pages.append(page)
		var b := Button.new()
		b.text = names[i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == 0
		b.theme_type_variation = &"TabButton"
		b.custom_minimum_size = Vector2(0, 62)
		b.add_theme_font_size_override("font_size", 26)
		b.toggled.connect(func(on: bool) -> void:
			page.visible = on
			if on:
				refresh())
		bar.add_child(b)
	return pages


static func load_preview(map_id: String) -> Texture2D:
	var path := "res://assets/previews/%s.jpg" % map_id
	return load(path) as Texture2D if ResourceLoader.exists(path) else null
