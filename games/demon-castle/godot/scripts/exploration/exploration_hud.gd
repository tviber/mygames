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
var _message_body: Label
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
	_gold_label.text = "◆  %d G" % maxi(GameState.gold, 0)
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
	_banner_subtitle_label.text = str(room.get("subtitle", ""))
	_banner_subtitle_label.visible = not _banner_subtitle_label.text.is_empty()
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_panel.visible = true
	_banner_panel.modulate = Color.WHITE
	_banner_panel.scale = Vector2(0.96, 0.96)
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(1.9)
	_banner_tween.tween_property(_banner_panel, "modulate", Color(1, 1, 1, 0), 0.35)
	_banner_tween.tween_callback(_hide_banner)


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


func show_message(title_value: String, body_value: String, tone: String = "gold") -> void:
	_message_title.text = title_value
	_message_body.text = body_value
	_message_card.add_theme_stylebox_override("panel", UIStyle.panel_style(
		UIStyle.PARCHMENT_LIGHT,
		_toast_border_color(tone),
		18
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
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = 16.0
	panel.offset_top = 12.0
	panel.offset_right = 430.0
	panel.offset_bottom = 140.0
	var area_panel_style := UIStyle.panel_style(
		Color(1.0, 0.972, 0.86, 0.995),
		UIStyle.HONEY,
		15
	)
	area_panel_style.content_margin_top = 7.0
	area_panel_style.content_margin_bottom = 7.0
	panel.add_theme_stylebox_override("panel", area_panel_style)
	_root.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 3)
	panel.add_child(content)

	_area_label = UIStyle.make_label("第 1 章", 20, UIStyle.INK_SOFT)
	_area_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_area_label)

	_room_label = UIStyle.make_label("探索", 32, UIStyle.INK)
	_room_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_room_label)

	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", 12)
	content.add_child(meta)
	_gold_label = UIStyle.make_label("◆  0 G", 20, UIStyle.HONEY_DARK)
	meta.add_child(_gold_label)
	_area_hint = UIStyle.make_label("M 菜单  ·  E 互动", 18, UIStyle.INK_SOFT)
	_area_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_area_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	meta.add_child(_area_hint)

	var danger_panel := PanelContainer.new()
	danger_panel.name = "DangerPanel"
	_danger_panel = danger_panel
	danger_panel.anchor_left = 0.0
	danger_panel.anchor_top = 0.0
	danger_panel.anchor_right = 0.0
	danger_panel.anchor_bottom = 0.0
	danger_panel.offset_left = 16.0
	danger_panel.offset_top = 148.0
	danger_panel.offset_right = 400.0
	danger_panel.offset_bottom = 212.0
	var danger_panel_style := UIStyle.panel_style(
		Color(0.995, 0.96, 0.84, 0.985),
		UIStyle.HONEY_LIGHT,
		13
	)
	danger_panel_style.content_margin_top = 6.0
	danger_panel_style.content_margin_bottom = 6.0
	danger_panel.add_theme_stylebox_override("panel", danger_panel_style)
	_root.add_child(danger_panel)

	var danger_content := VBoxContainer.new()
	danger_content.add_theme_constant_override("separation", 2)
	danger_panel.add_child(danger_content)
	var danger_top := HBoxContainer.new()
	danger_top.add_theme_constant_override("separation", 8)
	danger_content.add_child(danger_top)
	_danger_label = UIStyle.make_label("暗雷危险度", 20, UIStyle.INK)
	danger_top.add_child(_danger_label)
	_danger_meta = UIStyle.make_label("安全区域", 18, UIStyle.INK_SOFT)
	_danger_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_danger_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	danger_top.add_child(_danger_meta)
	_danger_bar = UIStyle.make_progress_bar(0, 100, UIStyle.LEAF, 10)
	danger_content.add_child(_danger_bar)


func _build_party_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "PartyPanel"
	_party_panel = panel
	panel.anchor_left = 1.0
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -452.0
	panel.offset_top = 12.0
	panel.offset_right = -16.0
	panel.offset_bottom = 222.0
	var party_panel_style := UIStyle.panel_style(
		Color(1.0, 0.972, 0.86, 0.995),
		UIStyle.HONEY,
		15
	)
	party_panel_style.content_margin_top = 7.0
	party_panel_style.content_margin_bottom = 7.0
	panel.add_theme_stylebox_override("panel", party_panel_style)
	_root.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 5)
	panel.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := UIStyle.make_label("亮色队伍  ·  ACTIVE PARTY", 20, UIStyle.HONEY_DARK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var crest := UIStyle.make_label("✦", 22, UIStyle.SKY)
	header.add_child(crest)

	_party_rows = VBoxContainer.new()
	_party_rows.add_theme_constant_override("separation", 2)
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
		Color(1.0, 0.97, 0.86, 0.42),
		Color(0.77, 0.54, 0.17, 0.55),
		28
	))
	dpad_holder.add_child(_dpad_panel)

	_add_dpad_button(dpad_holder, "▲", "up", Vector2(58, 5), Vector2(50, 48))
	_add_dpad_button(dpad_holder, "◀", "left", Vector2(5, 58), Vector2(50, 48))
	_add_dpad_button(dpad_holder, "▶", "right", Vector2(111, 58), Vector2(50, 48))
	_add_dpad_button(dpad_holder, "▼", "down", Vector2(58, 111), Vector2(50, 48))

	var center := Panel.new()
	_dpad_center = center
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.position = Vector2(62, 62)
	center.size = Vector2(42, 42)
	center.add_theme_stylebox_override("panel", UIStyle.touch_style(
		Color(0.98, 0.84, 0.48, 0.72),
		UIStyle.HONEY_DARK,
		21
	))
	dpad_holder.add_child(center)
	var center_label := UIStyle.make_label("行", 17, UIStyle.INK)
	center_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	center.add_child(center_label)

	_interact_button = Button.new()
	_interact_button.name = "InteractButton"
	_interact_button.text = "互动\nE"
	_interact_button.anchor_left = 1.0
	_interact_button.anchor_top = 1.0
	_interact_button.anchor_right = 1.0
	_interact_button.anchor_bottom = 1.0
	_interact_button.offset_left = -112.0
	_interact_button.offset_top = -112.0
	_interact_button.offset_right = -16.0
	_interact_button.offset_bottom = -16.0
	_interact_button.focus_mode = Control.FOCUS_NONE
	_interact_button.add_theme_font_size_override("font_size", 24)
	_interact_button.add_theme_stylebox_override("normal", UIStyle.round_touch_style())
	_interact_button.add_theme_stylebox_override("hover", UIStyle.round_touch_style())
	_interact_button.add_theme_stylebox_override("pressed", UIStyle.button_style(
		Color("eabf4b"),
		UIStyle.HONEY_DARK,
		38
	))
	_interact_button.add_theme_stylebox_override("disabled", UIStyle.round_touch_style())
	_interact_button.pressed.connect(_on_interact_pressed)
	_root.add_child(_interact_button)

	_menu_button = Button.new()
	_menu_button.name = "MenuButton"
	_menu_button.text = "菜单  M"
	_menu_button.anchor_left = 1.0
	_menu_button.anchor_top = 1.0
	_menu_button.anchor_right = 1.0
	_menu_button.anchor_bottom = 1.0
	_menu_button.offset_left = -146.0
	_menu_button.offset_top = -170.0
	_menu_button.offset_right = -16.0
	_menu_button.offset_bottom = -122.0
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.add_theme_font_size_override("font_size", 22)
	_menu_button.add_theme_stylebox_override("normal", UIStyle.touch_style(
		Color(0.75, 0.92, 0.98, 0.78),
		UIStyle.SKY,
		13
	))
	_menu_button.add_theme_stylebox_override("hover", UIStyle.touch_style(
		Color(0.86, 0.97, 1.0, 0.9),
		UIStyle.SKY,
		13
	))
	_menu_button.add_theme_stylebox_override("pressed", UIStyle.button_style(
		Color("b9e4f2"),
		UIStyle.SKY,
		13
	))
	_menu_button.add_theme_stylebox_override("disabled", UIStyle.touch_style(
		Color(0.75, 0.80, 0.82, 0.45),
		Color(0.52, 0.64, 0.68, 0.5),
		13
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
		Color(0.88, 0.96, 0.995, 0.985),
		Color("3d88a5"),
		13,
		true
	))
	_context_panel.visible = false
	_root.add_child(_context_panel)
	_context_label = UIStyle.make_label("", 20, Color("233f49"))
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
		Color(1.0, 0.97, 0.86, 0.998),
		UIStyle.HONEY,
		18,
		true
	))
	_banner_panel.visible = false
	_root.add_child(_banner_panel)
	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	_banner_panel.add_child(content)
	_banner_area_label = UIStyle.make_label("", 18, Color("2b7289"))
	_banner_area_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_area_label)
	_banner_room_label = UIStyle.make_label("", 36, Color("2d1b10"))
	_banner_room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_banner_room_label)
	_banner_subtitle_label = UIStyle.make_label("", 18, Color("604331"))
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
	_toast_label = UIStyle.make_label("", 20, UIStyle.INK)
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
	_message_dim.color = Color(0.25, 0.15, 0.07, 0.32)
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
	_message_title = UIStyle.make_label("", 28, UIStyle.HONEY_DARK)
	content.add_child(_message_title)
	var rule := HSeparator.new()
	content.add_child(rule)
	_message_body = UIStyle.make_label("", 22, UIStyle.INK)
	_message_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_message_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_message_body)
	var footer := HBoxContainer.new()
	content.add_child(footer)
	var footer_hint := UIStyle.make_label("调查记录 · 旅途手札", 18, UIStyle.INK_SOFT)
	footer_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(footer_hint)
	_message_close = Button.new()
	_message_close.text = "收起  E"
	_message_close.custom_minimum_size = Vector2(150, 50)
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
	_flash_rect.color = UIStyle.HONEY_LIGHT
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
	var design := _root.size
	var outer := 8.0 if compact else 18.0

	if compact:
		var side_width := minf(372.0, design.x * 0.44)
		_place_control(_area_panel, Rect2(outer, outer, side_width, 124.0))
		_place_control(_danger_panel, Rect2(outer, outer + 134.0, side_width, 64.0))
		_place_control(_party_panel, Rect2(design.x - 398.0, outer, 390.0, 210.0))
		_place_control(_dpad_holder, Rect2(outer, design.y - 164.0, 156.0, 156.0))
		_place_control(_interact_button, Rect2(design.x - 108.0, design.y - 108.0, 96.0, 96.0))
		_place_control(_menu_button, Rect2(design.x - 154.0, design.y - 164.0, 138.0, 48.0))
		var context_width := minf(520.0, design.x - 430.0)
		_place_control(_context_panel, Rect2((design.x - context_width) * 0.5, design.y - 58.0, context_width, 50.0))
		_place_control(_banner_panel, Rect2((design.x - 420.0) * 0.5, (design.y - 128.0) * 0.5, 420.0, 128.0))
		_place_control(_toast_panel, Rect2((design.x - 420.0) * 0.5, 210.0, 420.0, 56.0))
		var message_width := minf(700.0, design.x - 24.0)
		_place_control(_message_card, Rect2((design.x - message_width) * 0.5, design.y - 312.0, message_width, 300.0))
		_area_hint.visible = false
	else:
		_place_control(_area_panel, Rect2(18.0, 14.0, 430.0, 128.0))
		_place_control(_danger_panel, Rect2(18.0, 150.0, 400.0, 64.0))
		_place_control(_party_panel, Rect2(design.x - 452.0, 14.0, 434.0, 210.0))
		_place_control(_dpad_holder, Rect2(18.0, design.y - 184.0, 166.0, 166.0))
		_place_control(_interact_button, Rect2(design.x - 112.0, design.y - 112.0, 96.0, 96.0))
		_place_control(_menu_button, Rect2(design.x - 156.0, design.y - 168.0, 138.0, 48.0))
		_place_control(_context_panel, Rect2((design.x - 560.0) * 0.5, design.y - 118.0, 560.0, 50.0))
		_place_control(_banner_panel, Rect2((design.x - 620.0) * 0.5, (design.y - 140.0) * 0.5, 620.0, 140.0))
		_place_control(_toast_panel, Rect2((design.x - 560.0) * 0.5, 220.0, 560.0, 62.0))
		_place_control(_message_card, Rect2((design.x - 820.0) * 0.5, design.y - 300.0, 820.0, 280.0))
		_area_hint.visible = true

	_banner_panel.pivot_offset = _banner_panel.size * 0.5
	_area_label.add_theme_font_size_override("font_size", 20)
	_room_label.add_theme_font_size_override("font_size", 32)
	_gold_label.add_theme_font_size_override("font_size", 20)
	_danger_label.add_theme_font_size_override("font_size", 20)
	_danger_meta.add_theme_font_size_override("font_size", 20)
	_danger_meta.visible = not compact
	_dpad_buttons[0].position = Vector2(53.0, 2.0)
	_dpad_buttons[1].position = Vector2(2.0, 52.0)
	_dpad_buttons[2].position = Vector2(104.0, 52.0)
	_dpad_buttons[3].position = Vector2(53.0, 102.0)
	for button in _dpad_buttons:
		button.size = Vector2(46.0, 46.0)
	_dpad_center.position = Vector2(53.0, 52.0)
	_dpad_center.size = Vector2(46.0, 46.0)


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


func _add_dpad_button(
	parent: Control,
	label_text: String,
	direction: String,
	position_value: Vector2,
	size_value: Vector2
) -> void:
	var button := Button.new()
	button.text = label_text
	button.position = position_value
	button.size = size_value
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", UIStyle.HONEY_DARK)
	button.add_theme_color_override("font_hover_color", UIStyle.HONEY_DARK)
	button.add_theme_stylebox_override("normal", UIStyle.touch_style(
		Color(1.0, 0.975, 0.88, 0.76),
		Color(0.76, 0.54, 0.20, 0.78),
		12
	))
	button.add_theme_stylebox_override("hover", UIStyle.touch_style(
		Color(1.0, 0.995, 0.92, 0.94),
		UIStyle.SKY,
		12
	))
	button.add_theme_stylebox_override("pressed", UIStyle.button_style(
		Color("f0c65c"),
		UIStyle.HONEY_DARK,
		12
	))
	button.add_theme_stylebox_override("disabled", UIStyle.touch_style(
		Color(0.90, 0.87, 0.78, 0.35),
		Color(0.62, 0.53, 0.38, 0.42),
		12
	))
	button.button_down.connect(_on_move_button_down.bind(direction))
	parent.add_child(button)
	_dpad_buttons.append(button)


func _refresh_party_rows() -> void:
	UIStyle.clear_children(_party_rows)
	var active_ids: Array = GameState.active_party
	if active_ids.is_empty():
		active_ids = GameState.party_heroes()
	if active_ids.is_empty():
		_party_rows.add_child(UIStyle.make_label("尚无队伍成员", 20, UIStyle.INK_SOFT))
		return
	var lines: Array[String] = []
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
		lines.append(
			"[color=#362419]%s Lv.%d[/color]   [color=#a74652]HP %d/%d[/color]   [color=#2d7288]MP %d/%d[/color]"
			% [
				str(character.get("name", hero_id)),
				int(hero_state.get("level", 1)),
				hp,
				max_hp,
				mp,
				max_mp,
			]
		)
	var rich := RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.fit_content = true
	rich.scroll_active = false
	rich.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rich.add_theme_font_override("normal_font", UIStyle.get_ui_font())
	rich.add_theme_font_size_override("normal_font_size", 20)
	rich.add_theme_constant_override("line_separation", 6)
	rich.text = "\n".join(lines)
	_party_rows.add_child(rich)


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
	var border_color := _toast_border_color(tone)
	var bg_color := UIStyle.PARCHMENT_LIGHT
	if tone == "rose":
		bg_color = Color("fff0f0")
	elif tone == "sky":
		bg_color = Color("eefaff")
	elif tone == "leaf":
		bg_color = Color("f2fbe9")
	return UIStyle.panel_style(bg_color, border_color, 14, true)


func _toast_border_color(tone: String) -> Color:
	match tone:
		"rose":
			return UIStyle.ROSE
		"sky":
			return UIStyle.SKY
		"leaf":
			return UIStyle.LEAF
		_:
			return UIStyle.HONEY


func _toast_text_color(tone: String) -> Color:
	match tone:
		"rose":
			return Color("8e2f38")
		"sky":
			return Color("27677d")
		"leaf":
			return Color("3c7137")
		_:
			return UIStyle.INK


func _on_move_button_down(direction: String) -> void:
	if _controls_enabled:
		AudioManager.play_sfx("cursor")
		move_pressed.emit(direction)


func _on_interact_pressed() -> void:
	if _controls_enabled:
		AudioManager.play_sfx("confirm")
		interact_pressed.emit()


func _on_menu_pressed() -> void:
	if _controls_enabled:
		AudioManager.play_sfx("confirm")
		menu_pressed.emit()


func _on_message_close_pressed() -> void:
	close_message(true)


func _hide_banner() -> void:
	_banner_panel.visible = false


func _hide_toast() -> void:
	_toast_panel.visible = false
