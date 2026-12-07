extends RefCounted

const BASE_THEME_PATH := "res://themes/jrpg_theme.tres"
const UILayout = preload("res://scripts/core/ui_layout.gd")

const IVORY := Color("fff8e8")
const PARCHMENT := Color("f8e9c8")
const PARCHMENT_LIGHT := Color("fff3d6")
const HONEY := Color("d59a2f")
const HONEY_LIGHT := Color("f2c65a")
const HONEY_DARK := Color("a96b1f")
const INK := Color("422f24")
const INK_SOFT := Color("73543d")
const SKY := Color("62aecd")
const SKY_LIGHT := Color("d9f2fa")
const LEAF := Color("65a85d")
const LEAF_LIGHT := Color("dff1d7")
const ROSE := Color("c95763")
const ROSE_LIGHT := Color("f7d8da")
const SHADOW := Color(0.23, 0.12, 0.04, 0.24)


static func get_ui_font() -> Font:
	if ResourceLoader.exists(BASE_THEME_PATH):
		var loaded: Resource = load(BASE_THEME_PATH)
		if loaded is Theme:
			var base_theme: Theme = loaded
			if base_theme.default_font != null:
				return base_theme.default_font
	var system_font := SystemFont.new()
	system_font.font_names = PackedStringArray([
		"Noto Sans SC",
		"Microsoft YaHei UI",
		"Microsoft YaHei",
		"Source Han Sans SC",
		"Noto Sans CJK SC",
		"sans-serif",
	])
	system_font.allow_system_fallback = true
	return system_font


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = get_ui_font()
	theme.default_font_size = 22

	theme.set_stylebox("panel", "Panel", panel_style())
	theme.set_stylebox("panel", "PanelContainer", panel_style())
	theme.set_color("font_color", "Label", INK)
	theme.set_color("font_shadow_color", "Label", Color(1, 1, 1, 0.28))
	theme.set_constant("shadow_offset_x", "Label", 1)
	theme.set_constant("shadow_offset_y", "Label", 1)

	theme.set_stylebox("normal", "Button", button_style(PARCHMENT_LIGHT, HONEY, 11))
	theme.set_stylebox("hover", "Button", button_style(Color("fff5d9"), SKY, 11))
	theme.set_stylebox("pressed", "Button", button_style(Color("f1ce72"), HONEY_DARK, 11))
	theme.set_stylebox("disabled", "Button", button_style(Color("e8ddc8"), Color("bca98c"), 11))
	theme.set_stylebox("focus", "Button", focus_style())
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_hover_color", "Button", Color("2f5361"))
	theme.set_color("font_pressed_color", "Button", Color("3c2a18"))
	theme.set_color("font_disabled_color", "Button", Color("9b8a77"))
	theme.set_font_size("font_size", "Button", 22)
	theme.set_constant("outline_size", "Button", 0)

	theme.set_stylebox("background", "ProgressBar", bar_background())
	theme.set_stylebox("fill", "ProgressBar", bar_fill(LEAF))
	theme.set_color("font_color", "ProgressBar", INK)
	theme.set_font_size("font_size", "ProgressBar", 16)

	theme.set_constant("separation", "VBoxContainer", 7)
	theme.set_constant("separation", "HBoxContainer", 8)
	theme.set_constant("h_separation", "GridContainer", 8)
	theme.set_constant("v_separation", "GridContainer", 6)

	theme.set_stylebox("scroll", "VScrollBar", bar_background())
	theme.set_stylebox("grabber", "VScrollBar", bar_fill(HONEY))
	theme.set_stylebox("grabber_highlight", "VScrollBar", bar_fill(HONEY_LIGHT))
	theme.set_stylebox("grabber_pressed", "VScrollBar", bar_fill(HONEY_DARK))
	return theme


static func panel_style(
	bg_color: Color = IVORY,
	border_color: Color = HONEY,
	radius: int = 15,
	shadow: bool = true
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 14.0
	style.content_margin_top = 10.0
	style.content_margin_right = 14.0
	style.content_margin_bottom = 10.0
	if shadow:
		style.shadow_color = SHADOW
		style.shadow_size = 8
		style.shadow_offset = Vector2(0, 4)
	return style


static func button_style(
	bg_color: Color,
	border_color: Color,
	radius: int = 11
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12.0
	style.content_margin_top = 6.0
	style.content_margin_right = 12.0
	style.content_margin_bottom = 6.0
	style.shadow_color = Color(0.22, 0.12, 0.04, 0.14)
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 2)
	return style


static func touch_style(
	bg_color: Color = Color(1.0, 0.97, 0.86, 0.66),
	border_color: Color = Color(0.83, 0.60, 0.18, 0.75),
	radius: int = 16
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0.18, 0.10, 0.04, 0.22)
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 3)
	return style


static func round_touch_style() -> StyleBoxFlat:
	var style := touch_style(Color(1.0, 0.91, 0.66, 0.86), HONEY_DARK, 38)
	return style


static func focus_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.12)
	style.border_color = SKY
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.expand_margin_left = 2.0
	style.expand_margin_top = 2.0
	style.expand_margin_right = 2.0
	style.expand_margin_bottom = 2.0
	return style


static func bar_background() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("e5d5b6")
	style.border_color = Color("c4a36b")
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	return style


static func bar_fill(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(5)
	return style


static func make_label(
	text_value: String,
	font_size: int = 20,
	color: Color = INK
) -> Label:
	var label := Label.new()
	label.text = text_value
	font_size = maxi(UILayout.MIN_BODY_FONT, font_size)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


static func spacer(horizontal: bool, amount: int) -> Control:
	var node := Control.new()
	if horizontal:
		node.custom_minimum_size = Vector2(float(amount), 0.0)
	else:
		node.custom_minimum_size = Vector2(0.0, float(amount))
	return node


static func clear_children(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()


static func make_progress_bar(
	value: int,
	maximum: int,
	fill_color: Color,
	min_height: int = 8
) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = float(maxi(maximum, 1))
	bar.value = float(clampi(value, 0, maxi(maximum, 1)))
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, float(min_height))
	bar.add_theme_stylebox_override("fill", bar_fill(fill_color))
	bar.add_theme_stylebox_override("background", bar_background())
	return bar


static func danger_color(danger: float) -> Color:
	if danger <= 0.0:
		return LEAF
	if danger <= 0.2:
		return SKY
	if danger <= 0.4:
		return HONEY
	if danger <= 0.55:
		return Color("d97a36")
	return ROSE


static func danger_text(danger: float, safe: bool) -> String:
	if safe or danger <= 0.0:
		return "安全区域 · 无暗雷"
	if danger <= 0.2:
		return "暗雷：低危"
	if danger <= 0.4:
		return "暗雷：警戒"
	if danger <= 0.55:
		return "暗雷：高危"
	return "暗雷：极危"
