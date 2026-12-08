extends Control

signal closed

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const SLOTS := ["weapon", "armor", "relic"]
const SLOT_NAMES := {
	"weapon": "武器",
	"armor": "防具",
	"relic": "饰品",
}
const STAT_NAMES := {
	"hp": "生命",
	"mp": "魔力",
	"atk": "攻击",
	"def": "防御",
	"mag": "魔法",
	"spd": "速度",
	"luck": "幸运",
}

var _selected_id := ""
var _hero_list: VBoxContainer
var _detail_content: VBoxContainer
var _location_label: Label
var _gold_label: Label
var _feedback: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_menu() -> void:
	visible = true
	_feedback.text = ""
	if _selected_id.is_empty() or not GameState.party.has(_selected_id):
		var heroes: Array = GameState.party_heroes()
		_selected_id = str(heroes[0]) if not heroes.is_empty() else ""
	_refresh()
	move_to_front()


func close_menu() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _build_interface() -> void:
	add_child(UIStyle.make_scrim(0.62))
	var compact := UILayout.is_compact(self)
	var design := UILayout.design_size(self)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(
		minf(1120.0, design.x - 24.0) if compact else minf(1120.0, design.x - 48.0),
		minf(620.0, design.y - 24.0) if compact else minf(672.0, design.y - 48.0)
	)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	center.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	panel.add_child(content)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	content.add_child(header)
	var title := UIStyle.make_heading("队伍", 32, UIStyle.TEXT)
	header.add_child(title)
	_location_label = UIStyle.make_label("", 16, UIStyle.TEXT_MUTED)
	_location_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_location_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_location_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_location_label)
	var gold_row := HBoxContainer.new()
	gold_row.add_theme_constant_override("separation", 5)
	header.add_child(gold_row)
	gold_row.add_child(UIStyle.make_icon("coins", 20, UIStyle.GOLD))
	_gold_label = UIStyle.make_label("0 G", 18, UIStyle.GOLD)
	gold_row.add_child(_gold_label)

	var rule := HSeparator.new()
	content.add_child(rule)

	_feedback = UIStyle.make_label("", 16, UIStyle.SAGE)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.visible = false
	content.add_child(_feedback)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	content.add_child(body)

	var roster_panel := PanelContainer.new()
	roster_panel.custom_minimum_size = Vector2(214 if compact else 248, 0)
	roster_panel.add_theme_stylebox_override("panel", UIStyle.row_style(
		false,
		UIStyle.ROW_SOFT,
		16
	))
	body.add_child(roster_panel)
	var roster_content := VBoxContainer.new()
	roster_panel.add_child(roster_content)
	roster_content.add_child(UIStyle.make_label("成员", 16, UIStyle.TEXT_MUTED))
	var roster_scroll := ScrollContainer.new()
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.clip_contents = true
	UIStyle.apply_scroll_theme(roster_scroll)
	roster_content.add_child(roster_scroll)
	_hero_list = VBoxContainer.new()
	_hero_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_list.add_theme_constant_override("separation", 6)
	roster_scroll.add_child(_hero_list)

	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_panel.add_theme_stylebox_override("panel", UIStyle.row_style(
		false,
		UIStyle.ROW_SOFT,
		16
	))
	body.add_child(detail_panel)
	var detail_wrap := Control.new()
	detail_panel.add_child(detail_wrap)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_scroll.clip_contents = true
	UIStyle.apply_scroll_theme(detail_scroll)
	detail_wrap.add_child(detail_scroll)
	detail_wrap.add_child(UIStyle.make_scroll_fade())
	_detail_content = VBoxContainer.new()
	_detail_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_content.add_theme_constant_override("separation", 7)
	detail_scroll.add_child(_detail_content)

	var footer_rule := HSeparator.new()
	content.add_child(footer_rule)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	content.add_child(footer)
	var footer_hint := UIStyle.make_label(
		"上下滑动 · 点按关闭" if compact else "上下滚动 · ESC 关闭",
		16,
		UIStyle.TEXT_MUTED
	)
	footer_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer.add_child(footer_hint)
	var close_button := Button.new()
	close_button.text = "关闭"
	close_button.custom_minimum_size = Vector2(110 if compact else 126, 44)
	close_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UIStyle.apply_button_icon(close_button, "close", 18)
	close_button.pressed.connect(close_menu)
	footer.add_child(close_button)


func _refresh() -> void:
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	if _location_label != null:
		var room: Dictionary = DataDB.room(GameState.current_room)
		var area_id := str(room.get("area", ""))
		var area_name := str(DataDB.areas.get(area_id, {}).get("name", area_id))
		var room_name := str(room.get("name", GameState.current_room))
		var danger_str := UIStyle.danger_text(float(room.get("danger", 0.0)), bool(room.get("safe", false)))
		_location_label.text = "第 %d 章 · %s / %s · %s · 已探索 %d/%d" % [
			maxi(GameState.chapter, 1),
			area_name,
			room_name,
			danger_str,
			GameState.visited.size(),
			DataDB.rooms.size(),
		]
	_feedback.visible = not _feedback.text.is_empty()
	_refresh_roster()
	_refresh_detail()


func _refresh_roster() -> void:
	UIStyle.clear_children(_hero_list)
	var heroes: Array = GameState.party_heroes()
	var compact := UILayout.is_compact(self)
	if heroes.is_empty():
		_hero_list.add_child(UIStyle.make_label("尚无可用成员", 16, UIStyle.TEXT_MUTED))
		return
	for raw_id in heroes:
		var hero_id := str(raw_id)
		var hero_state: Dictionary = GameState.party.get(hero_id, {})
		var character: Dictionary = DataDB.characters.get(hero_id, {})
		var button := Button.new()
		if compact:
			button.text = "%s  Lv.%d" % [
				str(character.get("name", hero_id)),
				int(hero_state.get("level", 1)),
			]
			button.custom_minimum_size = Vector2(0, 44)
		else:
			button.text = "%s\nLv.%d  %s" % [
				str(character.get("name", hero_id)),
				int(hero_state.get("level", 1)),
				str(character.get("role", "")),
			]
			button.custom_minimum_size = Vector2(0, 50)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 22)
		button.add_theme_stylebox_override("normal", UIStyle.button_style(
			UIStyle.ROW_SOFT,
			Color.TRANSPARENT,
			14
		))
		button.add_theme_stylebox_override("hover", UIStyle.button_style(
			Color(1, 1, 1, 0.08),
			Color.TRANSPARENT,
			14
		))
		if hero_id == _selected_id:
			button.add_theme_stylebox_override("normal", UIStyle.button_style(
				UIStyle.ROW_SELECTED,
				Color.TRANSPARENT,
				14
			))
			button.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
		button.pressed.connect(_select_character.bind(hero_id))
		_hero_list.add_child(button)


func _refresh_detail() -> void:
	UIStyle.clear_children(_detail_content)
	if _selected_id.is_empty() or not GameState.party.has(_selected_id):
		_detail_content.add_child(UIStyle.make_label("选择一名成员查看详情。", 17, UIStyle.TEXT_MUTED))
		return
	var hero_state: Dictionary = GameState.party.get(_selected_id, {})
	var character: Dictionary = DataDB.characters.get(_selected_id, {})
	var stats: Dictionary = GameState.effective_hero_stats(_selected_id)
	var name_value := str(character.get("name", _selected_id))
	var role_value := str(character.get("role", ""))
	var level := int(hero_state.get("level", 1))

	var title_row := HBoxContainer.new()
	_detail_content.add_child(title_row)
	var hero_title := UIStyle.make_heading("%s  ·  %s" % [name_value, role_value], 24, UIStyle.TEXT)
	hero_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(hero_title)
	title_row.add_child(UIStyle.make_label("Lv.%d" % level, 18, UIStyle.GOLD))

	var stat_panel := PanelContainer.new()
	stat_panel.add_theme_stylebox_override("panel", UIStyle.row_style(
		false,
		UIStyle.ROW_SOFT,
		14
	))
	_detail_content.add_child(stat_panel)
	var stat_content := VBoxContainer.new()
	stat_panel.add_child(stat_content)
	var hp := int(hero_state.get("hp", 0))
	var mp := int(hero_state.get("mp", 0))
	var max_hp := int(stats.get("hp", 1))
	var max_mp := int(stats.get("mp", 1))
	var vitals := HBoxContainer.new()
	stat_content.add_child(vitals)
	vitals.add_child(UIStyle.make_label("HP  %d / %d" % [hp, max_hp], 17, UIStyle.BLOOD_SOFT))
	vitals.add_child(UIStyle.make_label("MP  %d / %d" % [mp, max_mp], 17, UIStyle.STEEL))
	var xp := int(hero_state.get("xp", 0))
	var next_xp := GameState.xp_for_next_level(level)
	var xp_text := "经验  满级" if level >= GameState.MAX_LEVEL else "经验  %d / %d" % [xp, next_xp]
	var xp_label := UIStyle.make_label(xp_text, 16, UIStyle.TEXT_MUTED)
	xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	xp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vitals.add_child(xp_label)
	var stat_grid := GridContainer.new()
	stat_grid.columns = 4
	stat_content.add_child(stat_grid)
	for key in ["atk", "def", "mag", "spd", "luck"]:
		var stat_label := UIStyle.make_label(
			"%s  %d" % [str(STAT_NAMES.get(key, key)), int(stats.get(key, 0))],
			16,
			UIStyle.TEXT
		)
		stat_grid.add_child(stat_label)

	var equipment: Dictionary = hero_state.get("equipment", {})
	for slot in SLOTS:
		_add_equipment_section(slot, equipment)

	var inventory_panel := PanelContainer.new()
	inventory_panel.add_theme_stylebox_override("panel", UIStyle.row_style(
		false,
		UIStyle.ROW_SOFT,
		14
	))
	_detail_content.add_child(inventory_panel)
	var inventory_content := VBoxContainer.new()
	inventory_panel.add_child(inventory_content)
	inventory_content.add_child(UIStyle.make_label("持有物品", 17, UIStyle.SAGE))
	var inventory_grid := GridContainer.new()
	inventory_grid.columns = 3
	inventory_content.add_child(inventory_grid)
	var item_count := 0
	for raw_item_id in DataDB.items.keys():
		var item_id := str(raw_item_id)
		var count := int(GameState.inventory.get(item_id, 0))
		if count <= 0:
			continue
		var item_def: Dictionary = DataDB.items.get(item_id, {})
		var item_label := UIStyle.make_label(
			"%s ×%d" % [str(item_def.get("name", item_id)), count],
			16,
			UIStyle.TEXT
		)
		item_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		item_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var item_line := HBoxContainer.new()
		item_line.add_theme_constant_override("separation", 6)
		item_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_line.add_child(UIStyle.make_item_icon(item_id, 24, UIStyle.TEXT))
		item_line.add_child(item_label)
		inventory_grid.add_child(item_line)
		item_count += 1
	if item_count == 0:
		inventory_grid.add_child(UIStyle.make_label("无", 16, UIStyle.TEXT_MUTED))

	var bag_grid := GridContainer.new()
	bag_grid.columns = 3
	inventory_content.add_child(bag_grid)
	var bag_count := 0
	for raw_equipment_id in GameState.equipment_bag.keys():
		var equipment_id := str(raw_equipment_id)
		var count := int(GameState.equipment_bag.get(equipment_id, 0))
		if count <= 0:
			continue
		var equipment_def: Dictionary = DataDB.equipment.get(equipment_id, {})
		var equipment_label := UIStyle.make_label(
			"%s ×%d" % [str(equipment_def.get("name", equipment_id)), count],
			16,
			UIStyle.TEXT_MUTED
		)
		equipment_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		equipment_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var equipment_line := HBoxContainer.new()
		equipment_line.add_theme_constant_override("separation", 6)
		equipment_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		equipment_line.add_child(UIStyle.make_item_icon(equipment_id, 24, UIStyle.TEXT_MUTED))
		equipment_line.add_child(equipment_label)
		bag_grid.add_child(equipment_line)
		bag_count += 1
	if bag_count == 0:
		bag_grid.add_child(UIStyle.make_label("装备背包为空", 16, UIStyle.TEXT_MUTED))
	var scroll_safe := Control.new()
	scroll_safe.custom_minimum_size = Vector2(
		0.0,
		0.0 if UILayout.is_compact(self) else 10.0
	)
	_detail_content.add_child(scroll_safe)


func _add_equipment_section(slot: String, equipment: Dictionary) -> void:
	var section := PanelContainer.new()
	section.add_theme_stylebox_override("panel", UIStyle.row_style(
		false,
		UIStyle.ROW_SOFT,
		14
	))
	_detail_content.add_child(section)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 3)
	section.add_child(content)

	var current_id := str(equipment.get(slot, ""))
	var current_def: Dictionary = DataDB.equipment.get(current_id, {})
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	content.add_child(header)
	var slot_label := UIStyle.make_label(str(SLOT_NAMES.get(slot, slot)), 17, UIStyle.GOLD)
	slot_label.custom_minimum_size = Vector2(58, 0)
	header.add_child(slot_label)
	header.add_child(UIStyle.make_item_icon(current_id, 24, UIStyle.TEXT_MUTED))
	var current_label := UIStyle.make_label(
		"当前：%s" % str(current_def.get("name", "无")),
		16,
		UIStyle.TEXT
	)
	current_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	current_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	current_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	current_label.tooltip_text = current_label.text
	header.add_child(current_label)

	var available_ids: Array[String] = []
	for raw_equipment_id in DataDB.equipment.keys():
		var equipment_id := str(raw_equipment_id)
		var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
		if str(piece.get("slot", "")) != slot:
			continue
		if equipment_id == current_id:
			continue
		if int(GameState.equipment_bag.get(equipment_id, 0)) <= 0:
			continue
		available_ids.append(equipment_id)
	if available_ids.is_empty():
		header.add_child(UIStyle.make_label("无替换", 16, UIStyle.TEXT_MUTED))
		return
	var alternatives := GridContainer.new()
	alternatives.columns = 2
	alternatives.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(alternatives)
	for equipment_id in available_ids:
		var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
		var alternative_row := HBoxContainer.new()
		alternative_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		alternative_row.add_theme_constant_override("separation", 5)
		alternatives.add_child(alternative_row)
		alternative_row.add_child(UIStyle.make_item_icon(equipment_id, 22, UIStyle.TEXT_MUTED))
		var button := Button.new()
		button.text = "%s  %s" % [
			str(piece.get("name", equipment_id)),
			_bonus_text(piece.get("bonus", {})),
		]
		button.tooltip_text = button.text
		button.custom_minimum_size = Vector2(0, 44)
		button.add_theme_font_size_override("font_size", 22)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_stylebox_override("normal", UIStyle.button_style(
			UIStyle.ROW_PRIMARY,
			Color.TRANSPARENT,
			14
		))
		button.add_theme_stylebox_override("hover", UIStyle.button_style(
			Color(1, 1, 1, 0.09),
			Color.TRANSPARENT,
			14
		))
		button.pressed.connect(_equip.bind(equipment_id))
		alternative_row.add_child(button)


func _bonus_text(bonus_value: Variant) -> String:
	if not bonus_value is Dictionary:
		return ""
	var bonus: Dictionary = bonus_value
	var parts: Array[String] = []
	for key in ["hp", "mp", "atk", "def", "mag", "spd", "luck"]:
		if bonus.has(key):
			parts.append("%s+%d" % [str(STAT_NAMES.get(key, key)), int(bonus[key])])
	return " ".join(parts)


func _select_character(hero_id: String) -> void:
	_selected_id = hero_id
	_feedback.text = ""
	_refresh()


func _equip(equipment_id: String) -> void:
	if _selected_id.is_empty():
		return
	var result: Dictionary = GameState.equip_item(_selected_id, equipment_id)
	_feedback.text = str(result.get("message", ""))
	_feedback.add_theme_color_override(
		"font_color",
		UIStyle.SAGE if bool(result.get("ok", false)) else UIStyle.BLOOD_SOFT
	)
	_refresh()
