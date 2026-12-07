extends Control

signal closed

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const SLOTS := ["weapon", "armor", "relic"]
const SLOT_NAMES := {
	"weapon": "武器",
	"armor": "防具",
	"relic": "圣遗物",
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
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.30, 0.20, 0.09, 0.34)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var outer_margin := MarginContainer.new()
	outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_theme_constant_override("margin_left", 18)
	outer_margin.add_theme_constant_override("margin_top", 14)
	outer_margin.add_theme_constant_override("margin_right", 18)
	outer_margin.add_theme_constant_override("margin_bottom", 14)
	add_child(outer_margin)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(1.0, 0.975, 0.89, 0.985),
		UIStyle.HONEY,
		18,
		true
	))
	outer_margin.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	panel.add_child(content)

	var header := HBoxContainer.new()
	content.add_child(header)
	var title := UIStyle.make_label("队伍与装备", 28, UIStyle.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var accent := UIStyle.make_label("✦  BRIGHT PARTY LEDGER  ✦", 14, UIStyle.SKY)
	header.add_child(accent)
	_gold_label = UIStyle.make_label("◆  0 G", 18, UIStyle.HONEY_DARK)
	header.add_child(_gold_label)
	var close_button := Button.new()
	close_button.text = "关闭  ESC"
	close_button.custom_minimum_size = Vector2(118, 44)
	close_button.pressed.connect(close_menu)
	header.add_child(close_button)

	var rule := HSeparator.new()
	content.add_child(rule)

	_feedback = UIStyle.make_label("", 16, UIStyle.LEAF)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_feedback)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	content.add_child(body)

	var roster_panel := PanelContainer.new()
	roster_panel.custom_minimum_size = Vector2(248, 0)
	roster_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color("fff1ce"),
		UIStyle.HONEY_LIGHT,
		13,
		false
	))
	body.add_child(roster_panel)
	var roster_content := VBoxContainer.new()
	roster_panel.add_child(roster_content)
	roster_content.add_child(UIStyle.make_label("队伍成员", 17, UIStyle.HONEY_DARK))
	var roster_scroll := ScrollContainer.new()
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_content.add_child(roster_scroll)
	_hero_list = VBoxContainer.new()
	_hero_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_list.add_theme_constant_override("separation", 6)
	roster_scroll.add_child(_hero_list)

	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color("fff8e7"),
		UIStyle.SKY,
		13,
		false
	))
	body.add_child(detail_panel)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_panel.add_child(detail_scroll)
	_detail_content = VBoxContainer.new()
	_detail_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_content.add_theme_constant_override("separation", 7)
	detail_scroll.add_child(_detail_content)


func _refresh() -> void:
	_gold_label.text = "◆  %d G" % maxi(GameState.gold, 0)
	_refresh_roster()
	_refresh_detail()


func _refresh_roster() -> void:
	UIStyle.clear_children(_hero_list)
	var heroes: Array = GameState.party_heroes()
	if heroes.is_empty():
		_hero_list.add_child(UIStyle.make_label("尚无可用成员", 16, UIStyle.INK_SOFT))
		return
	for raw_id in heroes:
		var hero_id := str(raw_id)
		var hero_state: Dictionary = GameState.party.get(hero_id, {})
		var character: Dictionary = DataDB.characters.get(hero_id, {})
		var active_mark := "✦ " if GameState.active_party.has(hero_id) else ""
		var button := Button.new()
		button.text = "%s%s\nLv.%d  %s" % [
			active_mark,
			str(character.get("name", hero_id)),
			int(hero_state.get("level", 1)),
			str(character.get("role", "")),
		]
		button.custom_minimum_size = Vector2(0, 50)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 22)
		if hero_id == _selected_id:
			button.add_theme_stylebox_override("normal", UIStyle.button_style(
				Color("f5d77f"),
				UIStyle.HONEY_DARK,
				11
			))
		button.pressed.connect(_select_character.bind(hero_id))
		_hero_list.add_child(button)


func _refresh_detail() -> void:
	UIStyle.clear_children(_detail_content)
	if _selected_id.is_empty() or not GameState.party.has(_selected_id):
		_detail_content.add_child(UIStyle.make_label("选择一名成员查看详情。", 17, UIStyle.INK_SOFT))
		return
	var hero_state: Dictionary = GameState.party.get(_selected_id, {})
	var character: Dictionary = DataDB.characters.get(_selected_id, {})
	var stats: Dictionary = GameState.effective_hero_stats(_selected_id)
	var name_value := str(character.get("name", _selected_id))
	var role_value := str(character.get("role", ""))
	var level := int(hero_state.get("level", 1))

	var title_row := HBoxContainer.new()
	_detail_content.add_child(title_row)
	var hero_title := UIStyle.make_label("%s  ·  %s" % [name_value, role_value], 24, UIStyle.INK)
	hero_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(hero_title)
	title_row.add_child(UIStyle.make_label("Lv.%d" % level, 20, UIStyle.HONEY_DARK))

	var stat_panel := PanelContainer.new()
	stat_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color("eaf8fb"),
		UIStyle.SKY,
		12,
		false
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
	vitals.add_child(UIStyle.make_label("HP  %d / %d" % [hp, max_hp], 17, UIStyle.ROSE))
	vitals.add_child(UIStyle.make_label("MP  %d / %d" % [mp, max_mp], 17, UIStyle.SKY))
	var xp := int(hero_state.get("xp", 0))
	var next_xp := GameState.xp_for_next_level(level)
	var xp_label := UIStyle.make_label("经验  %d / %d" % [xp, next_xp], 16, UIStyle.INK_SOFT)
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
			UIStyle.INK
		)
		stat_grid.add_child(stat_label)

	var equipment: Dictionary = hero_state.get("equipment", {})
	for slot in SLOTS:
		_add_equipment_section(slot, equipment)

	var inventory_panel := PanelContainer.new()
	inventory_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color("f1fae9"),
		UIStyle.LEAF,
		12,
		false
	))
	_detail_content.add_child(inventory_panel)
	var inventory_content := VBoxContainer.new()
	inventory_panel.add_child(inventory_content)
	inventory_content.add_child(UIStyle.make_label("持有物品", 17, UIStyle.LEAF))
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
		inventory_grid.add_child(UIStyle.make_label(
			"%s ×%d" % [str(item_def.get("name", item_id)), count],
			16,
			UIStyle.INK
		))
		item_count += 1
	if item_count == 0:
		inventory_grid.add_child(UIStyle.make_label("无", 16, UIStyle.INK_SOFT))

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
		bag_grid.add_child(UIStyle.make_label(
			"%s ×%d" % [str(equipment_def.get("name", equipment_id)), count],
			16,
			UIStyle.INK_SOFT
		))
		bag_count += 1
	if bag_count == 0:
		bag_grid.add_child(UIStyle.make_label("装备背包为空", 16, UIStyle.INK_SOFT))


func _add_equipment_section(slot: String, equipment: Dictionary) -> void:
	var section := PanelContainer.new()
	section.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color("fff1d0"),
		UIStyle.HONEY_LIGHT,
		12,
		false
	))
	_detail_content.add_child(section)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	section.add_child(content)

	var current_id := str(equipment.get(slot, ""))
	var current_def: Dictionary = DataDB.equipment.get(current_id, {})
	var header := HBoxContainer.new()
	content.add_child(header)
	header.add_child(UIStyle.make_label(str(SLOT_NAMES.get(slot, slot)), 17, UIStyle.HONEY_DARK))
	var current_label := UIStyle.make_label(
		"当前：%s" % str(current_def.get("name", "无")),
		16,
		UIStyle.INK
	)
	current_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	current_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(current_label)

	var alternatives := GridContainer.new()
	alternatives.columns = 2
	content.add_child(alternatives)
	var found := false
	for raw_equipment_id in DataDB.equipment.keys():
		var equipment_id := str(raw_equipment_id)
		var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
		if str(piece.get("slot", "")) != slot:
			continue
		if equipment_id == current_id:
			continue
		if int(GameState.equipment_bag.get(equipment_id, 0)) <= 0:
			continue
		var button := Button.new()
		button.text = "%s  %s" % [
			str(piece.get("name", equipment_id)),
			_bonus_text(piece.get("bonus", {})),
		]
		button.tooltip_text = button.text
		button.custom_minimum_size = Vector2(0, 44)
		button.add_theme_font_size_override("font_size", 22)
		button.pressed.connect(_equip.bind(equipment_id))
		alternatives.add_child(button)
		found = true
	if not found:
		var empty_label := UIStyle.make_label("背包中没有可替换装备", 16, UIStyle.INK_SOFT)
		alternatives.add_child(empty_label)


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
		UIStyle.LEAF if bool(result.get("ok", false)) else UIStyle.ROSE
	)
	_refresh()
