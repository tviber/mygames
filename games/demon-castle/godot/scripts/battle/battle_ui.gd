extends RefCounted

# 战斗界面构建/布局/控件工厂集合。
# 通过 battle 引用（动态访问其成员）完成 UI 组装，保持与原先完全一致的视觉与行为。
# 拆分自 battle.gd，用于降低单一文件体积并集中管理 UI 逻辑。

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const BattleStageScript := preload("res://scripts/battle/battle_stage.gd")
const BattlePanelScript := preload("res://scripts/battle/battle_panel.gd")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")

const IVORY := UIStyle.TEXT
const PANEL_FILL := UIStyle.GLASS_ELEVATED
const PANEL_FILL_SOFT := UIStyle.GLASS_SOFT
const HONEY := UIStyle.GOLD
const HONEY_LIGHT := UIStyle.GOLD_BRIGHT
const SKY := UIStyle.STEEL
const SKY_LIGHT := UIStyle.STEEL_SOFT
const LEAF := UIStyle.SAGE
const LEAF_LIGHT := UIStyle.SAGE_SOFT
const ROSE := UIStyle.BLOOD
const ROSE_DARK := UIStyle.BLOOD_SOFT
const INK := UIStyle.TEXT
const MUTED := UIStyle.TEXT_MUTED
const CREAM := UIStyle.TEXT

var battle

var _turn_chip_pool: Array = []
var _turn_waiting_label: Label = null
var _card_style_cache: Dictionary = {}


func _px(compact_value: float, desktop_value: float) -> float:
	if not battle._compact:
		return desktop_value
	return compact_value * battle._ui_scale


func _font_size(desktop_size: int, compact_size: int) -> int:
	if not battle._compact:
		return maxi(UILayout.MIN_BODY_FONT, desktop_size)
	return maxi(UILayout.MIN_BODY_FONT, ceili(float(compact_size) * battle._ui_scale))


func _physical_font_size(desktop_size: int, compact_size: int) -> int:
	if not battle._compact:
		return desktop_size
	return maxi(1, ceili(float(compact_size) * battle._ui_scale))


func _make_panel(panel_name: String, fill: Color, border: Color, radius: int, padding: float, shadow: bool) -> PanelContainer:
	var panel := BattlePanelScript.new()
	panel.name = panel_name
	panel.clip_contents = true
	panel.configure(fill, border, radius, padding, shadow)
	return panel


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	font_size = maxi(font_size, 13 if font_size <= 13 else 17)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font_size >= 26:
		label.add_theme_font_override("font", UIStyle.get_heading_font())
	return label


func _make_button(text: String, accent_color: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", _font_size(20, 20))
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", UIStyle.GOLD)
	button.add_theme_color_override("font_disabled_color", UIStyle.TEXT_DIM)
	button.add_theme_font_override("font", UIStyle.get_heading_font())
	button.add_theme_stylebox_override("normal", UIStyle.button_style(UIStyle.ROW_PRIMARY, Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("hover", UIStyle.button_style(Color(1, 1, 1, 0.09), Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("pressed", UIStyle.button_style(Color(0.874, 0.741, 0.510, 0.18), Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("focus", UIStyle.focus_style())
	button.add_theme_stylebox_override("disabled", UIStyle.button_style(Color(1, 1, 1, 0.025), Color.TRANSPARENT, 14))
	return button


func build_interface() -> void:
	var b = battle
	b._stage = Control.new()
	b._stage.name = "Stage"
	b._stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(b._stage)

	b._backdrop = BattleStageScript.new()
	b._backdrop.name = "BrightStage"
	b._backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._backdrop)
	var map_id := int(b.options.get("battle_map_id", 0))
	if map_id <= 0:
		var room_id := str(b.options.get("room_id", b.encounter.get("room_id", GameState.current_room)))
		map_id = DataDB.encounter_battle_map_id(b.encounter_id, room_id, int(b.options.get("source_scene", -1)))
	var background_path := DataDB.battle_map_background(map_id)
	if background_path.is_empty():
		background_path = str(b.options.get("background", ""))
	if background_path.is_empty() or not ResourceLoader.exists(background_path):
		background_path = DataDB.battle_background(b.area_id)
	b._backdrop.setup(b.area_id, background_path)

	var stage_scrim := ColorRect.new()
	stage_scrim.name = "StageScrim"
	stage_scrim.color = Color(0.02, 0.014, 0.03, 0.28)
	stage_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(stage_scrim)

	b._fighter_layer = Control.new()
	b._fighter_layer.name = "Fighters"
	b._fighter_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._fighter_layer)

	b._fx_layer = Control.new()
	b._fx_layer.name = "Effects"
	b._fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._fx_layer)

	b._flash_overlay = ColorRect.new()
	b._flash_overlay.name = "Flash"
	b._flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._flash_overlay.color = Color(1.0, 0.93, 0.66, 0.0)
	b._flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._stage.add_child(b._flash_overlay)
	b._fx.bind(b, b._stage, b._fx_layer, b._flash_overlay)

	b._ui_layer = Control.new()
	b._ui_layer.name = "HUD"
	b._ui_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._ui_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(b._ui_layer)

	build_header()
	build_log_panel()
	build_command_panel()
	build_party_cards()
	build_intro_overlay()
	build_result_overlay()
	b._update_auto_button()


func build_header() -> void:
	var b = battle
	b._encounter_panel = _make_panel("EncounterPanel", Color.TRANSPARENT, Color.TRANSPARENT, 14, 2.0, false)
	b._ui_layer.add_child(b._encounter_panel)
	var encounter_box := VBoxContainer.new()
	encounter_box.add_theme_constant_override("separation", 0)
	b._encounter_panel.add_child(encounter_box)
	b._encounter_title = _make_label("遭遇", 26, UIStyle.TEXT)
	b._encounter_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b._encounter_title.add_theme_font_override("font", UIStyle.get_heading_font())
	b._encounter_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	b._encounter_title.add_theme_constant_override("shadow_offset_y", 2)
	encounter_box.add_child(b._encounter_title)
	b._encounter_subtitle = _make_label("", 16, MUTED)
	b._encounter_subtitle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	encounter_box.add_child(b._encounter_subtitle)
	# The intro and battle log retain the encounter name and subtitle. The HUD
	# uses that space for target identity and a labeled, live HP bar.
	b._encounter_title.hide()
	b._encounter_subtitle.hide()
	b._target_name = _make_label("", 22, INK)
	b._target_name.name = "TargetName"
	b._target_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	encounter_box.add_child(b._target_name)
	b._target_health = _make_label("", 15, INK)
	b._target_health.name = "TargetHealth"
	encounter_box.add_child(b._target_health)
	b._target_hp = ProgressBar.new()
	b._target_hp.name = "TargetHP"
	b._target_hp.show_percentage = false
	b._target_hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b._target_hp.custom_minimum_size = Vector2(0, 7)
	b._target_hp.add_theme_stylebox_override("background", UIStyle.button_style(Color("#352233"), Color.TRANSPARENT, 3))
	b._target_hp.add_theme_stylebox_override("fill", UIStyle.button_style(ROSE, Color.TRANSPARENT, 3))
	encounter_box.add_child(b._target_hp)

	b._turn_panel = _make_panel("TurnPanel", Color.TRANSPARENT, Color.TRANSPARENT, 12, 1.0, false)
	b._ui_layer.add_child(b._turn_panel)
	var turn_root := HBoxContainer.new()
	turn_root.add_theme_constant_override("separation", 6)
	b._turn_panel.add_child(turn_root)
	b._turn_title = _make_label("行动顺序", 14, MUTED)
	b._turn_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	turn_root.add_child(b._turn_title)
	b._turn_row = HBoxContainer.new()
	b._turn_row.add_theme_constant_override("separation", 5)
	b._turn_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	turn_root.add_child(b._turn_row)

	b._auto_button = Button.new()
	b._auto_button.name = "AutoBattleButton"
	b._auto_button.text = "AUTO  OFF"
	b._auto_button.focus_mode = Control.FOCUS_ALL
	b._auto_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b._auto_button.add_theme_color_override("font_color", MUTED)
	b._auto_button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT)
	b._auto_button.add_theme_color_override("font_pressed_color", UIStyle.GOLD)
	b._auto_button.add_theme_color_override("font_disabled_color", UIStyle.TEXT_DIM)
	b._auto_button.add_theme_stylebox_override("normal", UIStyle.touch_style(
		Color(1, 1, 1, 0.035), Color.TRANSPARENT, 16
	))
	b._auto_button.add_theme_stylebox_override("hover", UIStyle.touch_style(
		Color(1, 1, 1, 0.075), Color.TRANSPARENT, 16
	))
	b._auto_button.add_theme_stylebox_override("pressed", UIStyle.touch_style(
		Color(0.874, 0.741, 0.510, 0.15), Color.TRANSPARENT, 16
	))
	b._auto_button.add_theme_stylebox_override("focus", UIStyle.focus_style())
	b._auto_button.pressed.connect(b._toggle_auto_battle)
	b._ui_layer.add_child(b._auto_button)

	b._encounter_title.text = str(b.encounter.get("name", "遭遇战"))
	b._encounter_subtitle.text = str(b.encounter.get("subtitle", "敌人挡住了去路。"))


func build_log_panel() -> void:
	var b = battle
	b._log_panel = _make_panel("BattleLogPanel", Color(UIStyle.BG, 0.36), Color.TRANSPARENT, 16, 6.0, false)
	b._ui_layer.add_child(b._log_panel)
	var log_box := VBoxContainer.new()
	log_box.add_theme_constant_override("separation", 0)
	b._log_panel.add_child(log_box)
	b._log_label = RichTextLabel.new()
	b._log_label.name = "LogText"
	b._log_label.bbcode_enabled = true
	b._log_label.fit_content = false
	b._log_label.scroll_active = true
	b._log_label.scroll_following = true
	b._log_label.selection_enabled = false
	b._log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b._log_label.add_theme_color_override("default_color", UIStyle.TEXT_MUTED)
	b._log_label.add_theme_font_size_override("normal_font_size", 16)
	b._log_label.add_theme_font_size_override("italics_font_size", 16)
	b._log_label.add_theme_font_size_override("bold_font_size", 16)
	log_box.add_child(b._log_label)


func build_command_panel() -> void:
	var b = battle
	b._command_panel = _make_panel("CommandPanel", Color(UIStyle.BG, 0.80), Color.TRANSPARENT, 16, 8.0, true)
	b._ui_layer.add_child(b._command_panel)
	var command_root := VBoxContainer.new()
	command_root.add_theme_constant_override("separation", 4)
	b._command_panel.add_child(command_root)
	var command_header := HBoxContainer.new()
	command_header.add_theme_constant_override("separation", 8)
	command_root.add_child(command_header)
	b._command_title = _make_label("行动", 16, UIStyle.GOLD)
	command_header.add_child(b._command_title)
	b._command_box = VBoxContainer.new()
	b._command_box.add_theme_constant_override("separation", 3)
	b._command_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	command_root.add_child(b._command_box)
	b._command_notice = _make_label("", 14, MUTED)
	b._command_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b._command_notice.max_lines_visible = 2
	b._command_notice.visible = false
	command_root.add_child(b._command_notice)


func build_party_cards() -> void:
	battle._party_cards.clear()


func build_intro_overlay() -> void:
	var b = battle
	b._intro_overlay = Control.new()
	b._intro_overlay.name = "IntroOverlay"
	b._intro_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	b._intro_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._intro_overlay.visible = false
	b._ui_layer.add_child(b._intro_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.012, 0.03, 0.44)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._intro_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._intro_overlay.add_child(center)
	b._intro_panel = _make_panel("IntroPanel", UIStyle.GLASS_ELEVATED, Color.TRANSPARENT, 18, 18.0, true)
	b._intro_panel.custom_minimum_size = Vector2(560.0, 150.0)
	center.add_child(b._intro_panel)
	var intro_box := VBoxContainer.new()
	intro_box.alignment = BoxContainer.ALIGNMENT_CENTER
	intro_box.add_theme_constant_override("separation", 4)
	b._intro_panel.add_child(intro_box)
	b._intro_kicker = _make_label("", 16, ROSE)
	b._intro_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_box.add_child(b._intro_kicker)
	b._intro_title = _make_label("", 36, INK)
	b._intro_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_box.add_child(b._intro_title)
	b._intro_subtitle = _make_label("", 18, MUTED)
	b._intro_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b._intro_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro_box.add_child(b._intro_subtitle)
	b._intro_skip_button = _make_button("跳过", HONEY)
	b._intro_skip_button.name = "SkipIntro"
	b._intro_skip_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b._intro_skip_button.custom_minimum_size = Vector2(88, 40)
	b._intro_skip_button.pressed.connect(b._skip_intro)
	intro_box.add_child(b._intro_skip_button)


func build_result_overlay() -> void:
	var b = battle
	b._result_overlay = Control.new()
	b._result_overlay.name = "ResultOverlay"
	b._result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	b._result_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._result_overlay.visible = false
	b._ui_layer.add_child(b._result_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.012, 0.03, 0.58)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._result_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._result_overlay.add_child(center)
	b._result_panel = _make_panel("ResultPanel", UIStyle.GLASS_ELEVATED, Color.TRANSPARENT, 18, 16.0, true)
	b._result_panel.custom_minimum_size = Vector2(680.0, 430.0)
	center.add_child(b._result_panel)
	var result_box := VBoxContainer.new()
	result_box.add_theme_constant_override("separation", 6)
	b._result_panel.add_child(result_box)
	b._result_kicker = _make_label("", 16, SKY.darkened(0.3))
	b._result_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(b._result_kicker)
	b._result_title = _make_label("", 34, INK)
	b._result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(b._result_title)
	b._result_subtitle = _make_label("", 17, MUTED)
	b._result_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(b._result_subtitle)
	var divider := HSeparator.new()
	divider.add_theme_color_override("separator", Color(1, 1, 1, 0.08))
	result_box.add_child(divider)
	b._result_body = RichTextLabel.new()
	b._result_body.bbcode_enabled = true
	b._result_body.scroll_active = true
	b._result_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b._result_body.add_theme_color_override("default_color", INK)
	b._result_body.add_theme_font_size_override("normal_font_size", 19)
	b._result_body.add_theme_font_size_override("bold_font_size", 19)
	result_box.add_child(b._result_body)
	b._result_continue = _make_button("继续", HONEY)
	b._result_continue.custom_minimum_size = Vector2(0.0, _px(48.0, 48.0))
	b._result_continue.pressed.connect(b._dismiss_result)
	result_box.add_child(b._result_continue)


func layout_ui() -> void:
	var b = battle
	if b._stage == null:
		return
	var view_size: Vector2 = b.size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	var scale: float = b._ui_scale if b._compact else 1.0
	var design_size: Vector2 = view_size / scale
	var margin := 8.0 if b._compact else 18.0
	b._stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b._flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if b._compact:
		b._encounter_panel.configure(Color(UIStyle.BG, 0.78), Color.TRANSPARENT, roundi(14.0 * scale), 5.0 * scale, true)
		b._turn_panel.configure(Color.TRANSPARENT, Color.TRANSPARENT, roundi(14.0 * scale), 1.0 * scale, false)
		b._log_panel.configure(Color(UIStyle.BG, 0.36), Color.TRANSPARENT, roundi(16.0 * scale), 6.0 * scale, false)
		b._command_panel.configure(Color(UIStyle.BG, 0.78), Color.TRANSPARENT, roundi(16.0 * scale), 5.0 * scale, true)
	else:
		b._encounter_panel.configure(Color(UIStyle.BG, 0.78), Color.TRANSPARENT, 14, 7.0, true)
		b._turn_panel.configure(Color.TRANSPARENT, Color.TRANSPARENT, 14, 1.0, false)
		b._log_panel.configure(Color(UIStyle.BG, 0.36), Color.TRANSPARENT, 16, 6.0, false)
		b._command_panel.configure(Color(UIStyle.BG, 0.82), Color.TRANSPARENT, 16, 8.0, true)

	if b._compact:
		b._encounter_panel.position = Vector2(margin, 6.0) * scale
		b._encounter_panel.size = Vector2(240.0, 58.0) * scale
		b._auto_button.position = Vector2(design_size.x - margin - 112.0, 8.0) * scale
		b._auto_button.size = Vector2(112.0, 44.0) * scale
		var turn_x := margin + 248.0
		b._turn_panel.position = Vector2(turn_x, 6.0) * scale
		var turn_width := maxf(250.0, design_size.x - turn_x - margin - 118.0)
		b._turn_panel.size = Vector2(turn_width, 48.0) * scale
		b._turn_title.visible = false
		b._turn_row.add_theme_constant_override("separation", roundi(_px(4.0, 5.0)))
		b._log_panel.position = Vector2(margin, 92.0) * scale
		b._log_panel.size = Vector2(240.0, 84.0) * scale
		layout_command_panel()
	else:
		b._encounter_panel.position = Vector2(margin, 12.0)
		b._encounter_panel.size = Vector2(330.0, 60.0)
		b._auto_button.position = Vector2(view_size.x - margin - 126.0, 14.0)
		b._auto_button.size = Vector2(126.0, 44.0)
		b._turn_panel.position = Vector2(404.0, 12.0)
		b._turn_panel.size = Vector2(maxf(340.0, b._auto_button.position.x - 420.0), 46.0)
		b._turn_title.visible = true
		b._turn_row.add_theme_constant_override("separation", 5)
		b._log_panel.position = Vector2(margin, 92.0)
		b._log_panel.size = Vector2(300.0, 92.0)
		layout_command_panel()

	b._intro_panel.custom_minimum_size = Vector2(minf(760.0, design_size.x - 24.0) * scale, minf(180.0, design_size.y - 24.0) * scale) if b._compact else Vector2(620.0, 170.0)
	b._result_panel.custom_minimum_size = Vector2(minf(792.0, design_size.x - 24.0) * scale, minf(352.0, design_size.y - 24.0) * scale) if b._compact else Vector2(760.0, 470.0)

	apply_responsive_fonts()
	layout_fighters(view_size)
	if not b.turn_order.is_empty():
		refresh_turn_chips()
	for ally in b.allies:
		var view: Control = ally.get("view", null)
		if view != null:
			view.set_compact(b._compact, b._ui_scale)
	for enemy in b.enemies:
		var view: Control = enemy.get("view", null)
		if view != null:
			view.set_compact(b._compact, b._ui_scale)
	if b._waiting_for_command:
		refresh_command_menu()


func apply_responsive_fonts() -> void:
	var b = battle
	if b._encounter_title == null:
		return
	b._encounter_title.add_theme_font_size_override("font_size", _font_size(24, 26))
	b._encounter_subtitle.add_theme_font_size_override("font_size", _font_size(17, 18))
	b._target_name.add_theme_font_size_override("font_size", _font_size(20, 22))
	b._target_health.add_theme_font_size_override("font_size", _font_size(15, 16))
	b._intro_skip_button.custom_minimum_size = Vector2(_px(88, 88), _px(40, 40))
	b._turn_title.add_theme_font_size_override("font_size", 15)
	b._command_title.add_theme_font_size_override("font_size", _font_size(17, 17))
	b._command_notice.add_theme_font_size_override("font_size", _font_size(15, 16))
	b._command_notice.max_lines_visible = 1 if b._compact else 2
	b._log_label.add_theme_font_size_override("normal_font_size", _font_size(16, 16))
	b._log_label.add_theme_font_size_override("italics_font_size", _font_size(16, 16))
	b._log_label.add_theme_font_size_override("bold_font_size", _font_size(16, 16))
	b._intro_kicker.add_theme_font_size_override("font_size", _font_size(18, 16))
	b._intro_title.add_theme_font_size_override("font_size", _font_size(32, 38))
	b._intro_subtitle.add_theme_font_size_override("font_size", _font_size(17, 18))
	b._result_kicker.add_theme_font_size_override("font_size", _font_size(18, 16))
	b._result_title.add_theme_font_size_override("font_size", _font_size(32, 36))
	b._result_subtitle.add_theme_font_size_override("font_size", _font_size(17, 18))
	b._result_body.add_theme_font_size_override("normal_font_size", _font_size(18, 19))
	b._result_body.add_theme_font_size_override("bold_font_size", _font_size(18, 19))
	b._result_continue.add_theme_font_size_override("font_size", _font_size(20, 20))
	for card_data in b._party_cards:
		var name_label: Label = card_data["name"]
		var level_label: Label = card_data["level"]
		var hp_text: Label = card_data["hp_text"]
		var mp_text: Label = card_data["mp_text"]
		var status_label: Label = card_data["status"]
		name_label.add_theme_font_size_override("font_size", _font_size(18, 18))
		level_label.add_theme_font_size_override("font_size", _font_size(15, 15))
		hp_text.add_theme_font_size_override("font_size", _font_size(15, 15))
		mp_text.add_theme_font_size_override("font_size", _font_size(15, 15))
		status_label.add_theme_font_size_override("font_size", _font_size(15, 15))
		var hp_bar: ProgressBar = card_data["hp"]
		var mp_bar: ProgressBar = card_data["mp"]
		var tag_hp: Label = card_data["hp_tag"]
		var tag_mp: Label = card_data["mp_tag"]
		tag_hp.add_theme_font_size_override("font_size", _font_size(15, 15))
		tag_mp.add_theme_font_size_override("font_size", _font_size(15, 15))
		hp_bar.custom_minimum_size.y = 6.0
		mp_bar.custom_minimum_size.y = 6.0
	b._update_auto_button()


func layout_fighters(view_size: Vector2) -> void:
	var b = battle
	if b._compact:
		layout_compact_fighters()
		return
	var enemy_positions: Array[Vector2] = [
		Vector2(55.0, 278.0),
		Vector2(240.0, 238.0),
		Vector2(425.0, 286.0),
	]
	# Every enemy renders at the same size regardless of how many are in the
	# encounter; only the positions stagger to fit 1/2/3 combatants.  Scaling
	# the sprite by enemy count made a lone enemy huge and a trio tiny.
	var enemy_size := Vector2(184.0, 248.0)
	if b.enemies.size() == 2:
		enemy_positions = [Vector2(130.0, 270.0), Vector2(350.0, 236.0)]
	elif b.enemies.size() == 1:
		enemy_positions = [Vector2(300.0, 222.0)]

	var ally_layout := ally_card_layout(b.allies.size(), view_size, false)

	for index in range(b.enemies.size()):
		var view: Control = b.enemies[index].get("view", null)
		if view != null:
			view.position = enemy_positions[mini(index, enemy_positions.size() - 1)]
			view.size = enemy_size
	for index in range(b.allies.size()):
		var view: Control = b.allies[index].get("view", null)
		if view != null and not ally_layout.is_empty():
			var slot: Dictionary = ally_layout[mini(index, ally_layout.size() - 1)]
			view.position = slot["position"]
			view.size = slot["size"]
			view.set_plate_scale(float(slot["plate_scale"]))


func ally_card_layout(count: int, view_size: Vector2, compact: bool) -> Array:
	var b = battle
	if count <= 0:
		return []
	if not compact:
		if count <= 3:
			var positions: Array[Vector2] = [
				Vector2(675.0, 300.0),
				Vector2(860.0, 274.0),
				Vector2(1045.0, 312.0),
			]
			if count == 2:
				positions = [Vector2(760.0, 304.0), Vector2(955.0, 278.0)]
			elif count == 1:
				positions = [Vector2(825.0, 294.0)]
			var slots: Array = []
			for index in range(count):
				slots.append({"position": positions[index], "size": Vector2(205.0, 238.0), "plate_scale": 1.0})
			return slots
		var zone := Rect2(maxf(600.0, view_size.x - 662.0), 168.0, 640.0, 396.0)
		var gap := Vector2(22.0, 20.0)
		var card := Vector2((zone.size.x - gap.x * 2.0) / 3.0, (zone.size.y - gap.y) * 0.5)
		return _grid_slots(count, 3, zone, card, gap, clampf(card.y / 238.0, 0.6, 1.0), 1.0)
	var design := view_size / maxf(0.001, b._ui_scale)
	if count <= 3:
		var compact_positions: Array[Vector2] = [
			Vector2(570.0, 132.0),
			Vector2(650.0, 114.0),
			Vector2(730.0, 132.0),
		]
		if count == 2:
			compact_positions = [Vector2(620.0, 132.0), Vector2(720.0, 114.0)]
		elif count == 1:
			compact_positions = [Vector2(700.0, 118.0)]
		var compact_slots: Array = []
		for index in range(count):
			compact_slots.append({
				"position": compact_positions[index] * b._ui_scale,
				"size": Vector2(102.0, 116.0) * b._ui_scale,
				"plate_scale": 1.0,
			})
		return compact_slots
	var compact_zone := Rect2(design.x * 0.56, design.y * 0.38, design.x * 0.42, design.y * 0.34)
	var compact_gap := Vector2(4.0, 8.0)
	var compact_card := Vector2(
		(compact_zone.size.x - compact_gap.x * 2.0) / 3.0,
		(compact_zone.size.y - compact_gap.y) * 0.5
	)
	return _grid_slots(count, 3, compact_zone, compact_card, compact_gap, 0.55, b._ui_scale)


func _grid_slots(count: int, columns: int, zone: Rect2, card: Vector2, gap: Vector2, plate_scale: float, scale: float) -> Array:
	var slots: Array = []
	var rows := int(ceil(float(count) / float(columns)))
	for row in range(rows):
		var row_count := mini(count - row * columns, columns)
		var row_width := float(row_count) * card.x + float(row_count - 1) * gap.x
		var start_x := zone.position.x + (zone.size.x - row_width) * 0.5
		var row_y := zone.position.y + float(row) * (card.y + gap.y)
		for col in range(row_count):
			slots.append({
				"position": Vector2(start_x + float(col) * (card.x + gap.x), row_y) * scale,
				"size": card * scale,
				"plate_scale": plate_scale,
			})
	return slots


func layout_compact_fighters() -> void:
	var b = battle
	var scale: float = b._ui_scale
	var enemy_positions: Array[Vector2] = [
		Vector2(312.0, 96.0),
		Vector2(414.0, 76.0),
		Vector2(516.0, 96.0),
	]
	# Same fixed enemy size in compact mode too; encounter size only changes
	# where the enemies stand, never how big each one is drawn.
	var enemy_size := Vector2(98.0, 125.0)
	if b.enemies.size() == 2:
		enemy_positions = [Vector2(320.0, 90.0), Vector2(485.0, 64.0)]
	elif b.enemies.size() == 1:
		enemy_positions = [Vector2(340.0, 48.0)]

	var ally_layout := ally_card_layout(b.allies.size(), b.size, true)

	for index in range(b.enemies.size()):
		var view: Control = b.enemies[index].get("view", null)
		if view != null:
			view.position = enemy_positions[mini(index, enemy_positions.size() - 1)] * scale
			view.size = enemy_size * scale
	for index in range(b.allies.size()):
		var view: Control = b.allies[index].get("view", null)
		if view != null and not ally_layout.is_empty():
			var slot: Dictionary = ally_layout[mini(index, ally_layout.size() - 1)]
			view.position = slot["position"]
			view.size = slot["size"]
			view.set_plate_scale(float(slot["plate_scale"]))


func layout_command_panel() -> void:
	var b = battle
	if b._command_panel == null:
		return
	var view_size: Vector2 = b.size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	var scale: float = b._ui_scale if b._compact else 1.0
	var design_size: Vector2 = view_size / scale
	var expanded: bool = b._command_mode in ["skills", "items", "item_target"]
	if expanded:
		var panel_w := minf(700.0, design_size.x - 28.0) if b._compact else minf(760.0, view_size.x - 48.0)
		var panel_h := minf(310.0, design_size.y - 84.0) if b._compact else minf(390.0, view_size.y - 140.0)
		var px_pos: float = ((design_size.x - panel_w) * 0.5) * scale if b._compact else (view_size.x - panel_w) * 0.5
		var py_pos: float = ((design_size.y - panel_h) * 0.54) * scale if b._compact else (view_size.y - panel_h) * 0.56
		b._command_panel.position = Vector2(px_pos, py_pos)
		b._command_panel.size = Vector2(panel_w, panel_h) * (scale if b._compact else 1.0)
		b._command_panel.configure(Color(0.06, 0.05, 0.09, 0.94), Color(UIStyle.GOLD, 0.42), roundi(_px(16.0, 18.0)), _px(12.0, 16.0), true)
	else:
		var bar_w := minf(640.0, design_size.x - 24.0) if b._compact else minf(680.0, view_size.x - 40.0)
		var bar_h := 92.0 if b._compact else 102.0
		var margin_b := 10.0 if b._compact else 16.0
		var px_pos: float = ((design_size.x - bar_w) * 0.5) * scale if b._compact else (view_size.x - bar_w) * 0.5
		var py_pos: float = (design_size.y - margin_b - bar_h) * scale if b._compact else (view_size.y - margin_b - bar_h)
		b._command_panel.position = Vector2(px_pos, py_pos)
		b._command_panel.size = Vector2(bar_w, bar_h) * (scale if b._compact else 1.0)
		b._command_panel.configure(Color(0.06, 0.05, 0.09, 0.86), Color(UIStyle.GOLD, 0.34), roundi(_px(14.0, 16.0)), _px(8.0, 10.0), true)


func refresh_command_menu() -> void:
	var b = battle
	if b._command_box == null:
		return
	layout_command_panel()
	UIStyle.clear_children(b._command_box)
	match b._command_mode:
		"skills":
			build_skill_menu()
		"items":
			build_item_menu()
		"item_target":
			build_item_target_menu()
		"target":
			build_target_menu()
		_:
			build_root_menu()


func build_root_menu() -> void:
	var b = battle
	var actor: Dictionary = b._active_ally()
	var actor_name := str(actor.get("name", "行动"))
	b._command_title.text = "%s · 行动" % actor_name if not actor.is_empty() else "行动"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	b._command_box.add_child(row)
	var disabled: bool = b.auto_battle or not b._waiting_for_command
	var defs := [
		["攻击", "sword", ROSE, b._on_attack_pressed],
		["技能", "scroll", SKY, b._on_skills_pressed],
		["道具", "flask", LEAF, b._on_items_pressed],
		["撤退", "arrow-left", SKY, b._on_flee_pressed],
	]
	for index in range(defs.size()):
		var definition: Array = defs[index]
		var button := make_command_button(str(definition[0]), str(definition[1]), definition[2], disabled)
		var callback: Callable = definition[3]
		button.pressed.connect(callback)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


func make_command_button(text: String, icon_name: String, color: Color, disabled: bool) -> Button:
	var b = battle
	var button := _make_button(text, color)
	button.disabled = disabled
	button.custom_minimum_size = Vector2(0.0, _px(44.0, 48.0))
	button.add_theme_font_size_override("font_size", _font_size(19, 17))
	button.add_theme_constant_override("h_separation", 5 if b._compact else 7)
	UIStyle.apply_button_icon(button, icon_name, 16 if b._compact else 18)
	if b._compact:
		button.add_theme_stylebox_override("normal", _command_button_style(UIStyle.ROW_PRIMARY))
		button.add_theme_stylebox_override("hover", _command_button_style(Color(1, 1, 1, 0.09)))
		button.add_theme_stylebox_override("pressed", _command_button_style(Color(0.874, 0.741, 0.510, 0.18)))
		button.add_theme_stylebox_override("disabled", _command_button_style(Color(1, 1, 1, 0.025)))
	button.pressed.connect(UIStyle.haptic_tap)
	return button


func _command_button_style(fill: Color) -> StyleBoxFlat:
	var style := UIStyle.button_style(fill, Color.TRANSPARENT, 12)
	style.content_margin_left = 8.0
	style.content_margin_top = 5.0
	style.content_margin_right = 8.0
	style.content_margin_bottom = 5.0
	return style


func build_skill_menu() -> void:
	var b = battle
	var actor: Dictionary = b._active_ally()
	b._command_title.text = "%s · 技能" % str(actor.get("name", "同伴"))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	b._command_box.add_child(header)
	var mp_label := _make_label("MP  %d / %d" % [int(actor.get("mp", 0)), int(actor.get("max_mp", 0))], _font_size(17, 16), SKY_LIGHT)
	mp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(mp_label)
	var back := _make_button("返回", HONEY)
	back.custom_minimum_size = Vector2(_px(96.0, 108.0), _px(38.0, 40.0))
	back.add_theme_font_size_override("font_size", _font_size(17, 16))
	UIStyle.apply_button_icon(back, "back", 16)
	back.pressed.connect(b._return_to_root)
	header.add_child(back)
	b._command_box.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	b._command_box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	var skills: Array = b._skills_for(actor)
	if skills.is_empty():
		grid.add_child(_make_label("还没有可用技能。", _font_size(17, 16), MUTED))
		return
	for skill in skills:
		var cost := int(skill.get("mp", 0))
		var can_cast := int(actor.get("mp", 0)) >= cost
		var skill_id := str(skill.get("id", ""))
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		grid.add_child(card)
		var card_row := HBoxContainer.new()
		card_row.add_theme_constant_override("separation", 8)
		card.add_child(card_row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		card_row.add_child(info)
		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 6)
		info.add_child(title_row)
		var name_lbl := _make_label(str(skill.get("name", "技能")), _font_size(17, 16), INK if can_cast else MUTED)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_row.add_child(name_lbl)
		title_row.add_child(_make_label("MP %d" % cost, _font_size(15, 14), SKY_LIGHT if can_cast else ROSE_DARK))
		var desc := _make_label(str(skill.get("description", "")), _font_size(14, 13), MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)
		var cast_btn := _make_button("施放", SKY)
		cast_btn.disabled = not can_cast
		cast_btn.custom_minimum_size = Vector2(_px(72.0, 82.0), _px(40.0, 42.0))
		cast_btn.add_theme_font_size_override("font_size", _font_size(16, 15))
		cast_btn.pressed.connect(b._choose_skill.bind(skill_id))
		cast_btn.pressed.connect(UIStyle.haptic_tap)
		card_row.add_child(cast_btn)


func build_item_menu() -> void:
	var b = battle
	b._command_title.text = "道具"
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	b._command_box.add_child(header)
	var gold_label := _make_label("金币  %d G" % GameState.gold, _font_size(17, 16), HONEY)
	gold_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(gold_label)
	var back := _make_button("返回", HONEY)
	back.custom_minimum_size = Vector2(_px(96.0, 108.0), _px(38.0, 40.0))
	back.add_theme_font_size_override("font_size", _font_size(17, 16))
	UIStyle.apply_button_icon(back, "back", 16)
	back.pressed.connect(b._return_to_root)
	header.add_child(back)
	b._command_box.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	b._command_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	var any := false
	for item_id_variant in GameState.inventory.keys():
		var item_id := str(item_id_variant)
		var count := GameState.item_count(item_id)
		if count <= 0:
			continue
		var item: Dictionary = DataDB.items.get(item_id, {})
		if item.is_empty() or not item.has("use") or str(item.get("category", "")) != "consumable":
			continue
		any = true
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		list.add_child(row_panel)
		var item_row := HBoxContainer.new()
		item_row.add_theme_constant_override("separation", 10)
		row_panel.add_child(item_row)
		var item_icon := UIStyle.make_item_icon(item_id, 28, LEAF_LIGHT)
		item_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item_row.add_child(item_icon)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		item_row.add_child(info)
		info.add_child(_make_label("%s  ×%d" % [str(item.get("name", item_id)), count], _font_size(17, 16), INK))
		var desc := _make_label(str(item.get("description", "")), _font_size(14, 13), MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)
		var use_btn := _make_button("使用", LEAF)
		use_btn.custom_minimum_size = Vector2(_px(78.0, 88.0), _px(40.0, 42.0))
		use_btn.add_theme_font_size_override("font_size", _font_size(16, 15))
		use_btn.pressed.connect(b._choose_item.bind(item_id))
		use_btn.pressed.connect(UIStyle.haptic_tap)
		item_row.add_child(use_btn)
	if not any:
		list.add_child(_make_label("没有可用道具。", _font_size(17, 16), MUTED))


func build_item_target_menu() -> void:
	var b = battle
	var item_id := str(b._pending_action.get("item_id", ""))
	var item: Dictionary = DataDB.items.get(item_id, {})
	b._command_title.text = "道具  ›  使用 %s" % str(item.get("name", item_id))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	b._command_box.add_child(header)
	var desc_lbl := _make_label(str(item.get("description", "")), _font_size(15, 14), MUTED)
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(desc_lbl)
	var back := _make_button("返回", HONEY)
	back.custom_minimum_size = Vector2(_px(96.0, 108.0), _px(38.0, 40.0))
	back.add_theme_font_size_override("font_size", _font_size(17, 16))
	UIStyle.apply_button_icon(back, "back", 16)
	back.pressed.connect(func() -> void:
		b._pending_action.clear()
		b._command_mode = "items"
		refresh_command_menu()
	)
	header.add_child(back)
	b._command_box.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	b._command_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	for ally in b.allies:
		var uid := str(ally.get("uid", ""))
		var can_target: bool = b._target_candidates.has(uid)
		var hero_id := str(ally.get("id", ""))
		var hp := int(ally.get("hp", 0))
		var max_hp := maxi(1, int(ally.get("max_hp", 1)))
		var mp := int(ally.get("mp", 0))
		var max_mp := maxi(1, int(ally.get("max_mp", 1)))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		list.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var portrait_path := "res://assets/characters/%s/portrait.png" % hero_id
		if ResourceLoader.exists(portrait_path):
			var tex := TextureRect.new()
			tex.texture = load(portrait_path)
			tex.custom_minimum_size = Vector2(46, 46)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			row.add_child(tex)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 3)
		row.add_child(info)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		info.add_child(top)
		top.add_child(_make_label("%s  Lv.%d" % [str(ally.get("name", hero_id)), int(ally.get("level", 1))], _font_size(17, 16), INK if can_target else MUTED))
		if hp <= 0:
			top.add_child(_make_label("倒下", _font_size(14, 13), ROSE_DARK))
		info.add_child(_make_label("HP %d/%d    MP %d/%d" % [hp, max_hp, mp, max_mp], _font_size(14, 13), MUTED))
		var apply_btn := _make_button("使用", LEAF)
		apply_btn.disabled = not can_target
		apply_btn.custom_minimum_size = Vector2(_px(78.0, 88.0), _px(40.0, 42.0))
		apply_btn.add_theme_font_size_override("font_size", _font_size(16, 15))
		apply_btn.pressed.connect(func() -> void:
			b._submit_command({"type": "item", "item_id": item_id, "target_uid": uid})
		)
		apply_btn.pressed.connect(UIStyle.haptic_tap)
		row.add_child(apply_btn)


func build_target_menu() -> void:
	var b = battle
	var target_name := "目标"
	if not b._target_candidates.is_empty():
		var target: Dictionary = b._unit_by_uid(b._target_candidates[clampi(b._target_index, 0, b._target_candidates.size() - 1)])
		target_name = "%s  Lv.%d" % [str(target.get("name", "目标")), int(target.get("level", 1))]
	b._command_title.text = "选择目标"
	var target_label := _make_label(target_name, _font_size(19, 17), ROSE_DARK)
	target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	target_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b._command_box.add_child(target_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	b._command_box.add_child(row)
	var previous := make_command_button("" if b._compact else "上一个", "back", HONEY, false)
	var next := make_command_button("" if b._compact else "下一个", "arrow", HONEY, false)
	var confirm := make_command_button("确认", "sword", LEAF, false)
	var cancel := make_command_button("取消", "close", SKY, false)
	previous.pressed.connect(b._cycle_target.bind(-1))
	next.pressed.connect(b._cycle_target.bind(1))
	confirm.pressed.connect(b._confirm_selected_target)
	cancel.pressed.connect(b._return_to_root)
	for button in [previous, next, confirm, cancel]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


# ---------------------------------------------------------------------------
# 回合顺序 chip：对象池复用（只更新文本/配色/头像，头像 uid 未变则不重新 load）
# ---------------------------------------------------------------------------

func refresh_turn_chips() -> void:
	var b = battle
	if b._turn_row == null:
		return
	var row: HBoxContainer = b._turn_row
	if b.turn_order.is_empty():
		_detach_all_turn_chips()
		_ensure_turn_waiting_label()
		_turn_waiting_label.add_theme_font_size_override("font_size", _font_size(15, 15))
		_turn_waiting_label.add_theme_color_override("font_color", MUTED)
		if _turn_waiting_label.get_parent() != row:
			row.add_child(_turn_waiting_label)
		return
	if _turn_waiting_label != null and _turn_waiting_label.get_parent() == row:
		row.remove_child(_turn_waiting_label)
	var shown_count := mini(b.turn_order.size(), 6)
	var chip_width := _px(84.0, 94.0)
	if b._compact:
		var available := maxf(_px(52.0, 64.0), b._turn_panel.size.x - _px(10.0, 16.0))
		var gap := _px(4.0, 5.0)
		var fitted := floorf((available - gap * float(maxi(0, shown_count - 1))) / float(maxi(1, shown_count)))
		chip_width = clampf(fitted, _px(54.0, 64.0), _px(82.0, 94.0))
	var used := 0
	for index in range(shown_count):
		var uid := str(b.turn_order[index])
		var unit: Dictionary = b._unit_by_uid(uid)
		if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
			continue
		var slot := _acquire_turn_chip(used)
		_configure_turn_chip(slot, unit, uid == b.active_uid, chip_width)
		var chip: Control = slot["chip"]
		if chip.get_parent() != row:
			row.add_child(chip)
		row.move_child(chip, used)
		used += 1
	for i in range(used, _turn_chip_pool.size()):
		var extra: Control = _turn_chip_pool[i]["chip"]
		if extra.get_parent() == row:
			row.remove_child(extra)


func _acquire_turn_chip(index: int) -> Dictionary:
	while _turn_chip_pool.size() <= index:
		_turn_chip_pool.append(_create_turn_chip())
	return _turn_chip_pool[index]


func _create_turn_chip() -> Dictionary:
	var chip := BattlePanelScript.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var content := HBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 4)
	chip.add_child(content)
	var portrait := TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.visible = false
	content.add_child(portrait)
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(label)
	return {"chip": chip, "content": content, "portrait": portrait, "label": label, "portrait_uid": "", "active": null}


func _configure_turn_chip(slot: Dictionary, unit: Dictionary, active: bool, chip_width: float) -> void:
	var b = battle
	var chip: Control = slot["chip"]
	var content: HBoxContainer = slot["content"]
	var portrait: TextureRect = slot["portrait"]
	var label: Label = slot["label"]
	var uid := str(unit.get("uid", ""))
	chip.custom_minimum_size = Vector2(chip_width, _px(32.0, 34.0))
	content.add_theme_constant_override("separation", 4)
	if slot["active"] != active:
		chip.configure(
			Color(0.874, 0.741, 0.510, 0.15) if active else Color(0, 0, 0, 0.32),
			Color.TRANSPARENT,
			roundi(_px(12.0, 12.0)),
			_px(3.0, 4.0),
			false
		)
		slot["active"] = active
	var portrait_path := ""
	if str(unit.get("kind", "")) == "ally":
		portrait_path = "res://assets/characters/%s/portrait.png" % str(unit.get("id", ""))
	else:
		portrait_path = DataDB.enemy_art(str(unit.get("id", "")))
	if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
		if str(slot["portrait_uid"]) != uid:
			portrait.texture = load(portrait_path)
			slot["portrait_uid"] = uid
		portrait.custom_minimum_size = Vector2(_px(22.0, 24.0), _px(22.0, 24.0))
		portrait.visible = true
	else:
		slot["portrait_uid"] = ""
		portrait.visible = false
	var chip_text := turn_chip_name(str(unit.get("name", "?")), 3 if b._compact else 6)
	label.text = chip_text
	label.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT if active else INK)
	label.add_theme_font_size_override("font_size", _physical_font_size(14, 14))
	label.custom_minimum_size = Vector2(_px(30.0, 56.0), 0.0)


func _detach_all_turn_chips() -> void:
	var row: HBoxContainer = battle._turn_row
	if row == null:
		return
	for slot in _turn_chip_pool:
		var chip: Control = slot["chip"]
		if chip.get_parent() == row:
			row.remove_child(chip)


func _ensure_turn_waiting_label() -> void:
	if _turn_waiting_label != null:
		return
	_turn_waiting_label = Label.new()
	_turn_waiting_label.name = "TurnWaiting"
	_turn_waiting_label.text = "等待战斗开始…"


func turn_chip_name(value: String, limit: int) -> String:
	var clean := value.strip_edges()
	if clean.length() <= limit:
		return clean
	return clean.substr(0, limit)


# ---------------------------------------------------------------------------
# 队伍卡：StyleBoxFlat 按有限状态缓存复用，仅在状态变化时应用
# ---------------------------------------------------------------------------

func update_card_styles() -> void:
	var b = battle
	var radius := roundi(_px(12.0, 12.0))
	var padding := _px(4.0, 5.0)
	for card_data in b._party_cards:
		var panel: PanelContainer = card_data["panel"]
		var uid := str(card_data.get("uid", ""))
		var ally: Dictionary = b._unit_by_uid(uid)
		var fill := Color(0, 0, 0, 0)
		var state := "normal"
		if not ally.is_empty() and int(ally.get("hp", 0)) <= 0:
			fill = Color(0, 0, 0, 0.18)
			state = "down"
		if uid == b.active_uid:
			fill = Color(0.874, 0.741, 0.510, 0.10)
			state = "active"
		if b._command_mode == "target" and b._target_candidates.has(uid):
			fill = Color(0.71, 0.28, 0.35, 0.12)
			state = "target"
			if b._target_candidates[clampi(b._target_index, 0, b._target_candidates.size() - 1)] == uid:
				fill = Color(0.874, 0.741, 0.510, 0.18)
				state = "target_selected"
		var cache_key := "%s|%d|%.3f" % [state, radius, padding]
		if str(card_data.get("_style_key", "")) == cache_key:
			continue
		var style: StyleBoxFlat = _card_style_cache.get(cache_key)
		if style == null:
			style = _build_card_style(fill, radius, padding)
			_card_style_cache[cache_key] = style
		panel.add_theme_stylebox_override("panel", style)
		card_data["_style_key"] = cache_key


func _build_card_style(fill: Color, radius: int, padding: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_border_width_all(0)
	if fill.a > 0.01:
		style.border_width_top = 1
		style.border_color = Color(1, 1, 1, 0.065)
		style.border_blend = true
	style.set_corner_radius_all(clampi(radius, 12, 18))
	style.corner_detail = 8
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style


func refresh_party_card(card_data: Dictionary, ally: Dictionary) -> void:
	var b = battle
	var name_label: Label = card_data["name"]
	var level_label: Label = card_data["level"]
	var hp_bar: ProgressBar = card_data["hp"]
	var hp_text: Label = card_data["hp_text"]
	var mp_bar: ProgressBar = card_data["mp"]
	var mp_text: Label = card_data["mp_text"]
	var status_label: Label = card_data["status"]
	var hp := int(ally.get("hp", 0))
	var max_hp := maxi(1, int(ally.get("max_hp", 1)))
	var mp := int(ally.get("mp", 0))
	var max_mp := maxi(0, int(ally.get("max_mp", 0)))
	name_label.text = str(ally.get("name", "同伴"))
	hp_bar.max_value = float(max_hp)
	hp_bar.value = float(clampi(hp, 0, max_hp))
	hp_text.text = "%d/%d" % [hp, max_hp]
	mp_bar.max_value = float(maxi(1, max_mp))
	mp_bar.value = float(clampi(mp, 0, maxi(1, max_mp)))
	mp_text.text = "%d/%d" % [mp, max_mp]
	var status_text := BattleRules.status_text(ally)
	if str(ally.get("uid", "")) == b.active_uid and hp > 0 and not b._compact:
		status_text = "行动中" if status_text.is_empty() else status_text + " · 行动中"
	if hp <= 0:
		status_text = "倒下" if status_text.is_empty() else status_text + " · 倒下"
	name_label.tooltip_text = status_text
	if b._compact:
		var compact_suffix := ""
		if hp <= 0:
			compact_suffix = " 倒下"
		elif not status_text.is_empty():
			var first_status := str(status_text.split(" · ")[0])
			compact_suffix = " · " + first_status
		level_label.text = "Lv.%d%s" % [int(ally.get("level", 1)), compact_suffix]
		status_label.visible = false
	else:
		level_label.text = "Lv.%d" % int(ally.get("level", 1))
		status_label.text = status_text
		status_label.visible = not status_text.is_empty()
