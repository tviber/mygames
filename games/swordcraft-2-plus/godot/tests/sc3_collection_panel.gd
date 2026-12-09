extends SceneTree

const PANEL := preload("res://scripts/faithful/sc3_collection_panel.gd")
const BRIDGE := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
var failures: Array[String] = []
var assertions := 0


class StubInventory:
	extends RefCounted

	const BAG_OFFSET := 0x490
	var root: PackedByteArray

	func _init(source: PackedByteArray) -> void:
		root = source

	func snapshot() -> Dictionary:
		return {"bytes": root}

	func material_count(state: Dictionary, native_item_id: int) -> int:
		if state.is_empty() or native_item_id < 0 or native_item_id >= 200:
			return 0
		return int(state["bytes"][BAG_OFFSET + native_item_id])

	func native_gold(_state: Dictionary) -> int:
		return int(root.decode_u32(0x58c))


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures.append(message)
		push_error("SC3_COLLECTION_FAIL: " + message)


func _run() -> void:
	var patch: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sc3_patch.json"))
	var root_bytes := PackedByteArray()
	root_bytes.resize(BRIDGE.ROOT_SIZE)
	root_bytes[BRIDGE.BAG_OFFSET] = 7
	root_bytes[BRIDGE.BAG_OFFSET + 100] = 3
	root_bytes.encode_u32(0x58c, 1234)
	var stub := StubInventory.new(root_bytes)
	var panel: Control = PANEL.new(stub, patch)
	root.add_child(panel)
	await process_frame

	var list: ItemList = panel.get("_list")
	var records: Array = panel.get("_records")
	check(records.size() == 1, "Item tab exposes only held consumables")
	check((panel.get("_items_button") as Button).text.contains("1"), "Item tab shows the held kind count")
	var all_icons := true
	for index in list.item_count:
		all_icons = all_icons and list.get_item_icon(index) != null
	check(all_icons, "Every consumable row has an icon")
	check(list.get_item_text(0).contains("×7"), "Item quantity is read from the native bag")
	check((panel.get("_gold") as Label).text.contains("1234"), "Native gold is shown from the current inventory")
	check((panel.get("_icon") as TextureRect).custom_minimum_size == Vector2(128, 128), "Item preview uses a 4x integer pixel scale")
	check(not (panel.get("_stat_title") as Label).visible, "Consumable detail omits the redundant attribute heading")
	check((panel.get("_description") as Label).text.begins_with("使用后"), "Consumable detail leads with its actual effect")

	panel.call("_set_category", "accessories")
	records = panel.get("_records")
	check(records.size() == 1, "Accessory tab exposes only held accessories")
	check((panel.get("_accessories_button") as Button).text.contains("1"), "Accessory tab shows the held kind count")
	all_icons = true
	for index in list.item_count:
		all_icons = all_icons and list.get_item_icon(index) != null
	check(all_icons, "Every accessory row has an icon")
	check(list.get_item_text(0).contains("×3"), "Accessory quantity is read from the native bag")
	check((panel.get("_stats") as GridContainer).get_child_count() >= 6, "Accessory detail shows its three stat bonuses")
	check((panel.get("_description") as Label).text.is_empty(), "Accessory detail avoids repeated explanatory copy")
	check(not _has_text_containing(panel, "三代武器"), "Collection UI does not expose developer notes")
	check(not _has_text_containing(panel, "只读"), "Collection UI omits implementation language")
	for fragment in ["融合", "宿主", "补丁", "ROM", "RAM", "库存", "字段", "数据", "校验", "已接入"]:
		check(not _has_text_containing(panel, fragment), "Collection UI omits implementation language: %s" % fragment)

	root.size = Vector2i(800, 600)
	await process_frame
	panel.call("_layout")
	check((panel.get("_panel") as PanelContainer).size.x <= 776.0, "Collection fits a 800px-wide viewport")
	check((panel.get("_panel") as PanelContainer).size.y <= 576.0, "Collection fits a 600px-high viewport")
	check((panel.get("_body") as BoxContainer).vertical, "Narrow collection layout stacks catalog above details")
	check(not _is_descendant(panel.get("_heading"), panel.get("_scroll")), "Collection title stays outside the scrolling body")
	check(not _is_descendant(panel.get("_items_button"), panel.get("_scroll")), "Collection tabs stay outside the scrolling body")

	panel.queue_free()
	await process_frame

	var empty_root := PackedByteArray()
	empty_root.resize(BRIDGE.ROOT_SIZE)
	var empty_panel: Control = PANEL.new(StubInventory.new(empty_root), patch)
	root.add_child(empty_panel)
	await process_frame
	check((empty_panel.get("_items_button") as Button).text == "道具  0", "Empty inventory reports zero held item kinds")
	check(not (empty_panel.get("_list") as ItemList).visible, "Empty inventory does not render the full catalog")
	check((empty_panel.get("_empty_hint") as Label).text == "当前没有道具。", "Empty inventory explains the current state")
	empty_panel.queue_free()
	await process_frame
	if failures.is_empty():
		print("SC3_COLLECTION_PANEL_PASS assertions=%d items=%d accessories=%d ui=true" % [
			assertions, patch["consumables"].size(), patch["accessories"].size(),
		])
	quit(0 if failures.is_empty() else 1)


func _has_text_containing(node: Node, fragment: String) -> bool:
	if node is Label and (node as Label).text.contains(fragment):
		return true
	if node is Button and (node as Button).text.contains(fragment):
		return true
	for child in node.get_children():
		if _has_text_containing(child, fragment):
			return true
	return false


func _is_descendant(node: Node, ancestor: Node) -> bool:
	var current := node.get_parent()
	while current != null:
		if current == ancestor:
			return true
		current = current.get_parent()
	return false
