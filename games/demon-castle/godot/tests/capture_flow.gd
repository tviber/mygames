extends Node

const UILayout = preload("res://scripts/core/ui_layout.gd")

var _capture_dir := "user://captures"
var _main: Node


func _ready() -> void:
	_capture_dir = OS.get_environment("CAPTURE_DIR")
	if _capture_dir.is_empty():
		_capture_dir = "user://captures"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_capture_dir))
	var width := int(OS.get_environment("CAPTURE_WIDTH"))
	var height := int(OS.get_environment("CAPTURE_HEIGHT"))
	if width <= 0:
		width = 1280
	if height <= 0:
		height = 720
	get_window().size = Vector2i(width, height)
	await get_tree().process_frame
	await get_tree().process_frame
	print("CAPTURE_LAYOUT window=%s viewport=%s render_scale=%.4f ui_scale=%.4f compact=%s" % [
		str(get_window().size),
		str(get_viewport().get_visible_rect().size),
		UILayout.window_to_viewport_scale(self),
		UILayout.design_scale(self),
		str(UILayout.is_compact(self)),
	])

	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().create_timer(0.8).timeout
	_audit_fonts("01-title")
	await _capture("01-title")

	_main._begin_new_game()
	await get_tree().create_timer(0.5).timeout
	_audit_fonts("02-intro")
	await _capture("02-intro")

	for _index in range(4):
		_main._next_intro_slide()
	await get_tree().create_timer(0.8).timeout
	if _main.world != null and _main.world._paused and not _main.cutscene_lines.is_empty():
		_main._finish_cutscene()
		await get_tree().create_timer(0.3).timeout
	_audit_fonts("03-exploration")
	await _capture("03-exploration")

	var extra_rooms := OS.get_environment("CAPTURE_ROOMS")
	if not extra_rooms.is_empty() and _main.world != null:
		var room_settle := float(OS.get_environment("CAPTURE_ROOM_WAIT")) if not OS.get_environment("CAPTURE_ROOM_WAIT").is_empty() else 0.45
		for room_id in extra_rooms.split(",", false):
			var extra_id := room_id.strip_edges()
			var extra_data: Dictionary = DataDB.room(extra_id)
			if extra_id.is_empty() or extra_data.is_empty():
				continue
			var spawn := Vector2i(int(extra_data.get("spawn_tile", [0, 0])[0]), int(extra_data.get("spawn_tile", [0, 0])[1]))
			_main.world._activate_room(extra_id, spawn, "down", true, true, true)
			await get_tree().create_timer(maxf(0.2, room_settle)).timeout
			if _main.world._paused and not _main.cutscene_lines.is_empty():
				_main._finish_cutscene()
				await get_tree().create_timer(0.2).timeout
			_audit_fonts("room-" + extra_id)
			await _capture("room-" + extra_id)

	if OS.get_environment("CAPTURE_UI_EXTRAS") == "1":
		await _capture_ui_extras()

	var battle_id := OS.get_environment("CAPTURE_BATTLE")
	if battle_id.is_empty():
		battle_id = "catacomb-depths"
	_main._start_battle(battle_id, {
		"pacing": 1.0,
		"auto_battle": false,
		"apply_rewards": false,
	})
	await get_tree().create_timer(2.6).timeout
	var battle_capture_name := "04-battle"
	if battle_id != "catacomb-depths":
		battle_capture_name += "-" + battle_id
	if _main.battle_scene != null:
		var battle: Control = _main.battle_scene
		print("BATTLE_LAYOUT root=%s root_pos=%s stage=%s stage_pos=%s stage_global=%s backdrop=%s fighters=%s ui=%s ui_pos=%s" % [
			str(battle.size),
			str(battle.position),
			str(battle._stage.size),
			str(battle._stage.position),
			str(battle._stage.global_position),
			str(battle._backdrop.size),
			str(battle._fighter_layer.size),
			str(battle._ui_layer.size),
			str(battle._ui_layer.position),
		])
	_audit_fonts(battle_capture_name)
	await _capture(battle_capture_name)
	if OS.get_environment("CAPTURE_UI_EXTRAS") == "1":
		if _main.battle_scene != null:
			_main.battle_scene.queue_free()
			_main.battle_scene = null
		await get_tree().process_frame
		_main._show_ending()
		await get_tree().create_timer(0.4).timeout
		_audit_fonts("11-ending")
		await _capture("11-ending")
	print("CAPTURE_OK dir=%s viewport=%s window=%s" % [
		_capture_dir,
		str(get_viewport().get_visible_rect().size),
		str(get_window().size),
	])
	GameState.clear_save()
	get_tree().quit(0)


func _capture_ui_extras() -> void:
	_main._show_guide()
	await get_tree().create_timer(0.25).timeout
	_audit_fonts("05-guide")
	await _capture("05-guide")
	var guide_scroll: ScrollContainer = _main.find_child(
		"GuideScroll",
		true,
		false
	) as ScrollContainer
	if guide_scroll != null:
		guide_scroll.scroll_vertical = int(guide_scroll.get_v_scroll_bar().max_value)
		await get_tree().process_frame
		await get_tree().process_frame
		await _capture("05-guide-bottom")
	_main._close_overlay()
	await get_tree().create_timer(0.15).timeout
	var world: Node = _main.world
	if world == null:
		return
	world._open_menu()
	await get_tree().create_timer(0.25).timeout
	_audit_fonts("06-party")
	await _capture("06-party")
	var party_scroll := _find_last_scroll(world._active_overlay)
	if party_scroll != null:
		party_scroll.scroll_vertical = int(party_scroll.get_v_scroll_bar().max_value)
		await get_tree().process_frame
		await get_tree().process_frame
		await _capture("06-party-bottom")
	world._close_overlay()
	await get_tree().create_timer(0.15).timeout
	world._open_shop()
	await get_tree().create_timer(0.25).timeout
	_audit_fonts("07-shop")
	await _capture("07-shop")
	var shop_scroll := _find_first_scroll(world._active_overlay)
	if shop_scroll != null:
		shop_scroll.scroll_vertical = int(shop_scroll.get_v_scroll_bar().max_value)
		await get_tree().process_frame
		await get_tree().process_frame
		await _capture("07-shop-bottom")
		shop_scroll.scroll_vertical = 0
	world._close_overlay()
	await get_tree().create_timer(0.15).timeout
	world._open_prayer()
	await get_tree().create_timer(0.25).timeout
	_audit_fonts("08-prayer")
	await _capture("08-prayer")
	world._close_overlay()
	await get_tree().create_timer(0.15).timeout
	_main._show_confirm("重新开始？", "当前旅途会被舍弃，并从序章重新开始。", "确认重来", Callable())
	await get_tree().create_timer(0.25).timeout
	_audit_fonts("09-confirm")
	await _capture("09-confirm")
	_main._close_overlay()
	await get_tree().create_timer(0.15).timeout
	_main._play_cutscene("intro-gate")
	await get_tree().create_timer(0.25).timeout
	_audit_fonts("10-cutscene")
	await _capture("10-cutscene")
	_main._finish_cutscene()
	await get_tree().create_timer(0.15).timeout


func _audit_fonts(label: String) -> void:
	var render_scale := UILayout.window_to_viewport_scale(self)
	var min_label := 999.0
	var min_button := 999.0
	var min_label_path := ""
	var min_button_path := ""
	var offenders: Array[Dictionary] = []
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if not node is Control:
			continue
		var control := node as Control
		if not control.is_visible_in_tree():
			continue
		var control_scale := control.get_global_transform().get_scale().x
		if control_scale <= 0.001:
			continue
		if control is Button:
			var button_size := float(control.get_theme_font_size("font_size")) * control_scale * render_scale
			if button_size > 0.0:
				if button_size < min_button:
					min_button = button_size
					min_button_path = str(control.get_path())
				if button_size + 0.05 < float(UILayout.MIN_TITLE_FONT):
					offenders.append({
						"kind": "button_font",
						"px": button_size,
						"path": str(control.get_path()),
					})
			var physical_size := control.size * control_scale * render_scale
			if minf(physical_size.x, physical_size.y) + 0.05 < UILayout.MIN_TOUCH_SIZE:
				offenders.append({
					"kind": "touch_size",
					"px": minf(physical_size.x, physical_size.y),
					"path": "%s size=%s" % [str(control.get_path()), str(physical_size.round())],
				})
		elif control is Label and not (control as Label).text.is_empty():
			var label_size := float(control.get_theme_font_size("font_size")) * control_scale * render_scale
			if label_size > 0.0:
				if label_size < min_label:
					min_label = label_size
					min_label_path = str(control.get_path())
				if label_size + 0.05 < float(UILayout.MIN_BODY_FONT):
					offenders.append({
						"kind": "label",
						"px": label_size,
						"path": str(control.get_path()),
					})
		elif control is RichTextLabel:
			var rich_size := float(control.get_theme_font_size("normal_font_size")) * control_scale * render_scale
			if rich_size > 0.0:
				if rich_size < min_label:
					min_label = rich_size
					min_label_path = str(control.get_path())
				if rich_size + 0.05 < float(UILayout.MIN_BODY_FONT):
					offenders.append({
						"kind": "rich_text",
						"px": rich_size,
						"path": str(control.get_path()),
					})
	offenders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["px"]) < float(b["px"])
	)
	print("FONT_AUDIT %s label_min=%.2fpx path=%s button_min=%.2fpx path=%s target_body=%dpx target_button=%dpx offenders=%d" % [
		label,
		min_label,
		min_label_path,
		min_button,
		min_button_path,
		UILayout.MIN_BODY_FONT,
		UILayout.MIN_TITLE_FONT,
		offenders.size(),
	])
	for index in range(mini(12, offenders.size())):
		var offender: Dictionary = offenders[index]
		print("FONT_OFFENDER %s kind=%s px=%.2f path=%s" % [
			label,
			str(offender.get("kind", "")),
			float(offender.get("px", 0.0)),
			str(offender.get("path", "")),
		])


func _capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(_capture_dir.path_join(label + ".png"))
	var error := image.save_png(path)
	print("CAPTURE %s size=%s error=%d" % [path, str(image.get_size()), error])


func _find_first_scroll(node: Node) -> ScrollContainer:
	if node == null:
		return null
	for child in node.get_children():
		if child is ScrollContainer:
			return child as ScrollContainer
		var nested := _find_first_scroll(child)
		if nested != null:
			return nested
	return null


func _find_last_scroll(node: Node) -> ScrollContainer:
	if node == null:
		return null
	var found: ScrollContainer = null
	for child in node.get_children():
		if child is ScrollContainer:
			found = child as ScrollContainer
		var nested := _find_last_scroll(child)
		if nested != null:
			found = nested
	return found
