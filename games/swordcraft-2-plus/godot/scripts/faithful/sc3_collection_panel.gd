class_name Sc3CollectionPanel
extends Control

signal closed

const BRIDGE := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
const STYLE := preload("res://scripts/faithful/sc3_ui_style.gd")
const ICON_PATH := "res://assets/sc3_icons"

var inventory: RefCounted
var patch_data: Dictionary
var _panel: PanelContainer
var _scroll: ScrollContainer
var _scroll_content: VBoxContainer
var _body: BoxContainer
var _list: ItemList
var _items_button: Button
var _accessories_button: Button
var _heading: Label
var _title: Label
var _category: Label
var _count: Label
var _description: Label
var _icon: TextureRect
var _stats: GridContainer
var _stat_title: Label
var _gold: Label
var _empty_hint: Label
var _records: Array[Dictionary] = []
var _category_name := "items"
var _selected := 0
var _snapshot: Dictionary = {}
var _icon_cache: Dictionary = {}
var _inventory_ready := false


func _init(inventory_bridge: RefCounted = null, source_patch: Dictionary = {}) -> void:
	inventory = inventory_bridge
	patch_data = source_patch


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = STYLE.make_theme()
	_build()
	_refresh()


func _build() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0.015, 0.023, 0.039, 0.82)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(veil)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", STYLE.window_frame())
	_panel.add_child(STYLE.FrameArt.new(STYLE.PAD_WINDOW))
	add_child(_panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", STYLE.GAP_M)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", STYLE.GAP_L)
	root.add_child(header)
	_heading = STYLE.title_label("道具与饰品")
	header.add_child(_heading)
	_gold = Label.new()
	_gold.add_theme_font_size_override("font_size", STYLE.BODY_SIZE)
	_gold.add_theme_color_override("font_color", STYLE.GOLD_DARK)
	_gold.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_gold)
	var close := Button.new()
	close.text = "返回"
	close.custom_minimum_size = Vector2(120, STYLE.ROW)
	close.pressed.connect(_close)
	header.add_child(close)

	var divider := HSeparator.new()
	root.add_child(divider)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", STYLE.GAP_S)
	root.add_child(tabs)
	_items_button = _category_button("道具")
	_items_button.pressed.connect(_set_category.bind("items"))
	tabs.add_child(_items_button)
	_accessories_button = _category_button("饰品")
	_accessories_button.pressed.connect(_set_category.bind("accessories"))
	tabs.add_child(_accessories_button)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_scroll)
	var scroll_content := VBoxContainer.new()
	_scroll_content = scroll_content
	scroll_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_content.sort_children.connect(_fit_height)
	_scroll.add_child(scroll_content)

	_body = BoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", STYLE.GAP_L)
	scroll_content.add_child(_body)

	var catalog := VBoxContainer.new()
	catalog.name = "Catalog"
	catalog.custom_minimum_size.x = 420
	catalog.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catalog.size_flags_vertical = Control.SIZE_EXPAND_FILL
	catalog.size_flags_stretch_ratio = 0.42
	catalog.add_theme_constant_override("separation", STYLE.GAP_S)
	_body.add_child(catalog)

	_list = ItemList.new()
	_list.fixed_icon_size = Vector2i(32, 32)
	_list.max_text_lines = 1
	_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_selected)
	catalog.add_child(_list)
	_empty_hint = Label.new()
	_empty_hint.text = "没有可显示的物品。"
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_hint.add_theme_color_override("font_color", STYLE.INK_SOFT)
	_empty_hint.visible = false
	catalog.add_child(_empty_hint)

	var detail := PanelContainer.new()
	detail.name = "Detail"
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.size_flags_stretch_ratio = 0.58
	detail.add_theme_stylebox_override("panel", STYLE.card_frame())
	_body.add_child(detail)

	var detail_column := VBoxContainer.new()
	detail_column.add_theme_constant_override("separation", 10)
	detail.add_child(detail_column)

	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", STYLE.GAP_L)
	detail_column.add_child(preview_row)
	var icon_frame := PanelContainer.new()
	icon_frame.custom_minimum_size = Vector2(146, 146)
	icon_frame.add_theme_stylebox_override("panel", STYLE.image_stage_box())
	preview_row.add_child(icon_frame)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(128, 128)
	_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_frame.add_child(_icon)

	var summary := VBoxContainer.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	summary.add_theme_constant_override("separation", 6)
	preview_row.add_child(summary)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 24)
	_title.add_theme_color_override("font_color", STYLE.INK)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_child(_title)
	_category = Label.new()
	_category.add_theme_color_override("font_color", STYLE.INK_SOFT)
	_category.visible = false
	summary.add_child(_category)
	_count = Label.new()
	_count.add_theme_font_size_override("font_size", 19)
	_count.add_theme_color_override("font_color", STYLE.GOLD_DARK)
	summary.add_child(_count)

	_description = Label.new()
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description.add_theme_font_size_override("font_size", 18)
	_description.add_theme_color_override("font_color", STYLE.INK_SOFT)
	_description.custom_minimum_size.y = 24
	detail_column.add_child(_description)

	_stat_title = STYLE.caption_label("属性")
	detail_column.add_child(_stat_title)
	_stats = GridContainer.new()
	_stats.columns = 2
	_stats.add_theme_constant_override("h_separation", STYLE.GAP_L)
	_stats.add_theme_constant_override("v_separation", 6)
	detail_column.add_child(_stats)

	_layout()
	get_viewport().size_changed.connect(_layout)


func _category_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(168, STYLE.ROW)
	button.toggle_mode = true
	return button


func _layout() -> void:
	if _panel == null:
		return
	var viewport := get_viewport_rect().size
	var available := viewport - Vector2(24, 24)
	var stacked := available.x < 900.0
	_body.vertical = stacked
	_stats.columns = 6 if stacked else 2
	_stats.add_theme_constant_override("h_separation", 6 if stacked else STYLE.GAP_L)
	var catalog := _body.get_node_or_null("Catalog") as Control
	if catalog != null:
		catalog.custom_minimum_size.x = 0.0 if stacked else 420.0
	_list.custom_minimum_size.y = 130.0 if stacked else 300.0
	_panel.size = Vector2(minf(1080.0, available.x), minf(610.0, available.y))
	_panel.position = (viewport - _panel.size) * 0.5
	_fit_height.call_deferred()


func _fit_height() -> void:
	if _panel == null or not is_inside_tree():
		return
	var viewport := get_viewport_rect().size
	var chrome := _panel.get_combined_minimum_size().y
	var height := minf(maxf(chrome + _scroll_content.size.y, 200.0), viewport.y - 24.0)
	if absf(height - _panel.size.y) < 2.0:
		return
	_panel.size.y = height
	_panel.position = (viewport - _panel.size) * 0.5


func _set_category(category_name: String) -> void:
	if _category_name == category_name:
		return
	_category_name = category_name
	_selected = 0
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	_records.clear()
	_snapshot = inventory.snapshot() if inventory != null else {}
	_inventory_ready = inventory != null and not _snapshot.is_empty()
	if not _inventory_ready:
		_list.clear()
		_list.visible = false
		_empty_hint.text = "进入游戏后可查看道具。"
		_empty_hint.visible = true
		_items_button.disabled = true
		_accessories_button.disabled = true
		_gold.text = "金币  —"
		_clear_detail("进入游戏后可查看道具。")
		return
	var item_source: Array = patch_data.get("consumables", [])
	var accessory_source: Array = patch_data.get("accessories", [])
	var item_kinds := 0
	for value in item_source:
		if value is Dictionary and _native_count(int(value.get("sc2_id", -1))) > 0:
			item_kinds += 1
	var accessory_kinds := 0
	for value in accessory_source:
		if value is Dictionary and _native_count(int(value.get("sc2_id", -1))) > 0:
			accessory_kinds += 1
	_items_button.text = "道具  %d" % item_kinds
	_accessories_button.text = "饰品  %d" % accessory_kinds
	var source: Array = item_source if _category_name == "items" else accessory_source
	for value in source:
		if value is Dictionary and _native_count(int(value.get("sc2_id", -1))) > 0:
			_records.append(value)
	_gold.text = "金币  %d" % (inventory.native_gold(_snapshot) if inventory != null else 0)
	_items_button.set_pressed_no_signal(_category_name == "items")
	_accessories_button.set_pressed_no_signal(_category_name == "accessories")
	_list.clear()
	for index in _records.size():
		var record := _records[index]
		var count := _native_count(int(record.get("sc2_id", -1)))
		_list.add_item("%s    ×%d" % [str(record.get("source_name", "物品")), count])
		_list.set_item_icon(index, _record_icon(record))
		_list.set_item_metadata(index, index)
	_empty_hint.text = "当前没有道具。" if _category_name == "items" else "当前没有饰品。"
	_empty_hint.visible = _records.is_empty()
	_list.visible = not _records.is_empty()
	if _records.is_empty():
		_clear_detail()
		return
	_selected = clampi(_selected, 0, _records.size() - 1)
	_list.select(_selected)
	_render_record(_selected)


func _native_count(native_id: int) -> int:
	if not _inventory_ready or inventory == null or native_id < 0 or native_id >= 200:
		return 0
	return inventory.material_count(_snapshot, native_id)


func _record_icon(record: Dictionary) -> Texture2D:
	var group := "items" if _category_name == "items" else "accessories"
	var index := int(record.get("sc3_id", -1))
	if _category_name == "accessories":
		index -= 150
	var path := "%s/%s/sc3_%s_%02d.png" % [
		ICON_PATH,
		group,
		"item" if _category_name == "items" else "acc",
		clampi(index, 0, 49 if _category_name == "items" else 47),
	]
	if not _icon_cache.has(path):
		_icon_cache[path] = load(path) as Texture2D
	return _icon_cache[path]


func _on_selected(index: int) -> void:
	_selected = index
	_render_record(index)


func _render_record(index: int) -> void:
	if index < 0 or index >= _records.size():
		_clear_detail()
		return
	var record := _records[index]
	var native_id := int(record.get("sc2_id", -1))
	_title.text = str(record.get("source_name", "物品"))
	_category.text = ""
	_count.text = "持有 %d" % _native_count(native_id)
	_icon.texture = _record_icon(record)
	for child in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()
	if _category_name == "items":
		var effects: Array[String] = []
		var hp := int(record.get("heal_hp", 0))
		var dur := int(record.get("restore_dur", 0))
		if hp > 0:
			effects.append("恢复生命 %d" % hp)
		if dur > 0:
			effects.append("恢复耐久 %d" % dur)
		_description.text = "使用后" + ("，".join(effects) + "。" if not effects.is_empty() else "暂无可用效果。")
		_stat_title.visible = false
	else:
		var bonuses: Array = record.get("bonuses", [0, 0, 0])
		var names := ["攻击", "防御", "敏捷"]
		_description.text = ""
		_stat_title.visible = true
		for stat_index in 3:
			_add_stat(names[stat_index], _signed(int(bonuses[stat_index]) if stat_index < bonuses.size() else 0))


func _add_stat(label_text: String, value_text: String) -> void:
	_stats.add_child(STYLE.row_label(label_text, 44))
	_stats.add_child(STYLE.value_label(value_text))


func _signed(value: int) -> String:
	return ("+%d" % value) if value > 0 else str(value)


func _clear_detail(message: String = "") -> void:
	_title.text = "没有道具" if _category_name == "items" else "没有饰品"
	_category.text = ""
	_count.text = ""
	_description.text = message if not message.is_empty() else (
		"当前没有道具。" if _category_name == "items" else "当前没有饰品。"
	)
	_icon.texture = null
	_stat_title.visible = false
	for child in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()


func _close() -> void:
	closed.emit()
	queue_free()
