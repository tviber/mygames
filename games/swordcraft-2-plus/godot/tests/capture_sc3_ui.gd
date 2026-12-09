extends SceneTree

const FORGE := preload("res://scripts/faithful/sc3_forge_runtime.gd")
const PANEL := preload("res://scripts/faithful/sc3_forge_panel.gd")
const COLLECTION := preload("res://scripts/faithful/sc3_collection_panel.gd")
const SESSION := preload("res://scripts/faithful/rom_session.gd")
const BRIDGE := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
const OUT := "res://../analysis/playtest_ui"


class StubInventory:
	extends RefCounted

	var root: PackedByteArray

	func _init(source: PackedByteArray) -> void:
		root = source

	func snapshot() -> Dictionary:
		return {"bytes": root}

	func material_count(state: Dictionary, native_item_id: int) -> int:
		if state.is_empty() or native_item_id < 0 or native_item_id >= 200:
			return 0
		return int(state["bytes"][BRIDGE.BAG_OFFSET + native_item_id])

	func native_gold(_state: Dictionary) -> int:
		return int(root.decode_u32(0x58c))


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var workshop: RefCounted = FORGE.new().make_trial()
	var panel: Control = PANEL.new(workshop)
	panel.is_trial = true
	root.add_child(panel)
	await process_frame
	await process_frame
	var selectors: Array = panel.get("_material_selectors")
	panel.call("_select_material_option", selectors[0], 100)
	panel.call("_update_candidates")
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-1280-tinted.png")
	_report("forge-1280", panel.get("_panel"))
	panel.call("_dismantle")
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-dialog-1280.png")
	_report("forge-dialog-1280", panel.get("_panel"))
	panel.get("_dialog").hide()
	panel.is_trial = false
	panel.call("_exchange")
	await process_frame
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-exchange-dialog-1280.png")
	_report("forge-exchange-dialog-1280", panel.get("_panel"))
	panel.get("_dialog").hide()
	panel.call("_sharpen")
	await process_frame
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-sharpen-dialog-1280.png")
	_report("forge-sharpen-dialog-1280", panel.get("_panel"))
	panel.get("_dialog").hide()
	panel.queue_free()
	await process_frame
	var empty_panel: Control = PANEL.new(FORGE.new())
	root.add_child(empty_panel)
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-empty-1280.png")
	_report("forge-empty-1280", empty_panel.get("_panel"))
	empty_panel.queue_free()
	await process_frame
	panel = PANEL.new(workshop)
	panel.is_trial = true
	root.add_child(panel)
	await process_frame
	panel.call("_select_material_option", panel.get("_material_selectors")[0], 100)
	panel.call("_update_candidates")
	root.size = Vector2i(1024, 640)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-1024-tinted.png")
	_report("forge-1024", panel.get("_panel"))
	root.size = Vector2i(800, 600)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-800-tinted.png")
	_report("forge-800", panel.get("_panel"))
	panel.is_trial = false
	panel.call("_exchange")
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-forge-exchange-dialog-800.png")
	_report("forge-exchange-dialog-800", panel.get("_panel"))
	panel.get("_dialog").hide()
	panel.queue_free()
	await process_frame
	root.size = Vector2i(1280, 720)
	var patch: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sc3_patch.json"))
	var bag := PackedByteArray()
	bag.resize(BRIDGE.ROOT_SIZE)
	bag[BRIDGE.BAG_OFFSET] = 7
	bag[BRIDGE.BAG_OFFSET + 1] = 2
	bag[BRIDGE.BAG_OFFSET + 100] = 3
	bag.encode_u32(0x58c, 1234)
	var collection: Control = COLLECTION.new(StubInventory.new(bag), patch)
	root.add_child(collection)
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-collection-items-1280.png")
	_report("collection-items-1280", collection.get("_panel"))
	collection.call("_set_category", "accessories")
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-collection-accessories-1280.png")
	_report("collection-accessories-1280", collection.get("_panel"))
	root.size = Vector2i(800, 600)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-collection-accessories-800.png")
	_report("collection-accessories-800", collection.get("_panel"))
	collection.queue_free()
	await process_frame
	root.size = Vector2i(1280, 720)
	var session: Control = SESSION.new()
	root.add_child(session)
	await process_frame
	await process_frame
	session.call("set_paused", true)
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-menu-1280.png")
	_report("menu-1280", session.get("_menu"))
	root.size = Vector2i(800, 600)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-menu-800.png")
	_report("menu-800", session.get("_menu"))
	session.call("show_notice", "进入自由移动后可查看道具与饰品。", 10.0)
	await process_frame
	await RenderingServer.frame_post_draw
	_save(root.get_texture().get_image(), "capture-notice-800.png")
	session.queue_free()
	await process_frame
	quit()


func _report(tag: String, panel: Control) -> void:
	var bounds := panel.get_global_rect().grow(-1.0)
	var problems: Array[String] = []
	_walk(panel, bounds, false, problems)
	print("LAYOUT %s viewport=%s panel=%s problems=%d" % [tag, root.size, panel.size, problems.size()])
	for problem in problems:
		print("   " + problem)


func _walk(node: Node, bounds: Rect2, in_scroll: bool, problems: Array[String]) -> void:
	for child in node.get_children():
		if not (child is Control) or not (child as Control).is_visible_in_tree():
			continue
		var control := child as Control
		var scrolling := in_scroll or control is ScrollContainer
		if control is ScrollContainer and not in_scroll:
			var scroll := control as ScrollContainer
			var content: Control = scroll.get_child(0) as Control
			var overflow := content.size.y - scroll.size.y
			if overflow > 1.0:
				problems.append("needs scroll: %s overflow=%.0f" % [scroll.name, overflow])
		if not scrolling and not bounds.encloses(control.get_global_rect()):
			problems.append("outside panel: %s(%s) %s" % [control.name, control.get_class(), control.get_global_rect()])
		_walk(control, bounds, scrolling, problems)


func _save(image: Image, filename: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var error := image.save_png(ProjectSettings.globalize_path(OUT.path_join(filename)))
	if error != OK:
		push_error("Unable to save %s: %s" % [filename, error_string(error)])
