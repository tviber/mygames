extends RefCounted

const BASE_THEME_PATH := "res://themes/jrpg_theme.tres"
const UILayout = preload("res://scripts/core/ui_layout.gd")

const FONT_REGULAR_PATH := "res://assets/ui/fonts/NotoSansSC-Regular.otf"
const FONT_MEDIUM_PATH := "res://assets/ui/fonts/NotoSansSC-Medium.otf"
const FONT_SEMIBOLD_PATH := "res://assets/ui/fonts/NotoSansSC-Bold.otf"
const ICON_DIR := "res://assets/ui/icons"
const ITEM_ICON_DIR := "res://assets/ui/items"
const ITEM_MANIFEST_PATH := "res://assets/ui/items/manifest.json"

const TEXT := Color("f1e7d5")
const TEXT_MUTED := Color("b9a68c")
const TEXT_DIM := Color("8d7d6d")
const GOLD := Color("dfbd82")
const GOLD_BRIGHT := Color("f0d3a1")
const GOLD_DIM := Color("a98b5e")
const BLOOD := Color("b4475a")
const BLOOD_SOFT := Color("d18391")
const STEEL := Color("9fb8c8")
const STEEL_SOFT := Color("c5d3dc")
const SAGE := Color("91aa86")
const SAGE_SOFT := Color("c5d2bc")

const BG := Color(12 / 255.0, 10 / 255.0, 16 / 255.0, 0.84)
const GLASS := Color(12 / 255.0, 10 / 255.0, 16 / 255.0, 0.80)
const GLASS_SOFT := Color(16 / 255.0, 13 / 255.0, 21 / 255.0, 0.72)
const GLASS_ELEVATED := Color(14 / 255.0, 11 / 255.0, 18 / 255.0, 0.86)
const SCRIM := Color(2 / 255.0, 1 / 255.0, 3 / 255.0, 0.60)
const ROW_PRIMARY := Color(1, 1, 1, 0.055)
const ROW_SOFT := Color(1, 1, 1, 0.035)
const ROW_SELECTED := Color(0.874, 0.741, 0.510, 0.14)
const SHADOW := Color(0, 0, 0, 0.42)
const HAIRLINE := Color(1, 1, 1, 0.08)
const INNER_GLOW := Color(0.93, 0.82, 0.62, 0.10)

const IVORY := TEXT
const PARCHMENT := BG
const PARCHMENT_LIGHT := GLASS_ELEVATED
const HONEY := GOLD
const HONEY_LIGHT := GOLD_BRIGHT
const HONEY_DARK := GOLD_DIM
const INK := TEXT
const INK_SOFT := TEXT_MUTED
const SKY := STEEL
const SKY_LIGHT := STEEL_SOFT
const LEAF := SAGE
const LEAF_LIGHT := SAGE_SOFT
const ROSE := BLOOD
const ROSE_LIGHT := BLOOD_SOFT

static var _body_font: Font = null
static var _medium_font: Font = null
static var _heading_font: Font = null
static var _icon_cache: Dictionary = {}
static var _item_icon_cache: Dictionary = {}
static var _item_manifest: Dictionary = {}


static func _load_otf(path: String) -> Font:
	if ResourceLoader.exists(path):
		var loaded: Resource = load(path)
		if loaded is Font:
			return loaded as Font
	if FileAccess.file_exists(path):
		var dynamic_font := FontFile.new()
		if dynamic_font.load_dynamic_font(path) == OK:
			return dynamic_font
	return null


static func _system_font(weight: int) -> Font:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"PingFang SC",
		"Hiragino Sans GB",
		"Source Han Sans SC",
		"Noto Sans CJK SC",
		"Microsoft YaHei UI",
		"sans-serif",
	])
	font.allow_system_fallback = true
	font.font_weight = weight
	return font


static func _embolden(base: Font, amount: float) -> Font:
	if base == null:
		return _system_font(600)
	var variation := FontVariation.new()
	variation.base_font = base
	variation.variation_embolden = amount
	return variation


static func get_body_font() -> Font:
	if _body_font == null:
		_body_font = _load_otf(FONT_MEDIUM_PATH)
		if _body_font == null:
			_body_font = _load_otf(FONT_REGULAR_PATH)
		if _body_font == null:
			_body_font = _system_font(500)
	return _body_font


static func get_medium_font() -> Font:
	if _medium_font == null:
		_medium_font = _load_otf(FONT_MEDIUM_PATH)
		if _medium_font == null:
			_medium_font = get_body_font()
	return _medium_font


static func get_heading_font() -> Font:
	if _heading_font == null:
		_heading_font = _load_otf(FONT_SEMIBOLD_PATH)
		if _heading_font == null:
			_heading_font = _embolden(get_medium_font(), 0.42)
	return _heading_font


static func get_ui_font() -> Font:
	return get_body_font()


static func icon_texture(icon_name: String) -> Texture2D:
	if _icon_cache.has(icon_name):
		return _icon_cache[icon_name] as Texture2D
	var path := ICON_DIR.path_join(icon_name + ".svg")
	if not ResourceLoader.exists(path):
		return null
	var loaded: Resource = load(path)
	if loaded is Texture2D:
		_icon_cache[icon_name] = loaded
		return loaded as Texture2D
	return null


static func item_icon_texture(item_id: String) -> Texture2D:
	if _item_icon_cache.has(item_id):
		return _item_icon_cache[item_id] as Texture2D
	if _item_manifest.is_empty():
		var manifest_text := FileAccess.get_file_as_string(ITEM_MANIFEST_PATH)
		if not manifest_text.is_empty():
			var parsed: Variant = JSON.parse_string(manifest_text)
			if parsed is Dictionary:
				_item_manifest = parsed
	var path := str(_item_manifest.get(item_id, ITEM_ICON_DIR.path_join("default.svg")))
	if not ResourceLoader.exists(path):
		path = ITEM_ICON_DIR.path_join("default.svg")
	if not ResourceLoader.exists(path):
		return null
	var loaded: Resource = load(path)
	if loaded is Texture2D:
		_item_icon_cache[item_id] = loaded
		return loaded as Texture2D
	return null


static func make_icon(icon_name: String, icon_size: float = 22.0, tint: Color = TEXT) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = icon_texture(icon_name)
	rect.custom_minimum_size = Vector2(icon_size, icon_size)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.modulate = tint
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func make_item_icon(item_id: String, icon_size: float = 24.0, tint: Color = TEXT) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = item_icon_texture(item_id)
	rect.custom_minimum_size = Vector2(icon_size, icon_size)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.modulate = tint
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func apply_button_icon(button: Button, icon_name: String, icon_size: float = 22.0) -> void:
	if button == null:
		return
	var texture := icon_texture(icon_name)
	if texture == null:
		return
	button.icon = texture
	button.expand_icon = false
	button.add_theme_constant_override("icon_max_width", roundi(icon_size))


static func apply_item_button_icon(button: Button, item_id: String, icon_size: float = 22.0) -> void:
	if button == null:
		return
	var texture := item_icon_texture(item_id)
	if texture == null:
		return
	button.icon = texture
	button.expand_icon = false
	button.add_theme_constant_override("icon_max_width", roundi(icon_size))


static func haptic_tap() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.vibrate_handheld(20)


static func make_theme() -> Theme:
	var theme := Theme.new()
	var body := get_body_font()
	var heading := get_heading_font()
	theme.default_font = body
	theme.default_font_size = 21

	theme.set_font("font", "Label", body)
	theme.set_font("font", "Button", heading)
	theme.set_font("normal_font", "RichTextLabel", body)
	theme.set_font("bold_font", "RichTextLabel", heading)

	theme.set_stylebox("panel", "Panel", panel_style(BG, Color.TRANSPARENT, 16))
	theme.set_stylebox("panel", "PanelContainer", panel_style(BG, Color.TRANSPARENT, 16))
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_outline_color", "Label", Color(0.02, 0.01, 0.03, 0.72))
	theme.set_constant("outline_size", "Label", 2)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.0))
	theme.set_constant("shadow_offset_x", "Label", 0)
	theme.set_constant("shadow_offset_y", "Label", 0)

	theme.set_stylebox("normal", "Button", button_style(ROW_PRIMARY, Color.TRANSPARENT, 14))
	theme.set_stylebox("hover", "Button", button_style(Color(1, 1, 1, 0.09), Color.TRANSPARENT, 14))
	theme.set_stylebox("pressed", "Button", button_style(Color(0.874, 0.741, 0.510, 0.18), Color.TRANSPARENT, 14))
	theme.set_stylebox("disabled", "Button", button_style(Color(1, 1, 1, 0.025), Color.TRANSPARENT, 14))
	theme.set_stylebox("focus", "Button", focus_style())
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", GOLD_BRIGHT)
	theme.set_color("font_pressed_color", "Button", GOLD)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	theme.set_color("icon_normal_color", "Button", TEXT_MUTED)
	theme.set_color("icon_hover_color", "Button", GOLD)
	theme.set_color("icon_pressed_color", "Button", GOLD_BRIGHT)
	theme.set_color("icon_disabled_color", "Button", Color(TEXT_DIM, 0.55))
	theme.set_font_size("font_size", "Button", 21)
	theme.set_constant("outline_size", "Button", 0)
	theme.set_constant("h_separation", "Button", 7)

	theme.set_stylebox("background", "ProgressBar", bar_background())
	theme.set_stylebox("fill", "ProgressBar", bar_fill(LEAF))
	theme.set_color("font_color", "ProgressBar", TEXT)
	theme.set_font_size("font_size", "ProgressBar", 16)

	theme.set_constant("separation", "VBoxContainer", 7)
	theme.set_constant("separation", "HBoxContainer", 8)
	theme.set_constant("h_separation", "GridContainer", 8)
	theme.set_constant("v_separation", "GridContainer", 6)

	theme.set_stylebox("scroll", "VScrollBar", scroll_track())
	theme.set_stylebox("grabber", "VScrollBar", scroll_grabber(GOLD_DIM))
	theme.set_stylebox("grabber_highlight", "VScrollBar", scroll_grabber(GOLD))
	theme.set_stylebox("grabber_pressed", "VScrollBar", scroll_grabber(BLOOD_SOFT))
	theme.set_stylebox("separator", "HSeparator", separator_style())
	theme.set_color("default_color", "RichTextLabel", TEXT)
	theme.set_color("font_color", "CheckBox", TEXT)
	theme.set_color("font_color", "OptionButton", TEXT)
	return theme


static func panel_style(
	bg_color: Color = BG,
	_border_color: Color = Color.TRANSPARENT,
	radius: int = 16,
	shadow: bool = true
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.set_border_width_all(0)
	style.set_corner_radius_all(clampi(radius, 14, 18))
	style.corner_detail = 8
	style.content_margin_left = 14.0
	style.content_margin_top = 10.0
	style.content_margin_right = 14.0
	style.content_margin_bottom = 10.0
	if shadow:
		style.shadow_color = SHADOW
		style.shadow_size = maxi(10, radius + 2)
		style.shadow_offset = Vector2(0, 6)
		style.anti_aliasing = true
	return style


static func glass_panel_style(
	radius: int = 18,
	tone: Color = GLASS_ELEVATED,
	elevated: bool = true
) -> StyleBoxFlat:
	var style := panel_style(tone, Color.TRANSPARENT, radius, elevated)
	style.content_margin_left = 20.0
	style.content_margin_top = 16.0
	style.content_margin_right = 20.0
	style.content_margin_bottom = 16.0
	return style


static func row_style(
	selected: bool = false,
	tint: Color = ROW_PRIMARY,
	radius: int = 14
) -> StyleBoxFlat:
	var style := panel_style(
		ROW_SELECTED if selected else tint,
		Color.TRANSPARENT,
		radius,
		false
	)
	style.border_width_top = 0
	style.content_margin_left = 13.0
	style.content_margin_top = 8.0
	style.content_margin_right = 13.0
	style.content_margin_bottom = 8.0
	return style


static func button_style(
	bg_color: Color,
	_border_color: Color,
	radius: int = 14
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(bg_color, minf(bg_color.a, 0.92))
	style.set_border_width_all(0)
	style.set_corner_radius_all(clampi(radius, 14, 18))
	style.corner_detail = 8
	style.content_margin_left = 15.0
	style.content_margin_top = 9.0
	style.content_margin_right = 15.0
	style.content_margin_bottom = 9.0
	style.shadow_color = Color(0, 0, 0, 0.26)
	style.shadow_size = 6
	style.shadow_offset = Vector2(0, 3)
	style.anti_aliasing = true
	return style


static func touch_style(
	bg_color: Color = Color(1, 1, 1, 0.06),
	_border_color: Color = Color.TRANSPARENT,
	radius: int = 16
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.set_border_width_all(0)
	style.set_corner_radius_all(clampi(radius, 14, 38))
	style.corner_detail = 8
	style.content_margin_left = 8.0
	style.content_margin_top = 6.0
	style.content_margin_right = 8.0
	style.content_margin_bottom = 6.0
	style.shadow_color = Color(0, 0, 0, 0.34)
	style.shadow_size = 7
	style.shadow_offset = Vector2(0, 4)
	style.anti_aliasing = true
	return style


static func round_touch_style() -> StyleBoxFlat:
	return touch_style(Color(0.874, 0.741, 0.510, 0.17), Color.TRANSPARENT, 38)


static func focus_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = Color(GOLD, 0.52)
	style.set_border_width_all(1)
	style.set_corner_radius_all(16)
	style.expand_margin_left = 2.0
	style.expand_margin_top = 2.0
	style.expand_margin_right = 2.0
	style.expand_margin_bottom = 2.0
	return style


static func bar_background() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.075)
	style.set_border_width_all(0)
	style.set_corner_radius_all(5)
	return style


static func bar_fill(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(5)
	return style


static func scroll_track() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.025)
	style.set_corner_radius_all(4)
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	return style


static func scroll_grabber(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color, 0.46)
	style.set_corner_radius_all(4)
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	return style


static func separator_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.075)
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style


static func make_scrim(alpha: float = 0.60) -> ColorRect:
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(SCRIM, clampf(alpha, 0.0, 1.0))
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return scrim


static func apply_scroll_theme(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	scroll.add_theme_constant_override("scroll_width", 8)
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.draw_center = false
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 0.0
	style.content_margin_top = 0.0
	style.content_margin_right = 0.0
	style.content_margin_bottom = 0.0
	scroll.add_theme_stylebox_override("panel", style)


static func make_scroll_fade(fade_color: Color = Color(0.04, 0.03, 0.055, 0.94)) -> TextureRect:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(fade_color, 0.0), fade_color])
	gradient.offsets = PackedFloat32Array([0.0, 1.0])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 4
	texture.height = 64
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	var fade := TextureRect.new()
	fade.texture = texture
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.anchor_left = 0.0
	fade.anchor_top = 1.0
	fade.anchor_right = 1.0
	fade.anchor_bottom = 1.0
	fade.offset_left = 0.0
	fade.offset_top = -28.0
	fade.offset_right = 0.0
	fade.offset_bottom = 0.0
	return fade


static func make_label(
	text_value: String,
	font_size: int = 20,
	color: Color = TEXT
) -> Label:
	var label := Label.new()
	label.text = text_value
	font_size = maxi(UILayout.MIN_BODY_FONT, font_size)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font_size >= 28:
		label.add_theme_font_override("font", get_heading_font())
	return label


static func make_heading(
	text_value: String,
	font_size: int = 32,
	color: Color = TEXT
) -> Label:
	var label := make_label(text_value, font_size, color)
	label.add_theme_font_override("font", get_heading_font())
	return label


static func make_body_label(
	text_value: String,
	font_size: int = 20,
	color: Color = TEXT_MUTED
) -> Label:
	var label := make_label(text_value, font_size, color)
	label.add_theme_font_override("font", get_body_font())
	return label


static func make_button(
	text_value: String,
	callback: Callable,
	font_size: int = 18
) -> Button:
	var button := Button.new()
	button.text = text_value
	button.add_theme_font_size_override("font_size", maxi(UILayout.MIN_TITLE_FONT, font_size))
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_disabled_color", TEXT_DIM)
	button.add_theme_stylebox_override("normal", button_style(ROW_PRIMARY, Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("hover", button_style(Color(1, 1, 1, 0.09), Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("pressed", button_style(Color(0.874, 0.741, 0.510, 0.18), Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("disabled", button_style(Color(1, 1, 1, 0.025), Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("focus", focus_style())
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(func() -> void: AudioManager.play_sfx("confirm"))
	if callback.is_valid():
		button.pressed.connect(callback)
	return button


static func spacer(horizontal: bool, amount: int) -> Control:
	var node := Control.new()
	if horizontal:
		node.custom_minimum_size = Vector2(float(amount), 0.0)
	else:
		node.custom_minimum_size = Vector2(0.0, float(amount))
	return node


static func clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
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
		return SAGE
	if danger <= 0.2:
		return STEEL
	if danger <= 0.4:
		return GOLD
	if danger <= 0.55:
		return Color("d08b65")
	return BLOOD_SOFT


static func danger_text(danger: float, safe: bool) -> String:
	if safe or danger <= 0.0:
		return "安全"
	if danger <= 0.2:
		return "低危"
	if danger <= 0.4:
		return "警戒"
	if danger <= 0.55:
		return "高危"
	return "极危"

class _TouchScrollHelper extends Node:
	var scroll: ScrollContainer
	var _pressing := false
	var _dragging := false
	var _press_pos := Vector2.ZERO
	var _last_y := 0.0
	const DRAG_THRESHOLD := 8.0

	func _init(target: ScrollContainer) -> void:
		scroll = target

	func _is_excluded_control(pos: Vector2) -> bool:
		var hovered := get_viewport().gui_get_hovered_control()
		var cur: Control = hovered
		while cur != null and cur != scroll:
			if cur is Slider or cur is TextEdit or cur is LineEdit or cur is ScrollBar:
				if cur.get_global_rect().has_point(pos):
					return true
			var p := cur.get_parent()
			cur = p as Control if p is Control else null
		return false

	func _input(event: InputEvent) -> void:
		if scroll == null or not is_instance_valid(scroll) or not scroll.is_visible_in_tree():
			_pressing = false
			_dragging = false
			return
		var rect := scroll.get_global_rect()
		if event is InputEventScreenTouch:
			var te := event as InputEventScreenTouch
			if te.index != 0:
				return
			if te.pressed:
				if rect.has_point(te.position) and not _is_excluded_control(te.position):
					_pressing = true
					_dragging = false
					_press_pos = te.position
					_last_y = te.position.y
			else:
				var was_dragging := _dragging
				_pressing = false
				_dragging = false
				if was_dragging:
					get_viewport().set_input_as_handled()
		elif event is InputEventScreenDrag:
			var de := event as InputEventScreenDrag
			if de.index != 0 or not _pressing:
				return
			var dy := de.position.y - _last_y
			if not _dragging and absf(de.position.y - _press_pos.y) >= DRAG_THRESHOLD:
				_dragging = true
			if _dragging:
				scroll.scroll_vertical = maxi(0, scroll.scroll_vertical - roundi(dy))
				_last_y = de.position.y
				get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton:
			var me := event as InputEventMouseButton
			if me.button_index != MOUSE_BUTTON_LEFT:
				return
			if me.pressed:
				if rect.has_point(me.position) and not _is_excluded_control(me.position):
					_pressing = true
					_dragging = false
					_press_pos = me.position
					_last_y = me.position.y
			else:
				var was_dragging := _dragging
				_pressing = false
				_dragging = false
				if was_dragging:
					get_viewport().set_input_as_handled()
		elif event is InputEventMouseMotion:
			if not _pressing:
				return
			var mm := event as InputEventMouseMotion
			var dy := mm.position.y - _last_y
			if not _dragging and absf(mm.position.y - _press_pos.y) >= DRAG_THRESHOLD:
				_dragging = true
			if _dragging:
				scroll.scroll_vertical = maxi(0, scroll.scroll_vertical - roundi(dy))
				_last_y = mm.position.y
				get_viewport().set_input_as_handled()


static func enable_touch_scroll(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	if scroll.has_meta("_touch_scroll_enabled"):
		return
	scroll.set_meta("_touch_scroll_enabled", true)
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	var helper := _TouchScrollHelper.new(scroll)
	helper.name = "TouchScrollHelper"
	scroll.add_child(helper)
