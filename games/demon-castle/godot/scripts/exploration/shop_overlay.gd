extends Control

signal closed
signal purchase_made(message: String)

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")
const STAT_NAMES := {
	"hp": "生命",
	"mp": "魔力",
	"atk": "攻击",
	"def": "防御",
	"mag": "魔法",
	"spd": "速度",
	"luck": "幸运",
}

var _gold_label: Label
var _title_label: Label
var _stock_list: VBoxContainer
var _feedback: Label
var _room_id := ""
var _shop_mode := "all"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_shop(room_id: String = "", shop_mode: String = "all", title_text: String = "") -> void:
	_room_id = room_id
	if _room_id.is_empty():
		_room_id = GameState.current_room
	_shop_mode = shop_mode if not shop_mode.is_empty() else "all"
	if _title_label != null:
		if not title_text.is_empty():
			_title_label.text = title_text
		elif _shop_mode == "items":
			_title_label.text = "道具商店"
		elif _shop_mode == "equipment":
			_title_label.text = "装备商店"
		else:
			_title_label.text = "商店"
	visible = true
	_feedback.text = ""
	_refresh()
	move_to_front()


func close_shop() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _build_interface() -> void:
	var compact := UILayout.is_compact(self)
	var design := UILayout.design_size(self)
	add_child(UIStyle.make_scrim(0.62))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(
		minf(960.0, design.x - 24.0) if compact else minf(960.0, design.x - 64.0),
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
	content.add_child(header)
	header.add_child(UIStyle.make_icon("store", 24, UIStyle.GOLD))
	_title_label = UIStyle.make_heading("商店", 32, UIStyle.TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	var gold_row := HBoxContainer.new()
	gold_row.add_theme_constant_override("separation", 5)
	header.add_child(gold_row)
	gold_row.add_child(UIStyle.make_icon("coins", 20, UIStyle.GOLD))
	_gold_label = UIStyle.make_label("0 G", 18, UIStyle.GOLD)
	gold_row.add_child(_gold_label)

	var rule := HSeparator.new()
	content.add_child(rule)

	var scroll := ScrollContainer.new()
	var scroll_wrap := Control.new()
	scroll_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll_wrap)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	scroll_wrap.add_child(scroll)
	scroll_wrap.add_child(UIStyle.make_scroll_fade())
	_stock_list = VBoxContainer.new()
	_stock_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_stock_list)

	var footer_rule := HSeparator.new()
	content.add_child(footer_rule)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	content.add_child(footer)
	_feedback = UIStyle.make_label("", 16, UIStyle.SAGE)
	_feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.max_lines_visible = 2
	footer.add_child(_feedback)
	var close_button := Button.new()
	close_button.text = "离开商店"
	close_button.custom_minimum_size = Vector2(150, 44)
	close_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UIStyle.apply_button_icon(close_button, "back", 18)
	close_button.pressed.connect(close_shop)
	footer.add_child(close_button)


func _refresh() -> void:
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	UIStyle.clear_children(_stock_list)
	var stock := _shop_stock()
	var item_ids: Array = [] if _shop_mode == "equipment" else stock.get("items", [])
	var equipment_ids: Array = [] if _shop_mode == "items" else stock.get("equipment", [])
	if item_ids.is_empty() and equipment_ids.is_empty():
		_stock_list.add_child(UIStyle.make_label("货架暂时空了。", 18, UIStyle.TEXT_MUTED))
		return
	if not item_ids.is_empty():
		_stock_list.add_child(UIStyle.make_label("消耗品", 16, UIStyle.SAGE))
	for raw_item_id in item_ids:
		_add_item_row(str(raw_item_id))
	if not equipment_ids.is_empty():
		_stock_list.add_child(UIStyle.make_label("装备", 16, UIStyle.STEEL))
	for raw_equipment_id in equipment_ids:
		_add_equipment_row(str(raw_equipment_id))
	var scroll_safe := Control.new()
	scroll_safe.custom_minimum_size = Vector2(0.0, 8.0)
	_stock_list.add_child(scroll_safe)


func _add_item_row(item_id: String) -> void:
	var item_def: Dictionary = DataDB.items.get(item_id, {})
	if item_def.is_empty():
		return
	var price := DataDB.shop_price_for_room(_room_id, "item", item_id)
	if price < 0:
		price = int(item_def.get("price", 0))
	_add_stock_row(
		item_id,
		str(item_def.get("name", item_id)),
		str(item_def.get("description", "")),
		price,
		Callable(self, "_buy_item").bind(item_id)
	)


func _add_equipment_row(equipment_id: String) -> void:
	var equipment_def: Dictionary = DataDB.equipment.get(equipment_id, {})
	if equipment_def.is_empty():
		return
	var price := DataDB.shop_price_for_room(_room_id, "equipment", equipment_id)
	if price < 0:
		price = int(equipment_def.get("price", 0))
	var eq_desc := _bonus_text(equipment_def.get("bonus", {}), str(equipment_def.get("slot", "")))
	if eq_desc.is_empty():
		eq_desc = str(equipment_def.get("description", ""))
	_add_stock_row(
		equipment_id,
		str(equipment_def.get("name", equipment_id)),
		eq_desc,
		price,
		Callable(self, "_buy_equipment").bind(equipment_id)
	)


func _add_stock_row(icon_id: String, title_value: String, description: String, price: int, buy_action: Callable) -> void:
	var row_panel := PanelContainer.new()
	row_panel.custom_minimum_size = Vector2(0, 50)
	var row_style := UIStyle.row_style(
		false,
		UIStyle.ROW_SOFT,
		14
	)
	row_style.content_margin_top = 4.0
	row_style.content_margin_bottom = 4.0
	row_panel.add_theme_stylebox_override("panel", row_style)
	_stock_list.add_child(row_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row_panel.add_child(row)
	row.add_child(UIStyle.make_item_icon(icon_id, 28, UIStyle.TEXT))
	var text_content := VBoxContainer.new()
	text_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_content.add_theme_constant_override("separation", 1)
	row.add_child(text_content)
	var title_label := UIStyle.make_label(title_value, 18, UIStyle.TEXT)
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.tooltip_text = title_value
	text_content.add_child(title_label)
	var description_label := UIStyle.make_label(description, 15, UIStyle.TEXT_MUTED)
	description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description_label.max_lines_visible = 2
	text_content.add_child(description_label)
	var price_label := UIStyle.make_label("%d G" % maxi(price, 0), 18, UIStyle.GOLD)
	price_label.custom_minimum_size = Vector2(76, 0)
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(price_label)
	var buy_button := Button.new()
	buy_button.text = "购买"
	buy_button.custom_minimum_size = Vector2(92, 44)
	buy_button.add_theme_font_size_override("font_size", 20)
	UIStyle.apply_button_icon(buy_button, "bag", 18)
	buy_button.pressed.connect(buy_action)
	row.add_child(buy_button)


func _buy_item(item_id: String) -> void:
	var item_def: Dictionary = DataDB.items.get(item_id, {})
	if item_def.is_empty():
		return
	var price := DataDB.shop_price_for_room(_room_id, "item", item_id)
	if price < 0:
		price = int(item_def.get("price", 0))
	if GameState.gold < price:
		_set_feedback("金币不足，还差 %d G。" % maxi(price - GameState.gold, 0), false)
		return
	GameState.gold -= price
	GameState.inventory[item_id] = int(GameState.inventory.get(item_id, 0)) + 1
	GameState.state_changed.emit()
	GameState.save_game()
	var message := "购买了 %s。" % str(item_def.get("name", item_id))
	_set_feedback(message, true)
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	purchase_made.emit(message)


func _buy_equipment(equipment_id: String) -> void:
	var equipment_def: Dictionary = DataDB.equipment.get(equipment_id, {})
	if equipment_def.is_empty():
		return
	var price := DataDB.shop_price_for_room(_room_id, "equipment", equipment_id)
	if price < 0:
		price = int(equipment_def.get("price", 0))
	if GameState.gold < price:
		_set_feedback("金币不足，还差 %d G。" % maxi(price - GameState.gold, 0), false)
		return
	GameState.gold -= price
	GameState.equipment_bag[equipment_id] = int(GameState.equipment_bag.get(equipment_id, 0)) + 1
	GameState.state_changed.emit()
	GameState.save_game()
	var message := "购买了装备：%s。" % str(equipment_def.get("name", equipment_id))
	_set_feedback(message, true)
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	purchase_made.emit(message)


func _set_feedback(message: String, success: bool) -> void:
	_feedback.text = message
	_feedback.add_theme_color_override(
		"font_color",
		UIStyle.SAGE if success else UIStyle.BLOOD_SOFT
	)


func _shop_stock() -> Dictionary:
	if not _room_id.is_empty():
		var room_stock := DataDB.shop_stock_for_room(_room_id)
		if not room_stock.is_empty():
			return room_stock
	var direct_value: Variant = DataDB.get("shopStock")
	if direct_value is Dictionary:
		var direct: Dictionary = direct_value
		return direct
	var data_value: Variant = DataDB.data.get("shopStock", {})
	if data_value is Dictionary:
		var from_data: Dictionary = data_value
		return from_data
	return {}


func _bonus_text(bonus_value: Variant, slot: String = "") -> String:
	if not (bonus_value is Dictionary):
		return ""
	var bonus: Dictionary = bonus_value
	var pct_names := {
		"hp_pct": "生命上限",
		"mp_pct": "魔力上限",
		"atk_pct": "攻击",
		"mag_pct": "魔攻",
		"spd_pct": "速度",
		"crit": "暴击率",
		"dodge": "闪避率",
		"flee": "逃跑率",
	}
	var parts: Array[String] = []
	for key in ["hp", "mp", "atk", "def", "mag", "mdef", "spd", "luck"]:
		if bonus.has(key):
			var label := "魔防" if (key == "mag" and slot == "armor") else str(STAT_NAMES.get(key, key))
			parts.append("%s+%d" % [label, int(bonus[key])])
	for pkey in ["hp_pct", "mp_pct", "atk_pct", "mag_pct", "spd_pct", "crit", "dodge", "flee"]:
		if bonus.has(pkey):
			parts.append("%s+%d%%" % [str(pct_names[pkey]), int(bonus[pkey])])
	return "  ".join(parts)
