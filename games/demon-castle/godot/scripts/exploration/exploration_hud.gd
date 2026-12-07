extends CanvasLayer

signal move_pressed(direction: String)
signal interact_pressed
signal menu_pressed
signal message_closed

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")

var overlay_host: Control

var _theme: Theme
var _root: Control
var _area_panel: PanelContainer
var _area_label: Label
var _room_label: Label
var _gold_label: Label
var _area_hint: Label
var _danger_panel: PanelContainer
var _party_rows: VBoxContainer
var _party_panel: PanelContainer
var _party_scrim: TextureRect
var _party_title: Label
var _danger_label: Label
var _danger_meta: Label
var _danger_bar: ProgressBar
var _context_panel: PanelContainer
var _context_label: Label
var _banner_panel: PanelContainer
var _banner_area_label: Label
var _banner_room_label: Label
var _banner_subtitle_label: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _message_dim: ColorRect
var _message_card: PanelContainer
var _message_title: Label
var _message_body: RichTextLabel
var _message_close: Button
var _flash_rect: ColorRect
var _vignette_rect: TextureRect
var _dpad_panel: Panel
var _dpad_holder: Control
var _dpad_center: Panel
var _dpad_buttons: Array[Button] = []
var _interact_button: Button
var _menu_button: Button
var _room: Dictionary = {}
var _banner_tween: Tween
var _toast_tween: Tween
var _flash_tween: Tween
var _message_open := false
var _controls_enabled := true
var _compact := false


func _ready() -> void:
	layer = 40
	_theme = UIStyle.make_theme()
	_build_interface()
	_apply_responsive_layout()
	get_viewport().size_changed.connect(_on_viewport_resized)


func get_ui_theme() -> Theme:
	return _theme


func refresh_world_hud(room: Dictionary) -> void:
	_room = room
	if room.is_empty():
		return
	var area_id := str(room.get("area", ""))
	var area: Dictionary = DataDB.areas.get(area_id, {})
	var area_name := str(area.get("name", area_id))
	var numeral := str(area.get("numeral", ""))
	var chapter_text := "第 %d 章" % maxi(GameState.chapter, 1)
	if not numeral.is_empty():
		_area_label.text = "%s  ·  %s  ·  %s" % [chapter_text, numeral, area_name]
	else:
		_area_label.text = "%s  ·  %s" % [chapter_text, area_name]
	_room_label.text = str(room.get("name", "未命名房间"))
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	_refresh_party_rows()
	_refresh_danger(room)


func show_room_banner(room: Dictionary) -> void:
	if room.is_empty():
		return
	var area_id := str(room.get("area", ""))
	var area: Dictionary = DataDB.areas.get(area_id, {})
	_banner_area_label.text = "第 %d 章  ·  %s" % [
		maxi(GameState.chapter, 1),
		str(area.get("name", area_id)),
	]
	_banner_room_label.text = str(room.get("name", "未命名房间"))
	_banner_subtitle_label.text = ""
	_banner_subtitle_label.visible = false
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_panel.visible = false
	_room_label.modulate = Color(1.0, 0.93, 0.78, 1.0)
	_banner_tween = create_tween()
	_banner_tween.tween_property(_room_label, "modulate", Color.WHITE, 0.7)


func show_toast(message: String, tone: String = "gold", duration: float = 2.4) -> void:
	if message.is_empty():
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_label.text = message
	_toast_panel.add_theme_stylebox_override("panel", _toast_style(tone))
	_toast_label.add_theme_color_override("font_color", _toast_text_color(tone))
	_toast_panel.visible = true
	_toast_panel.modulate = Color(1, 1, 1, 0)
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_panel, "modulate", Color(1, 1, 1, 1), 0.12)
	_toast_tween.tween_interval(maxf(duration, 0.8))
	_toast_tween.tween_property(_toast_panel, "modulate", Color(1, 1, 1, 0), 0.28)
	_toast_tween.tween_callback(_hide_toast)


func set_context(text_value: String) -> void:
	_context_label.text = text_value
	_context_panel.visible = not text_value.is_empty() and not _message_open


func set_controls_enabled(value: bool) -> void:
	_controls_enabled = value
	for button in _dpad_buttons:
		button.disabled = not value
	_dpad_panel.modulate = Color(1, 1, 1, 1) if value else Color(1, 1, 1, 0.55)
	_interact_button.disabled = not value
	_menu_button.disabled = not value
	_interact_button.modulate = Color(1, 1, 1, 1) if value else Color(1, 1, 1, 0.55)
	_menu_button.modulate = Color(1, 1, 1, 1) if value else Color(1, 1, 1, 0.55)
	if not value:
		set_context("")


func set_world_hud_visible(value: bool) -> void:
	if _root != null:
		_root.visible = value


func hide_room_banner() -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_hide_banner()


func show_message(title_value: String, body_value: String, tone: String = "gold") -> void:
	hide_room_banner()
	_message_title.text = title_value
	_message_body.text = body_value
	_message_card.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		20,
		_message_fill(tone),
		true
	))
	_message_dim.visible = true
	_message_card.visible = true
	_message_card.modulate = Color(1, 1, 1, 0)
	_message_open = true
	_context_panel.visible = false
	var tween := create_tween()
	tween.tween_property(_message_card, "modulate", Color(1, 1, 1, 1), 0.14)
	_message_close.grab_focus()


func close_message(emit_signal: bool = true) -> void:
	if not _message_open:
		return
	_message_open = false
	_message_dim.visible = false
	_message_card.visible = false
	if emit_signal:
		message_closed.emit()


func is_message_open() -> bool:
	return _message_open


func play_encounter_flash(accent: Color, callback: Callable) -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_rect.color = accent
	_flash_rect.modulate = Color(1, 1, 1, 0)
	_vignette_rect.modulate = Color(1, 1, 1, 0)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_rect, "modulate", Color(1, 1, 1, 0.78), 0.07)
	_flash_tween.parallel().tween_property(_vignette_rect, "modulate", Color(1, 1, 1, 0.72), 0.07)
	_flash_tween.tween_property(_flash_rect, "modulate", Color(1, 1, 1, 0), 0.18)
	_flash_tween.parallel().tween_property(_vignette_rect, "modulate", Color(1, 1, 1, 0), 0.18)
	_flash_tween.tween_callback(callback)


func _build_interface() -> void:
	_root = Control.new()
	_root.name = "HUD"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme
	add_child(_root)
	UILayout.apply_design_canvas(_root, self)
	_build_top_left()
	_build_party_panel()
	_build_touch_controls()
	_build_context_prompt()
	_build_room_banner()
	_build_toast()
	_build_overlay_layer()
	_build_flash_layer()


func _on_viewport_resized() -> void:
	call_deferred("_apply_responsive_layout")


func _build_top_left() -> void:
	var panel := PanelContainer.new()
	panel.name = "AreaPanel"
	_area_panel = panel
	var area_panel_style := UIStyle.panel_style(
		Color(UIStyle.BG, 0.66),
		Color.TRANSPARENT,
		16,
		false
	)
	area_panel_style.content_margin_left = 15.0
	area_panel_style.content_margin_top = 10.0
	area_panel_style.content_margin_right = 15.0
	area_panel_style.content_margin_bottom = 10.0
	panel.add_theme_stylebox_override("panel", area_panel_style)
	_root.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 2)
	panel.add_child(content)

	_area_label = UIStyle.make_label("第 1 章", 15, UIStyle.TEXT_MUTED)
	_area_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_area_label)

	_room_label = UIStyle.make_heading("探索", 29, UIStyle.TEXT)
	_room_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_room_label)

	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", 6)
	content.add_child(meta)
	meta.add_child(UIStyle.make_icon("coins", 17, UIStyle.GOLD))
	_gold_label = UIStyle.make_label("0 G", 16, UIStyle.GOLD)
	meta.add_child(_gold_label)
	var hint_spacer := Control.new()
	hint_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_child(hint_spacer)
	_area_hint = UIStyle.make_label("E 互动  ·  M 菜单", 15, UIStyle.TEXT_MUTED)
	_area_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_area_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	meta.add_child(_area_hint)

	var danger_panel := PanelContainer.new()
	danger_panel.name = "DangerPanel"
	_danger_panel = danger_panel
	var danger_panel_style := UIStyle.panel_style(
		Color(UIStyle.BG, 0.56),
		Color.TRANSPARENT,
		16,
		false
	)
	danger_panel_style.content_margin_left = 14.0
	danger_panel_style.content_margin_top = 8.0
	danger_panel_style.content_margin_right = 14.0
	danger_panel_style.content_margin_bottom = 8.0
	danger_panel.add_theme_stylebox_override("panel", danger_panel_style)
	_root.add_child(danger_panel)

	var danger_content := VBoxContainer.new()
	danger_content.add_theme_constant_override("separation", 3)
	danger_panel.add_child(danger_content)
	var danger_top := HBoxContainer.new()
	danger_top.add_theme_constant_override("separation", 8)
	danger_content.add_child(danger_top)
	_danger_label = UIStyle.make_label("危险度", 17, UIStyle.TEXT)
	danger_top.add_child(_danger_label)
	_danger_meta = UIStyle.make_label("安全", 15, UIStyle.TEXT_MUTED)
	_danger_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_danger_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	danger_top.add_child(_danger_meta)
	_danger_bar = UIStyle.make_progress_bar(0, 100, UIStyle.SAGE, 6)
	danger_content.add_child(_danger_bar)


func _build_party_panel() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.02, 0.01, 0.04, 0.46))
	gradient.set_color(1, Color(0.02, 0.01, 0.04, 0.92))
	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.width = 256
	gradient_texture.height = 2
	gradient_texture.fill_from = Vector2(0.0, 0.0)
	gradient_texture.fill_to = Vector2(1.0, 0.0)
	_party_scrim = TextureRect.new()
	_party_scrim.name = "PartyScrim"
	_party_scrim.texture = gradient_texture
	_party_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_party_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	_party_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_party_scrim)

	var panel := PanelContainer.new()
	panel.name = "PartyPanel"
	panel.clip_contents = true
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_END
	_party_panel = panel
	var party_panel_style := StyleBoxEmpty.new()
	party_panel_style.content_margin_left = 0.0
	party_panel_style.content_margin_top = 0.0
	party_panel_style.content_margin_right = 8.0
	party_panel_style.content_margin_bottom = 0.0
	panel.add_theme_stylebox_override("panel", party_panel_style)
	_root.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	panel.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	_party_title = UIStyle.make_label("队伍", 17, UIStyle.TEXT_MUTED)
	_party_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_party_title)

	_party_rows = VBoxContainer.new()
	_party_rows.add_theme_constant_override("separation", 1)
	content.add_child(_party_rows)


func _build_touch_controls() -> void:
	var dpad_holder := Control.new()
	dpad_holder.name = "Dpad"
	_dpad_holder = dpad_holder
	dpad_holder.anchor_left = 0.0
	dpad_holder.anchor_top = 1.0
	dpad_holder.anchor_right = 0.0
	dpad_holder.anchor_bottom = 1.0
	dpad_holder.offset_left = 18.0
	dpad_holder.offset_top = -184.0
	dpad_holder.offset_right = 184.0
	dpad_holder.offset_bottom = -18.0
	dpad_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dpad_holder)

	_dpad_panel = Panel.new()
	_dpad_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dpad_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_dpad_panel.add_theme_stylebox_override("panel", UIStyle.touch_style(
		Color(UIStyle.BG, 0.48),
		Color.TRANSPARENT,
		28
	))
	dpad_holder.add_child(_dpad_panel)

	_add_dpad_button(dpad_holder, "arrow-up", "up", Vector2(58, 5), Vector2(50, 48))
	_add_dpad_button(dpad_holder, "arrow-left", "left", Vector2(5, 58), Vector2(50, 48))
	_add_dpad_button(dpad_holder, "arrow-right", "right", Vector2(111, 58), Vector2(50, 48))
	_add_dpad_button(dpad_holder, "arrow-down", "down", Vector2(58, 111), Vector2(50, 48))

	var center := Panel.new()
	_dpad_center = center
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.position = Vector2(62, 62)
	center.size = Vector2(42, 42)
	center.add_theme_stylebox_override("panel", UIStyle.touch_style(
		Color(0.874, 0.741, 0.510, 0.10),
		Color.TRANSPARENT,
		21
	))
	dpad_holder.add_child(center)
	var center_gem := Panel.new()
	center_gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_gem.position = Vector2(16.0, 16.0)
	center_gem.size = Vector2(10.0, 10.0)
	var gem_style := StyleBoxFlat.new()
	gem_style.bg_color = Color(0.874, 0.741, 0.510, 0.34)
	gem_style.set_corner_radius_all(5)
	gem_style.corner_detail = 6
	center_gem.add_theme_stylebox_override("panel", gem_style)
	center.add_child(center_gem)

	_interact_button = Button.new()
	_interact_button.name = "InteractButton"
	_interact_button.text = "互动"
	_interact_button.anchor_left = 1.0
	_interact_button.anchor_top = 1.0
	_interact_button.anchor_right = 1.0
	_interact_button.anchor_bottom = 1.0
	_interact_button.offset_left = -112.0
	_interact_button.offset_top = -112.0
	_interact_button.offset_right = -16.0
	_interact_button.offset_bottom = -16.0
	_interact_button.focus_mode = Control.FOCUS_NONE
	_interact_button.add_theme_font_size_override("font_size", 19)
	UIStyle.apply_button_icon(_interact_button, "hand", 30)
	_interact_button.add_theme_stylebox_override("normal", UIStyle.round_touch_style())
	_interact_button.add_theme_stylebox_override("hover", UIStyle.round_touch_style())
	_interact_button.add_theme_stylebox_override("pressed", UIStyle.button_style(
		Color(0.874, 0.741, 0.510, 0.22),
		Color.TRANSPARENT,
		38
	))
	_interact_button.add_theme_stylebox_override("disabled", UIStyle.round_touch_style())
	_interact_button.pressed.connect(_on_interact_pressed)
	_root.add_child(_interact_button)

	_menu_button = Button.new()
	_menu_button.name = "MenuButton"
	_menu_button.text = "菜单"
	_menu_button.anchor_left = 1.0
	_menu_button.anchor_top = 1.0
	_menu_button.anchor_right = 1.0
	_menu_button.anchor_bottom = 1.0
	_menu_button.offset_left = -146.0
	_menu_button.offset_top = -170.0
	_menu_button.offset_right = -16.0
	_menu_button.offset_bottom = -122.0
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.add_theme_font_size_override("font_size", 19)
	UIStyle.apply_button_icon(_menu_button, "settings", 18)
	_menu_button.add_theme_stylebox_override("normal", UIStyle.touch_style(
		Color(UIStyle.BG, 0.68),
		Color.TRANSPARENT,
		16
	))
	_menu_button.add_theme_stylebox_override("hover", UIStyle.touch_style(
		Color(1, 1, 1, 0.09),
		Color.TRANSPARENT,
		16
	))
	_menu_button.add_theme_stylebox_override("pressed", UIStyle.button_style(
		Color(0.874, 0.741, 0.510, 0.18),
		Color.TRANSPARENT,
		16
	))
	_menu_button.add_theme_stylebox_override("disabled", UIStyle.touch_style(
		Color(1, 1, 1, 0.025),
		Color.TRANSPARENT,
		16
	))
	_menu_button.pressed.connect(_on_menu_pressed)
	_root.add_child(_menu_button)


func _build_context_prompt() -> void:
	_context_panel = PanelContainer.new()
	_context_panel.name = "ContextPrompt"
	_context_panel.anchor_left = 0.5
	_context_panel.anchor_top = 1.0
	_context_panel.anchor_right = 0.5
	_context_panel.anchor_bottom = 1.0
	_context_panel.offset_left = -280.0
	_context_panel.offset_top = -118.0
	_context_panel.offset_right = 280.0
	_context_panel.offset_bottom = -64.0
	_context_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_context_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(UIStyle.BG, 0.78),
		Color.TRANSPARENT,
		16,
		false
	))
	_context_panel.visible = false
	_root.add_child(_context_panel)
	_context_label = UIStyle.make_label("", 17, UIStyle.TEXT)
	_context_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_context_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_context_panel.add_child(_context_label)


func _build_room_banner() -> void:
	_banner_panel = PanelContainer.new()
	_banner_panel.name = "RoomBanner"
	_banner_panel.anchor_left = 0.5
	_banner_panel.anchor_top = 0.5
	_banner_panel.anchor_right = 0.5
	_banner_panel.anchor_bottom = 0.5
	_banner_panel.offset_left = -310.0
	_banner_panel.offset_top = -70.0
	_banner_panel.offset_right = 310.0
	_banner_panel.offset_bottom = 70.0
	_banner_panel.pivot_offset = Vector2(310, 70)
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(UIStyle.BG, 0.58),
		Color.TRANSPARENT,
		16,
		false
	))
	_banner_panel.visible = false
	_root.add_child(_banner_panel)
	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	_banner_panel.add_child(content)
	_banner_area_label = UIStyle.make_label("", 14, UIStyle.GOLD)
	_banner_area_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_area_label)
	_banner_room_label = UIStyle.make_heading("", 24, UIStyle.TEXT)
	_banner_room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_room_label)
	_banner_subtitle_label = UIStyle.make_label("", 15, UIStyle.TEXT_MUTED)
	_banner_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_subtitle_label)


func _build_toast() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.name = "Toast"
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -300.0
	_toast_panel.offset_top = 220.0
	_toast_panel.offset_right = 300.0
	_toast_panel.offset_bottom = 282.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_root.add_child(_toast_panel)
	_toast_label = UIStyle.make_label("", 17, UIStyle.TEXT)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_panel.add_child(_toast_label)


func _build_overlay_layer() -> void:
	overlay_host = Control.new()
	overlay_host.name = "Overlays"
	overlay_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_host.theme = _theme
	add_child(overlay_host)
	UILayout.apply_design_canvas(overlay_host, self)

	_message_dim = ColorRect.new()
	_message_dim.name = "MessageDim"
	_message_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_message_dim.color = UIStyle.SCRIM
	_message_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_message_dim.visible = false
	overlay_host.add_child(_message_dim)

	_message_card = PanelContainer.new()
	_message_card.name = "MessageCard"
	_message_card.anchor_left = 0.5
	_message_card.anchor_top = 1.0
	_message_card.anchor_right = 0.5
	_message_card.anchor_bottom = 1.0
	_message_card.offset_left = -380.0
	_message_card.offset_top = -300.0
	_message_card.offset_right = 380.0
	_message_card.offset_bottom = -20.0
	_message_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_message_card.visible = false
	overlay_host.add_child(_message_card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	_message_card.add_child(content)
	_message_title = UIStyle.make_heading("", 28, UIStyle.GOLD)
	content.add_child(_message_title)
	var rule := HSeparator.new()
	content.add_child(rule)
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_scroll.clip_contents = true
	UIStyle.apply_scroll_theme(body_scroll)
	content.add_child(body_scroll)
	_message_body = RichTextLabel.new()
	_message_body.fit_content = true
	_message_body.scroll_active = false
	_message_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_message_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_message_body.add_theme_font_size_override("normal_font_size", 20)
	_message_body.add_theme_color_override("default_color", UIStyle.TEXT)
	body_scroll.add_child(_message_body)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(footer)
	_message_close = Button.new()
	_message_close.text = "关闭"
	_message_close.custom_minimum_size = Vector2(130, 44)
	UIStyle.apply_button_icon(_message_close, "close", 18)
	_message_close.pressed.connect(_on_message_close_pressed)
	footer.add_child(_message_close)


func _build_flash_layer() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.48, 1.0])
	gradient.colors = PackedColorArray([
		Color(1, 1, 1, 0),
		Color(0.55, 0.12, 0.18, 0.92),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 512
	texture.height = 512
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.05, 1.05)

	_vignette_rect = TextureRect.new()
	_vignette_rect.name = "EncounterVignette"
	_vignette_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette_rect.texture = texture
	_vignette_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_rect.modulate = Color(1, 1, 1, 0)
	add_child(_vignette_rect)

	_flash_rect = ColorRect.new()
	_flash_rect.name = "EncounterFlash"
	_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = UIStyle.GOLD_BRIGHT
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.modulate = Color(1, 1, 1, 0)
	add_child(_flash_rect)


func _apply_responsive_layout() -> void:
	if _root == null:
		return
	UILayout.apply_design_canvas(_root, self)
	if overlay_host != null:
		UILayout.apply_design_canvas(overlay_host, self)
	var compact := UILayout.is_compact(self)
	_compact = compact
	var design := _root.size
	var outer := 8.0 if compact else 18.0

	if compact:
		var side_width := minf(300.0, design.x * 0.38)
		_place_control(_area_panel, Rect2(outer, outer, side_width, 80.0))
		_place_control(_danger_panel, Rect2(outer, outer + 86.0, side_width, 44.0))
		_place_control(_party_panel, Rect2(design.x - 304.0, outer, 280.0, 222.0))
		_place_control(_party_scrim, Rect2(design.x - 380.0, 0.0, 380.0, design.y))
		_place_control(_dpad_holder, Rect2(outer, design.y - 164.0, 156.0, 156.0))
		_place_control(_interact_button, Rect2(design.x - 104.0, design.y - 108.0, 88.0, 88.0))
		_place_control(_menu_button, Rect2(design.x - 152.0, design.y - 166.0, 138.0, 44.0))
		var context_width := minf(500.0, design.x - 440.0)
		_place_control(_context_panel, Rect2((design.x - context_width) * 0.5, design.y - 58.0, context_width, 46.0))
		_place_control(_banner_panel, Rect2((design.x - 280.0) * 0.5, 150.0, 280.0, 40.0))
		_place_control(_toast_panel, Rect2((design.x - 400.0) * 0.5, 278.0, 400.0, 46.0))
		var message_width := minf(700.0, design.x - 24.0)
		_place_control(_message_card, Rect2((design.x - message_width) * 0.5, design.y - 292.0, message_width, 280.0))
		_area_hint.visible = false
	else:
		_place_control(_area_panel, Rect2(18.0, 18.0, 350.0, 106.0))
		_place_control(_danger_panel, Rect2(18.0, 132.0, 350.0, 58.0))
		_place_control(_party_panel, Rect2(design.x - 420.0, 18.0, 394.0, 200.0))
		_place_control(_party_scrim, Rect2(design.x - 470.0, 0.0, 470.0, design.y))
		_place_control(_dpad_holder, Rect2(18.0, design.y - 184.0, 166.0, 166.0))
		_place_control(_interact_button, Rect2(design.x - 112.0, design.y - 112.0, 96.0, 96.0))
		_place_control(_menu_button, Rect2(design.x - 160.0, design.y - 166.0, 138.0, 44.0))
		_place_control(_context_panel, Rect2((design.x - 560.0) * 0.5, design.y - 104.0, 560.0, 46.0))
		_place_control(_banner_panel, Rect2((design.x - 420.0) * 0.5, 86.0, 420.0, 58.0))
		_place_control(_toast_panel, Rect2((design.x - 520.0) * 0.5, 250.0, 520.0, 50.0))
		_place_control(_message_card, Rect2((design.x - 820.0) * 0.5, design.y - 300.0, 820.0, 280.0))
		_area_hint.visible = true

	_banner_panel.pivot_offset = _banner_panel.size * 0.5
	_area_label.add_theme_font_size_override("font_size", 15 if compact else 16)
	_room_label.add_theme_font_size_override("font_size", 24 if compact else 29)
	_gold_label.add_theme_font_size_override("font_size", 15)
	_danger_label.add_theme_font_size_override("font_size", 15)
	_danger_meta.add_theme_font_size_override("font_size", 14)
	_banner_area_label.add_theme_font_size_override("font_size", 13)
	_banner_room_label.add_theme_font_size_override("font_size", 19 if compact else 24)
	_banner_subtitle_label.add_theme_font_size_override("font_size", 15)
	_danger_meta.visible = not compact
	_party_title.visible = not compact
	_banner_area_label.visible = false
	_dpad_buttons[0].position = Vector2(53.0, 2.0)
	_dpad_buttons[1].position = Vector2(2.0, 52.0)
	_dpad_buttons[2].position = Vector2(104.0, 52.0)
	_dpad_buttons[3].position = Vector2(53.0, 102.0)
	for button in _dpad_buttons:
		button.size = Vector2(46.0, 46.0)
	_dpad_center.position = Vector2(53.0, 52.0)
	_dpad_center.size = Vector2(46.0, 46.0)
	if _party_rows != null and not GameState.party.is_empty():
		_refresh_party_rows()

func _place_control(control: Control, rect: Rect2) -> void:
	if control == null:
		return
	control.anchor_left = 0.0
	control.anchor_top = 0.0
	control.anchor_right = 0.0
	control.anchor_bottom = 0.0
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.position.x + rect.size.x
	control.offset_bottom = rect.position.y + rect.size.y


func _place_right_anchored(
	control: Control,
	right_margin: float,
	top: float,
	width: float,
	height: float
) -> void:
	if control == null:
		return
	control.anchor_left = 1.0
	control.anchor_top = 0.0
	control.anchor_right = 1.0
	control.anchor_bottom = 0.0
	control.offset_left = -right_margin - width
	control.offset_top = top
	control.offset_right = -right_margin
	control.offset_bottom = top + height


func _add_dpad_button(
	parent: Control,
	icon_name: String,
	direction: String,
	position_value: Vector2,
	size_value: Vector2
) -> void:
	var button := Button.new()
	button.text = ""
	button.icon = UIStyle.icon_texture(icon_name)
	button.expand_icon = false
	button.add_theme_constant_override("icon_max_width", 20)
	button.position = position_value
	button.size = size_value
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_color_override("icon_normal_color", UIStyle.TEXT)
	button.add_theme_color_override("icon_hover_color", UIStyle.GOLD_BRIGHT)
	button.add_theme_color_override("icon_pressed_color", UIStyle.GOLD)
	button.add_theme_color_override("icon_disabled_color", UIStyle.TEXT_DIM)
	button.add_theme_stylebox_override("normal", UIStyle.touch_style(
		Color(1, 1, 1, 0.07),
		Color.TRANSPARENT,
		14
	))
	button.add_theme_stylebox_override("hover", UIStyle.touch_style(
		Color(1, 1, 1, 0.11),
		Color.TRANSPARENT,
		14
	))
	button.add_theme_stylebox_override("pressed", UIStyle.button_style(
		Color(0.874, 0.741, 0.510, 0.20),
		Color.TRANSPARENT,
		14
	))
	button.add_theme_stylebox_override("disabled", UIStyle.touch_style(
		Color(1, 1, 1, 0.02),
		Color.TRANSPARENT,
		14
	))
	button.button_down.connect(_on_move_button_down.bind(direction))
	parent.add_child(button)
	_dpad_buttons.append(button)


func _refresh_party_rows() -> void:
	UIStyle.clear_children(_party_rows)
	var compact := _compact
	var row_height := 68.0 if compact else 58.0
	var portrait_size := 30.0 if compact else 30.0
	var active_ids: Array = GameState.active_party
	if active_ids.is_empty():
		active_ids = GameState.party_heroes()
	if active_ids.is_empty():
		_party_rows.add_child(UIStyle.make_label("尚无成员", 17, UIStyle.TEXT_MUTED))
		return
	for raw_id in active_ids.slice(0, 3):
		var hero_id := str(raw_id)
		if not GameState.party.has(hero_id):
			continue
		var hero_state: Dictionary = GameState.party.get(hero_id, {})
		var character: Dictionary = DataDB.characters.get(hero_id, {})
		var stats: Dictionary = GameState.effective_hero_stats(hero_id)
		var hp := int(hero_state.get("hp", 0))
		var max_hp := int(stats.get("hp", 1))
		var mp := int(hero_state.get("mp", 0))
		var max_mp := int(stats.get("mp", 1))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.custom_minimum_size = Vector2(0, row_height)
		_party_rows.add_child(row)
		var portrait := TextureRect.new()
		portrait.custom_minimum_size = Vector2(portrait_size, portrait_size)
		portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var portrait_path := "res://assets/characters/%s/portrait.png" % hero_id
		if ResourceLoader.exists(portrait_path):
			portrait.texture = load(portrait_path)
		row.add_child(portrait)
		var info := VBoxContainer.new()
		info.add_theme_constant_override("separation", 0)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var top_line := HBoxContainer.new()
		top_line.add_theme_constant_override("separation", 5)
		info.add_child(top_line)
		var name_label := UIStyle.make_label(
			str(character.get("name", hero_id)),
			17,
			UIStyle.TEXT
		)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_font_size_override("font_size", 17)
		name_label.add_theme_constant_override("outline_size", 4 if compact else 2)
		if compact:
			name_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
			name_label.add_theme_constant_override("shadow_offset_x", 2)
			name_label.add_theme_constant_override("shadow_offset_y", 2)
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		top_line.add_child(name_label)
		var level_label := UIStyle.make_label(
			"Lv.%d" % int(hero_state.get("level", 1)),
			13,
			UIStyle.TEXT_MUTED
		)
		level_label.add_theme_font_size_override("font_size", 13 if compact else 15)
		level_label.add_theme_constant_override("outline_size", 3 if compact else 2)
		if compact:
			level_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
			level_label.add_theme_constant_override("shadow_offset_x", 1)
			level_label.add_theme_constant_override("shadow_offset_y", 1)
		top_line.add_child(level_label)
		info.add_child(_party_vital_line("HP", hp, max_hp, UIStyle.BLOOD, compact))
		info.add_child(_party_vital_line("MP", mp, max_mp, UIStyle.STEEL, compact))


func _party_vital_line(
	tag_text: String,
	value: int,
	maximum: int,
	fill_color: Color,
	compact: bool
) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 4)
	line.custom_minimum_size = Vector2(0.0, 17.0 if compact else 17.0)
	if compact:
		var icon_name := "heart" if tag_text == "HP" else "droplet"
		var icon_wrap := Control.new()
		icon_wrap.custom_minimum_size = Vector2(16.0, 17.0)
		icon_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon_shadow := UIStyle.make_icon(icon_name, 13, Color(0, 0, 0, 0.72))
		icon_shadow.position = Vector2(1.0, 2.0)
		icon_wrap.add_child(icon_shadow)
		var vital_icon := UIStyle.make_icon(icon_name, 13, fill_color.lightened(0.18))
		icon_wrap.add_child(vital_icon)
		line.add_child(icon_wrap)
	else:
		var tag := Label.new()
		tag.text = tag_text
		tag.add_theme_font_override("font", UIStyle.get_body_font())
		tag.add_theme_font_size_override("font_size", 15)
		tag.add_theme_color_override("font_color", fill_color.lightened(0.24))
		tag.custom_minimum_size = Vector2(20.0, 0.0)
		line.add_child(tag)
	var bar := UIStyle.make_progress_bar(value, maximum, fill_color, 4 if compact else 5)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(bar)
	var amount := Label.new()
	amount.text = str(maxi(value, 0)) if compact else "%d/%d" % [maxi(value, 0), maxi(maximum, 1)]
	amount.add_theme_font_override("font", UIStyle.get_body_font())
	amount.add_theme_font_size_override("font_size", 14 if compact else 15)
	amount.add_theme_color_override("font_color", UIStyle.TEXT)
	amount.add_theme_constant_override("outline_size", 3 if compact else 2)
	if compact:
		amount.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
		amount.add_theme_constant_override("shadow_offset_x", 1)
		amount.add_theme_constant_override("shadow_offset_y", 2)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	amount.custom_minimum_size = Vector2(34.0 if compact else 64.0, 0.0)
	amount.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	amount.clip_text = true
	line.add_child(amount)
	return line


func _refresh_danger(room: Dictionary) -> void:
	var danger := float(room.get("danger", 0.0))
	var safe := bool(room.get("safe", false))
	var color := UIStyle.danger_color(danger)
	var danger_percent := clampi(roundi(danger * 100.0), 0, 100)
	_danger_label.text = "危险度  %d%%" % danger_percent
	_danger_label.add_theme_color_override("font_color", color.darkened(0.22))
	_danger_meta.text = UIStyle.danger_text(danger, safe)
	_danger_meta.text += " · %d" % maxi(GameState.encounter_meter, 0)
	_danger_bar.max_value = 100.0
	_danger_bar.value = float(danger_percent)
	_danger_bar.add_theme_stylebox_override("fill", UIStyle.bar_fill(color))


func _toast_style(tone: String) -> StyleBoxFlat:
	var bg_color := Color(UIStyle.BG, 0.84)
	if tone == "rose":
		bg_color = Color(0.35, 0.10, 0.15, 0.78)
	elif tone == "sky":
		bg_color = Color(0.10, 0.17, 0.22, 0.78)
	elif tone == "leaf":
		bg_color = Color(0.10, 0.18, 0.13, 0.78)
	return UIStyle.panel_style(bg_color, Color.TRANSPARENT, 16, false)


func _message_fill(tone: String) -> Color:
	match tone:
		"rose":
			return Color(0.35, 0.10, 0.15, 0.88)
		"sky":
			return Color(0.10, 0.17, 0.22, 0.88)
		"leaf":
			return Color(0.10, 0.18, 0.13, 0.88)
		_:
			return UIStyle.GLASS_ELEVATED


func _toast_border_color(tone: String) -> Color:
	match tone:
		"rose":
			return UIStyle.BLOOD_SOFT
		"sky":
			return UIStyle.STEEL
		"leaf":
			return UIStyle.SAGE
		_:
			return UIStyle.GOLD


func _toast_text_color(tone: String) -> Color:
	match tone:
		"rose":
			return UIStyle.BLOOD_SOFT
		"sky":
			return UIStyle.STEEL_SOFT
		"leaf":
			return UIStyle.SAGE_SOFT
		_:
			return UIStyle.TEXT


func _on_move_button_down(direction: String) -> void:
	if _controls_enabled:
		UIStyle.haptic_tap()
		AudioManager.play_sfx("cursor")
		move_pressed.emit(direction)


func _on_interact_pressed() -> void:
	if _controls_enabled:
		UIStyle.haptic_tap()
		AudioManager.play_sfx("confirm")
		interact_pressed.emit()


func _on_menu_pressed() -> void:
	if _controls_enabled:
		UIStyle.haptic_tap()
		AudioManager.play_sfx("confirm")
		menu_pressed.emit()


func _on_message_close_pressed() -> void:
	close_message(true)


func _hide_banner() -> void:
	_banner_panel.visible = false


func _hide_toast() -> void:
	_toast_panel.visible = false
