class_name UIStyle
extends RefCounted

# Refined dark obsidian-glass + warm-gold palette (aligned with demon-castle aesthetic)
const BG_OBSIDIAN := Color(12.0 / 255.0, 10.0 / 255.0, 16.0 / 255.0, 0.80)
const BG_PANEL_DARK := Color(14.0 / 255.0, 11.0 / 255.0, 18.0 / 255.0, 0.88)
const BG_CARD := Color(1.0, 1.0, 1.0, 0.065)
const BG_CARD_HOVER := Color(1.0, 1.0, 1.0, 0.125)
const BG_CARD_PRESSED := Color(0.874, 0.741, 0.510, 0.22)
const GOLD_BORDER := Color("dfbd82")
const GOLD_BRIGHT := Color("f0d3a1")
const GOLD_DIM := Color("a98b5e")
const IVORY := Color("f1e7d5")
const MUTED := Color("b9a68c")
const TEXT_DIM := Color("8d7d6d")
const HP_GREEN := Color("91aa86")
const MP_BLUE := Color("9fb8c8")
const DUR_AMBER := Color("dfbd82")
const DANGER_RED := Color("d18391")
const SHADOW_COL := Color(0.0, 0.0, 0.0, 0.42)


static func make_glass_panel(pad_h: int = 18, pad_v: int = 14, radius: int = 16, bg: Color = BG_PANEL_DARK) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(clampi(radius, 12, 20))
	sb.corner_detail = 8
	sb.content_margin_left = float(pad_h)
	sb.content_margin_right = float(pad_h)
	sb.content_margin_top = float(pad_v)
	sb.content_margin_bottom = float(pad_v)
	sb.shadow_color = SHADOW_COL
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 6)
	sb.anti_aliasing = true
	return sb


static func make_hud_pill(pad_h: int = 16, pad_v: int = 9, accent_left: bool = true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(12.0 / 255.0, 10.0 / 255.0, 16.0 / 255.0, 0.76)
	sb.set_border_width_all(0)
	if accent_left:
		sb.border_width_left = 3
		sb.border_color = Color(GOLD_BORDER, 0.65)
		sb.corner_radius_top_left = 4
		sb.corner_radius_bottom_left = 4
		sb.corner_radius_top_right = 14
		sb.corner_radius_bottom_right = 14
	else:
		sb.set_corner_radius_all(14)
	sb.corner_detail = 8
	sb.content_margin_left = float(pad_h)
	sb.content_margin_right = float(pad_h)
	sb.content_margin_top = float(pad_v)
	sb.content_margin_bottom = float(pad_v)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.36)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	sb.anti_aliasing = true
	return sb


static func make_mini_bar(fill_color: Color, max_v: int, cur_v: int, bar_w: float = 96.0, bar_h: float = 6.0) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = float(maxi(max_v, 1))
	bar.value = float(clampi(cur_v, 0, maxi(max_v, 1)))
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(bar_w, bar_h)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	bg_sb.set_corner_radius_all(4)
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill_color
	fill_sb.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg_sb)
	bar.add_theme_stylebox_override("fill", fill_sb)
	return bar


static func make_button_style(bg: Color = BG_CARD, _border: Color = Color.TRANSPARENT, pad_h: int = 16, pad_v: int = 9) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(12)
	sb.corner_detail = 8
	sb.content_margin_left = float(pad_h)
	sb.content_margin_right = float(pad_h)
	sb.content_margin_top = float(pad_v)
	sb.content_margin_bottom = float(pad_v)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.22)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0, 2)
	sb.anti_aliasing = true
	return sb


static func style_button(btn: Button, accent: Color = Color.TRANSPARENT) -> void:
	var is_primary := (accent == GOLD_BRIGHT)
	var normal_bg := Color(0.874, 0.741, 0.510, 0.16) if is_primary else BG_CARD
	btn.add_theme_stylebox_override("normal", make_button_style(normal_bg))
	btn.add_theme_stylebox_override("hover", make_button_style(BG_CARD_HOVER))
	btn.add_theme_stylebox_override("pressed", make_button_style(BG_CARD_PRESSED))
	btn.add_theme_stylebox_override("disabled", make_button_style(Color(1.0, 1.0, 1.0, 0.025)))
	var focus_sb := StyleBoxFlat.new()
	focus_sb.bg_color = Color.TRANSPARENT
	focus_sb.border_color = Color(GOLD_BORDER, 0.55)
	focus_sb.set_border_width_all(1)
	focus_sb.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("focus", focus_sb)
	btn.add_theme_color_override("font_color", GOLD_BRIGHT if is_primary else IVORY)
	btn.add_theme_color_override("font_hover_color", GOLD_BRIGHT)
	btn.add_theme_color_override("font_pressed_color", GOLD_BORDER)
	btn.add_theme_color_override("font_disabled_color", TEXT_DIM)


static func enable_touch_scroll(scroll: ScrollContainer) -> void:
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var drag_state := { "dragging": false, "last_y": 0.0 }
	scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventScreenTouch:
			drag_state["dragging"] = ev.pressed
			drag_state["last_y"] = ev.position.y
		elif ev is InputEventScreenDrag and drag_state["dragging"]:
			var dy := float(ev.position.y - drag_state["last_y"])
			drag_state["last_y"] = ev.position.y
			scroll.scroll_vertical = max(0, int(scroll.scroll_vertical - dy))
		elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			drag_state["dragging"] = ev.pressed
			drag_state["last_y"] = ev.position.y
		elif ev is InputEventMouseMotion and drag_state["dragging"]:
			var dy := float(ev.position.y - drag_state["last_y"])
			drag_state["last_y"] = ev.position.y
			scroll.scroll_vertical = max(0, int(scroll.scroll_vertical - dy))
	)
