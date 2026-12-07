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
var _stock_list: VBoxContainer
var _feedback: Label
var _room_id := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_shop(room_id: String = "") -> void:
	_room_id = room_id
	if _room_id.is_empty():
		_room_id = GameState.current_room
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
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.32, 0.22, 0.10, 0.34)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var outer_margin := MarginContainer.new()
	outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_theme_constant_override("margin_left", 16 if compact else 42)
	outer_margin.add_theme_constant_override("margin_top", 12 if compact else 24)
	outer_margin.add_theme_constant_override("margin_right", 16 if compact else 42)
	outer_margin.add_theme_constant_override("margin_bottom", 12 if compact else 24)
	add_child(outer_margin)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(1.0, 0.975, 0.89, 0.99),
		UIStyle.HONEY,
		19,
		true
	))
	outer_margin.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	panel.add_child(content)

	var header := HBoxContainer.new()
	content.add_child(header)
	var title := UIStyle.make_label("旅行商店", 29, UIStyle.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(UIStyle.make_label("药水 · 圣遗物 · 旅途补给", 15, UIStyle.SKY))
	_gold_label = UIStyle.make_label("◆  0 G", 19, UIStyle.HONEY_DARK)
	header.add_child(_gold_label)
	var close_button := Button.new()
	close_button.text = "离开商店  ESC"
	close_button.custom_minimum_size = Vector2(144, 44)
	close_button.pressed.connect(close_shop)
	header.add_child(close_button)

	var rule := HSeparator.new()
	content.add_child(rule)
	var intro := UIStyle.make_label(
		"柔和的金色灯光照在货架上。店主会把补给送到你的行囊里。",
		16,
		UIStyle.INK_SOFT
	)
	content.add_child(intro)

	_feedback = UIStyle.make_label("", 16, UIStyle.LEAF)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_feedback)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	_stock_list = VBoxContainer.new()
	_stock_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_stock_list)


func _refresh() -> void:
	_gold_label.text = "◆  %d G" % maxi(GameState.gold, 0)
	UIStyle.clear_children(_stock_list)
	var stock := _shop_stock()
	var item_ids: Array = stock.get("items", [])
	var equipment_ids: Array = stock.get("equipment", [])
	if item_ids.is_empty() and equipment_ids.is_empty():
		_stock_list.add_child(UIStyle.make_label("货架暂时空了。", 18, UIStyle.INK_SOFT))
		return
	if not item_ids.is_empty():
		_stock_list.add_child(UIStyle.make_label("消耗品", 18, UIStyle.LEAF))
	for raw_item_id in item_ids:
		_add_item_row(str(raw_item_id))
	if not equipment_ids.is_empty():
		_stock_list.add_child(UIStyle.make_label("装备", 18, UIStyle.SKY))
	for raw_equipment_id in equipment_ids:
		_add_equipment_row(str(raw_equipment_id))


func _add_item_row(item_id: String) -> void:
	var item_def: Dictionary = DataDB.items.get(item_id, {})
	if item_def.is_empty():
		return
	var price := DataDB.shop_price_for_room(_room_id, "item", item_id)
	if price < 0:
		price = int(item_def.get("price", 0))
	_add_stock_row(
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
	_add_stock_row(
		str(equipment_def.get("name", equipment_id)),
		_bonus_text(equipment_def.get("bonus", {})),
		price,
		Callable(self, "_buy_equipment").bind(equipment_id)
	)


func _add_stock_row(title_value: String, description: String, price: int, buy_action: Callable) -> void:
	var row_panel := PanelContainer.new()
	row_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color("fff4d7"),
		UIStyle.HONEY_LIGHT,
		12,
		false
	))
	_stock_list.add_child(row_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row_panel.add_child(row)
	var text_content := VBoxContainer.new()
	text_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_content.add_theme_constant_override("separation", 1)
	row.add_child(text_content)
	text_content.add_child(UIStyle.make_label(title_value, 18, UIStyle.INK))
	var description_label := UIStyle.make_label(description, 16, UIStyle.INK_SOFT)
	description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_content.add_child(description_label)
	var price_label := UIStyle.make_label("%d G" % maxi(price, 0), 18, UIStyle.HONEY_DARK)
	price_label.custom_minimum_size = Vector2(82, 0)
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(price_label)
	var buy_button := Button.new()
	buy_button.text = "购买"
	buy_button.custom_minimum_size = Vector2(86, 44)
	buy_button.add_theme_font_size_override("font_size", 22)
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
	_gold_label.text = "◆  %d G" % maxi(GameState.gold, 0)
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
	_gold_label.text = "◆  %d G" % maxi(GameState.gold, 0)
	purchase_made.emit(message)


func _set_feedback(message: String, success: bool) -> void:
	_feedback.text = message
	_feedback.add_theme_color_override(
		"font_color",
		UIStyle.LEAF if success else UIStyle.ROSE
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


func _bonus_text(bonus_value: Variant) -> String:
	if not (bonus_value is Dictionary):
		return ""
	var bonus: Dictionary = bonus_value
	var parts: Array[String] = []
	for key in ["hp", "mp", "atk", "def", "mag", "spd", "luck"]:
		if bonus.has(key):
			parts.append("%s+%d" % [str(STAT_NAMES.get(key, key)), int(bonus[key])])
	return "  ".join(parts)
