class_name Sc3UiStyle
extends RefCounted

const INK := Color("20304a")
const INK_SOFT := Color("58667a")
const INK_FAINT := Color("7e8795")
const PAPER := Color("f3ead5")
const PAPER_LIGHT := Color("fff9ec")
const PAPER_DEEP := Color("e6d4ae")
const PAPER_HOVER := Color("fff3d6")
const PAPER_SELECTED := Color("e1b75f")
const PAPER_DISABLED := Color("ece3cf")
const GOLD := Color("bd9141")
const GOLD_DARK := Color("806126")
const TEAL := Color("28777c")
const TEAL_DARK := Color("17555c")
const CORAL := Color("b7543b")
const RED := Color("8f2f27")
const BLUE := Color("315f9a")
const GREEN := Color("3f7651")
const WHITE := Color("fffdf5")
const STAGE := Color("fff6df")
const MODAL := Color("1c2536")
const SHADOW := Color(0.018, 0.027, 0.045, 0.72)

const GAP_XS := 4
const GAP_S := 8
const GAP_M := 12
const GAP_L := 16
const RADIUS_WINDOW := 6
const RADIUS_CARD := 4
const RADIUS_CONTROL := 3
const PAD_WINDOW := Vector2(22, 16)
const PAD_CARD := 14
const PAD_STAGE := 9
const ROW := 40
const TITLE_SIZE := 28
const BODY_SIZE := 17
const CAPTION_SIZE := 14


class FrameArt extends Control:
	var panel_margin := Vector2(22, 16)
	var inset := 6.0
	var line_color := Color("bd9141")
	var stud_color := Color("806126")

	func _init(outer_margin: Vector2 = Vector2(22, 16)) -> void:
		panel_margin = outer_margin
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		# PanelContainer insets this child by the window content margin, so the
		# hairline is drawn back out to a fixed inset from the window edge.
		var origin := Vector2(inset, inset) - panel_margin
		var rect := Rect2(origin, size - origin * 2.0)
		if rect.size.x <= 8.0 or rect.size.y <= 8.0:
			return
		var hairline := StyleBoxFlat.new()
		hairline.draw_center = false
		hairline.border_color = line_color
		hairline.set_border_width_all(1)
		hairline.set_corner_radius_all(RADIUS_CARD)
		hairline.draw(get_canvas_item(), rect)
		var stud := 4.0
		for corner in [rect.position, Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), rect.end]:
			draw_colored_polygon(PackedVector2Array([
				corner + Vector2(0, -stud),
				corner + Vector2(stud, 0),
				corner + Vector2(0, stud),
				corner + Vector2(-stud, 0),
			]), stud_color)


static func make_theme(font_size: int = BODY_SIZE) -> Theme:
	var palette := Theme.new()
	palette.default_font_size = font_size
	var normal := control_box(PAPER_LIGHT, GOLD_DARK)
	var hover := control_box(PAPER_HOVER, TEAL_DARK)
	var pressed := control_box(PAPER_SELECTED, GOLD_DARK)
	var disabled := control_box(PAPER_DISABLED, Color("b3a78f"))
	var focus := box(Color.TRANSPARENT, TEAL, 2, RADIUS_CONTROL, 0)
	for type in ["Button", "OptionButton", "ItemList", "PopupMenu", "Label", "RichTextLabel",
			"LineEdit", "SpinBox", "CheckBox", "CheckButton"]:
		palette.set_color("font_color", type, INK)
		palette.set_color("default_color", type, INK)
		palette.set_color("font_hover_color", type, TEAL_DARK)
		palette.set_color("font_hover_pressed_color", type, TEAL_DARK)
		palette.set_color("font_pressed_color", type, INK)
		palette.set_color("font_focus_color", type, TEAL_DARK)
		palette.set_color("font_selected_color", type, INK)
		palette.set_color("font_disabled_color", type, INK_FAINT)
	for type in ["Button", "OptionButton", "LineEdit", "SpinBox", "CheckBox", "CheckButton"]:
		palette.set_stylebox("normal", type, normal)
		palette.set_stylebox("hover", type, hover)
		palette.set_stylebox("pressed", type, pressed)
		palette.set_stylebox("disabled", type, disabled)
		palette.set_stylebox("focus", type, focus)
		palette.set_stylebox("hover_pressed", type, hover)
	palette.set_stylebox("panel", "PopupMenu", box(PAPER_LIGHT, GOLD_DARK, 1, RADIUS_CONTROL, 6))
	palette.set_stylebox("hover", "PopupMenu", box(PAPER_HOVER, GOLD_DARK, 1, 2, 4))
	palette.set_constant("v_separation", "PopupMenu", 4)
	palette.set_constant("h_separation", "PopupMenu", 10)
	palette.set_color("font_separator_color", "PopupMenu", INK_FAINT)
	palette.set_stylebox("panel", "ItemList", list_frame())
	palette.set_stylebox("focus", "ItemList", focus)
	palette.set_stylebox("selected", "ItemList", box(PAPER_SELECTED, GOLD_DARK, 1, RADIUS_CONTROL, 6))
	palette.set_stylebox("selected_focus", "ItemList", box(Color("e8c374"), TEAL_DARK, 1, RADIUS_CONTROL, 6))
	palette.set_stylebox("hovered", "ItemList", box(PAPER_HOVER, GOLD, 1, RADIUS_CONTROL, 6))
	palette.set_stylebox("hovered_selected", "ItemList", box(Color("e8c374"), TEAL_DARK, 1, RADIUS_CONTROL, 6))
	palette.set_constant("v_separation", "ItemList", 4)
	palette.set_constant("h_separation", "ItemList", 10)
	palette.set_constant("icon_margin", "ItemList", 8)
	palette.set_constant("line_separation", "ItemList", 4)
	var track := box(Color(0.20, 0.15, 0.08, 0.12), Color.TRANSPARENT, 0, RADIUS_CONTROL, 3)
	for type in ["VScrollBar", "HScrollBar"]:
		palette.set_stylebox("scroll", type, track)
		palette.set_stylebox("scroll_focus", type, track)
		palette.set_stylebox("grabber", type, box(GOLD, GOLD_DARK, 1, RADIUS_CONTROL, 3))
		palette.set_stylebox("grabber_highlight", type, box(Color("d3a85a"), GOLD_DARK, 1, RADIUS_CONTROL, 3))
		palette.set_stylebox("grabber_pressed", type, box(GOLD_DARK, GOLD_DARK, 1, RADIUS_CONTROL, 3))
	palette.set_color("separator", "HSeparator", GOLD)
	palette.set_constant("separation", "HSeparator", GAP_S)
	return palette


static func make_modal_theme() -> Theme:
	var palette := make_theme()
	palette.set_stylebox("panel", "AcceptDialog", modal_frame())
	palette.set_stylebox("embedded_panel", "AcceptDialog", modal_frame())
	palette.set_constant("separation", "AcceptDialog", GAP_M)
	palette.set_constant("buttons_separation", "AcceptDialog", GAP_M)
	palette.set_constant("title_height", "Window", 38)
	palette.set_color("title_color", "Window", WHITE)
	palette.set_color("title_unfocused_color", "Window", WHITE)
	palette.set_color("close_color", "Window", WHITE)
	palette.set_color("close_hilite_color", "Window", GOLD)
	palette.set_color("close_pressed_color", "Window", GOLD_DARK)
	palette.set_font_size("title_font_size", "Window", 20)
	return palette


static func box(
	background: Color,
	border: Color,
	border_width: int = 1,
	corner_radius: int = RADIUS_CONTROL,
	margin: int = GAP_S
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(corner_radius)
	style.set_content_margin_all(margin)
	return style


static func control_box(background: Color, border: Color) -> StyleBoxFlat:
	var style := box(background, border, 1, RADIUS_CONTROL, 6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	return style


static func window_frame(compact: bool = false) -> StyleBoxFlat:
	var style := box(PAPER, INK, 3, RADIUS_WINDOW, GAP_L)
	style.shadow_color = SHADOW
	style.shadow_size = 12
	var padding := Vector2(16, 12) if compact else PAD_WINDOW
	style.content_margin_left = padding.x
	style.content_margin_right = padding.x
	style.content_margin_top = padding.y
	style.content_margin_bottom = padding.y
	return style


static func window_padding(compact: bool = false) -> Vector2:
	return Vector2(16, 12) if compact else PAD_WINDOW


static func card_frame(margin: int = PAD_CARD) -> StyleBoxFlat:
	return box(PAPER_LIGHT, GOLD, 1, RADIUS_CARD, margin)


static func list_frame() -> StyleBoxFlat:
	return box(PAPER_LIGHT, GOLD, 1, RADIUS_CARD, GAP_S)


static func image_stage_box(border: Color = GOLD, margin: int = PAD_STAGE) -> StyleBoxFlat:
	return box(STAGE, border, 2, RADIUS_CONTROL, margin)


static func modal_frame() -> StyleBoxFlat:
	var style := box(MODAL, GOLD, 2, RADIUS_WINDOW, GAP_L)
	style.shadow_color = SHADOW
	style.shadow_size = 12
	return style


static func modal_window_box() -> StyleBoxFlat:
	return box(MODAL, Color.TRANSPARENT, 0, RADIUS_WINDOW, 10)


static func stat_chip(name_text: String, value_text: String, accent: Color) -> PanelContainer:
	var chip := PanelContainer.new()
	var style := box(accent.lerp(PAPER_LIGHT, 0.86), accent.lerp(PAPER_LIGHT, 0.45), 1, RADIUS_CONTROL, 0)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	chip.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	chip.add_child(row)
	var name_label := Label.new()
	name_label.text = name_text
	name_label.add_theme_font_size_override("font_size", CAPTION_SIZE)
	name_label.add_theme_color_override("font_color", INK_SOFT)
	row.add_child(name_label)
	var value_label := Label.new()
	value_label.text = value_text
	value_label.add_theme_font_size_override("font_size", BODY_SIZE)
	value_label.add_theme_color_override("font_color", accent.darkened(0.28))
	row.add_child(value_label)
	return chip


static func title_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", TITLE_SIZE)
	label.add_theme_color_override("font_color", INK)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func caption_label(text: String, color: Color = CORAL) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", CAPTION_SIZE)
	label.add_theme_color_override("font_color", color)
	return label


static func row_label(text: String, width: float = 0.0) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", INK_SOFT)
	if width > 0.0:
		label.custom_minimum_size.x = width
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


static func value_label(text: String, color: Color = INK) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label
