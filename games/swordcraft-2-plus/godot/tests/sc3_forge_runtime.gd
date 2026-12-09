extends SceneTree

const FORGE := preload("res://scripts/faithful/sc3_forge_runtime.gd")
const STATE := preload("res://scripts/faithful/sc3_companion_state.gd")
const LINK := preload("res://scripts/faithful/sc3_forge_native_link.gd")
const BRIDGE := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
const SESSION := preload("res://scripts/faithful/rom_session.gd")
const PANEL := preload("res://scripts/faithful/sc3_forge_panel.gd")
const GATE := preload("res://scripts/faithful/sc2_gameplay_gate.gd")
var failures: Array[String] = []
var assertions := 0
var native_checked := false


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures.append(message)
		push_error("SC3_FORGE_FAIL: " + message)


func _run() -> void:
	var workshop: RefCounted = FORGE.new().make_trial()
	var key := "sc3-1"
	var before: Dictionary = workshop.state.to_dict()
	var unsupported: Dictionary = workshop.perform("enhance", key, {"slots": [100, 255, 255], "art_id": 21, "effect_id": 255})
	check(not unsupported["ok"] and workshop.state.to_dict() == before, "Unmapped SC3 art is rejected before materials are consumed")
	var initial: Dictionary = workshop.get_instance(key)
	check(workshop.perform("enhance", key, {"slots": [100, 255, 255], "art_id": 255, "effect_id": 255})["ok"], "Enhance succeeds")
	check(workshop.state.material_count(100) == int(before["materials"]["100"]) - 1, "Enhancement consumes source material")
	check(workshop.get_instance(key)["displayed"][3] == int(initial["persistent"][3]) + 1, "Enhancement recalculates original material delta")
	check(FORGE.unpack_instance(str(workshop.state.weapons[key]["raw_sc3_payload_hex"]).hex_decode()) == workshop.get_instance(key), "Raw instance agrees after enhancement")
	var result: Dictionary = workshop.perform("remove", key)
	check(result["ok"], "Level6 removal succeeds")
	check(workshop.state.material_count(100) == int(before["materials"]["100"]), "Removal refunds material")
	check(workshop.get_instance(key)["art_id"] == 255 and workshop.get_instance(key)["effect_id"] == 255 and workshop.get_instance(key)["tec"] == 0, "Removal clears skill effect TEC")
	check(workshop.get_instance(key)["slots"] == [255, 255, 255], "Removal clears all slots")
	before = workshop.state.to_dict()
	check(not workshop.perform("sharpen", key, {"allocation": [1, 0, 0, 0]})["ok"], "Insufficient TEC fails")
	check(workshop.state.to_dict() == before, "Rejected sharpen leaves every field unchanged")
	for invalid in [{"slots": "bad"}, {"slots": [100.5, 255, 255]}, {"slots": [100, 255, 255], "art_id": "15"}]:
		check(not workshop.perform("enhance", key, invalid)["ok"], "Malformed fractional or string operation parameters rejected")
		check(workshop.state.to_dict() == before, "Malformed arguments leave companion unchanged")

	workshop = FORGE.new().make_trial()
	initial = workshop.get_instance(key)
	check(workshop.perform("sharpen", key, {"allocation": [0, 1, 0, 0]})["ok"], "TEC255 strongblade allocates chosen stat")
	check(workshop.get_instance(key)["persistent"][1] == int(initial["persistent"][1]) + 3 and workshop.get_instance(key)["tec"] == 0, "Strongblade permanence and TEC reset")
	workshop = FORGE.new().make_trial()
	# Skill/effect persistence is tested with exact bytes, independent of whether
	# this source weapon's default has either field populated.
	var custom: Dictionary = workshop.rules.construct(15)
	custom.merge({"tec": 255, "art_id": 42, "effect_id": 2, "byte_1b": 173}, true)
	result = workshop.import_payload(FORGE.pack_instance(custom), {"kind": "test_fixture"})
	var custom_key := str(result.get("weapon_key", ""))
	check(result["ok"], "Full source payload import")
	check(workshop.get_instance(custom_key)["byte_1b"] == 173, "Unknown source byte preserved")
	check(workshop.perform("dismantle", custom_key)["ok"], "Dismantle succeeds")
	var blank: Dictionary = workshop.get_instance(custom_key)
	check(blank["weapon_id"] == 240 and blank["art_id"] == 42 and blank["effect_id"] == 2, "Dismantle replaces same inventory entry with sword mold and keeps TEC255 skills")
	var ore_before: int = workshop.state.ore_count(50)
	var weapon_count: int = workshop.state.weapons.size()
	check(workshop.perform("reforge", custom_key, {"weapon_id": 0, "art_id": 42, "effect_id": 2})["ok"], "Reforge inherited mold")
	check(workshop.state.ore_count(50) == ore_before - 1 and workshop.state.weapons.size() == weapon_count and workshop.get_instance(custom_key)["weapon_id"] == 0, "Reforge consumes ore and replaces weapon in place")
	check(workshop.get_instance(custom_key)["art_id"] == 42, "Reforge honors chosen inherited skill")
	before = workshop.state.to_dict()
	check(not workshop.perform("reforge", custom_key, {"weapon_id": 40})["ok"], "Non-mold cross-class reforge rejects")
	check(workshop.state.to_dict() == before, "Rejected recipe leaves all inventories XP and weapons unchanged")
	var wide: Dictionary = workshop.rules.construct(1)
	wide["persistent"][3] = 511
	wide["displayed"][3] = 511
	wide["current_dur"] = 500
	wide["byte_1b"] = 219
	result = workshop.import_payload(FORGE.pack_instance(wide), {"kind": "test_fixture"})
	check(result["ok"] and workshop.get_instance(str(result["weapon_key"]))["current_dur"] == 500, "u16 SC3 durability survives companion import")
	var serialized: Dictionary = JSON.parse_string(JSON.stringify(workshop.state.to_dict()))
	var restored: RefCounted = FORGE.new()
	check(restored.import_companion(serialized)["ok"], "Workshop JSON roundtrip")
	check(restored.state.to_dict() == workshop.state.to_dict(), "Roundtrip preserves full workshop state")
	var corrupted := serialized.duplicate(true)
	corrupted["weapons"][key]["instance"]["tec"] = 999
	var validator: RefCounted = STATE.new()
	check(not validator.from_dict(corrupted), "Shared companion rejects malformed weapon even without runtime importer")
	corrupted = serialized.duplicate(true)
	corrupted["weapons"][key]["raw_sc3_payload_hex"] = "00".repeat(28)
	check(not validator.from_dict(corrupted), "Shared companion rejects raw/structured mismatch")
	corrupted = serialized.duplicate(true)
	corrupted["ores"]["100"] = 1
	check(not validator.from_dict(corrupted), "Ores and enhancement item namespaces remain separate")

	var xp_workshop: RefCounted = FORGE.new()
	var high_weapon: Dictionary = xp_workshop.rules.construct(39)
	result = xp_workshop.import_payload(FORGE.pack_instance(high_weapon), {"kind": "test_fixture"})
	var xp_key := str(result["weapon_key"])
	var expected_xp: int = xp_workshop.rules.xp_award("dismantle", 39, 0)
	result = xp_workshop.perform("dismantle", xp_key)
	check(result["ok"] and int(xp_workshop.progress(2)["xp"]) == expected_xp and int(xp_workshop.progress(2)["level"]) == 1, "Class XP award and original one-level advancement")

	await _native_and_bundle_tests()
	var panel: Control = PANEL.new(workshop)
	panel.is_trial = true
	root.add_child(panel)
	await process_frame
	check(panel.get("_weapon_list").item_count == workshop.state.weapons.size(), "Workshop UI exposes selectable instances")
	var weapon_list: ItemList = panel.get("_weapon_list")
	var all_weapon_icons := true
	for index in weapon_list.item_count:
		all_weapon_icons = all_weapon_icons and weapon_list.get_item_icon(index) != null
	check(all_weapon_icons, "Every workshop weapon row has a project icon")
	var material_selectors: Array = panel.get("_material_selectors")
	var all_material_icons := true
	for selector: OptionButton in material_selectors:
		for index in range(1, selector.item_count):
			all_material_icons = all_material_icons and selector.get_item_icon(index) != null
	check(all_material_icons, "Every enhancement material choice has an icon")
	check(_has_exact_label(panel, "锻冶工坊"), "Workshop uses its canonical player-facing title")
	check(not _has_label_containing(panel, "三代武器"), "Workshop removes developer-note title copy")
	for fragment in ["融合", "宿主", "补丁", "ROM", "RAM", "库存", "字段", "数据", "校验", "只读", "已接入"]:
		check(not _has_label_containing(panel, fragment), "Workshop omits implementation language: %s" % fragment)
	check((panel.get("_title_image") as TextureRect).custom_minimum_size == Vector2(128, 128), "Workshop preview uses a 4x integer pixel scale")
	check((panel.get("_current_image") as TextureRect).texture != null, "Workshop compares the current appearance against the enhancement preview")
	var enhance_button: Button = panel.get("_action_buttons")["enhance"]
	var dismantle_button: Button = panel.get("_action_buttons")["dismantle"]
	check((enhance_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == Color("e1b75f"), "Enhancement is the primary gold action")
	check((dismantle_button.get_theme_stylebox("normal") as StyleBoxFlat).border_color == Color("b7543b"), "Dismantle is visually marked as a destructive action")
	var arts_picker: OptionButton = panel.get("_art_select")
	var only_projected_arts := true
	for index in arts_picker.item_count:
		var art_id := arts_picker.get_item_id(index)
		only_projected_arts = only_projected_arts and (art_id == 255 or BRIDGE.supports_art_projection(art_id))
	check(only_projected_arts, "Art picker exposes only skills wired to native combat")
	check(not (panel.get("_effect_select") as OptionButton).visible, "Inactive passive-effect editing is not presented as a working battle feature")
	panel.set("_selected_key", key)
	panel.call("_apply", "dismantle")
	check(panel.get("_preview").text.is_empty(), "Dismantle clears the old enhancement preview")
	check(panel.get("_recipe_label").text.contains("模具"), "Mold recipe renders without converting null ore ID to int")
	panel.call("_apply", "reforge", {"weapon_id": 0})
	check(panel.get("_preview").text == "选择素材或必杀技以预览变化", "Reforge refreshes preview and prompts for enhancement material")
	check((panel.get("_action_buttons")["enhance"] as Button).disabled, "Enhance stays disabled until the weapon selection changes")
	var original_preview: Texture2D = panel.get("_title_image").texture
	var original_border: Color = (panel.get("_preview_frame").get_theme_stylebox("panel") as StyleBoxFlat).border_color
	panel.call("_select_material_option", panel.get("_material_selectors")[0], 100)
	panel.call("_update_candidates")
	await process_frame
	check(panel.get("_title_image").texture != original_preview, "Selecting an enhancement material changes the weapon preview")
	check((panel.get("_preview_frame").get_theme_stylebox("panel") as StyleBoxFlat).border_color != original_border, "Enhancement tint is visible on the preview frame")
	check(panel.get("_preview").text.contains("→"), "Enhancement preview shows current and resulting values")
	check(not (panel.get("_action_buttons")["enhance"] as Button).disabled, "Enhance becomes available after a valid change")
	root.size = Vector2i(800, 600)
	await process_frame
	check(not _is_descendant(panel.get("_title_label"), panel.get("_scroll")), "Workshop title stays outside the scrolling body")
	check(not _is_descendant(panel.get("_bottom"), panel.get("_scroll")), "Primary workshop actions stay visible below the scrolling body")
	panel.call("_enhance")
	await process_frame
	panel.call("_remove")
	await process_frame
	check(panel.get("_dialog").title == "解除强化", "Removing enhancement asks for confirmation")
	check(panel.get("_dialog").dialog_text.contains("已使用的素材会返还"), "Removal confirmation states what is returned")
	check(panel.get("_dialog").get_label().get_theme_color("font_color") == Color("fffdf5"), "Confirmation body keeps readable light text")
	check(panel.get("_dialog").get_label().get_theme_font_size("font_size") == 18, "Confirmation body uses the readable dialog font size")
	panel.get("_dialog").hide()
	panel.is_trial = false
	panel.call("_exchange")
	await process_frame
	var exchange_dialog: ConfirmationDialog = panel.get("_dialog")
	var total_label := _find_label_containing(exchange_dialog, "合计")
	check(exchange_dialog.title == "补充强化素材", "Material exchange uses its player-facing title")
	check(exchange_dialog.size.y <= 272.0, "Material exchange keeps a compact popup height")
	check(total_label != null and total_label.get_theme_color("font_color") == Color("fffdf5"), "Material exchange total uses readable light text")
	check(SESSION.HELP_FULL.contains("F3 道具与饰品"), "Help bar uses the same inventory name as the menu")
	panel.call("_select_material_option", panel.get("_material_selectors")[0], 104)
	panel.call("_update_candidates")
	await process_frame
	check((panel.get("_preview") as Label).text.contains("攻击"), "Attack-only enhancement preview survives later unchanged stats")
	panel.call("_sharpen")
	await process_frame
	check(panel.get("_dialog") != null, "Strongblade allocation dialog opens")
	panel.queue_free()
	await process_frame
	var empty_panel: Control = PANEL.new(FORGE.new())
	root.add_child(empty_panel)
	await process_frame
	check(not (empty_panel.get("_weapon_list") as ItemList).visible, "Empty workshop hides the empty list")
	check((empty_panel.get("_empty_card") as PanelContainer).visible, "Empty workshop shows a dedicated message card")
	check(not (empty_panel.get("_right_column") as VBoxContainer).visible, "Empty workshop hides the unused preview column")
	check(not (empty_panel.get("_bottom") as HFlowContainer).visible, "Empty workshop hides disabled operations")
	check((empty_panel.get("_panel") as PanelContainer).size.y <= 272.0, "Empty workshop collapses to a concise message card")
	empty_panel.queue_free()
	await process_frame
	if failures.is_empty():
		var native := str(native_checked).to_lower()
		print("SC3_FORGE_RUNTIME_PASS assertions=%d transactions=true native_root_crc=%s rollback=%s bundle=%s ui=true" % [assertions, native, native, native])
	quit(0 if failures.is_empty() else 1)


func _has_exact_label(node: Node, expected: String) -> bool:
	if node is Label and (node as Label).text == expected:
		return true
	for child in node.get_children():
		if _has_exact_label(child, expected):
			return true
	return false


func _has_label_containing(node: Node, fragment: String) -> bool:
	if node is Label and (node as Label).text.contains(fragment):
		return true
	for child in node.get_children():
		if _has_label_containing(child, fragment):
			return true
	return false


func _find_label_containing(node: Node, fragment: String) -> Label:
	if node is Label and (node as Label).text.contains(fragment):
		return node as Label
	for child in node.get_children():
		var found := _find_label_containing(child, fragment)
		if found != null:
			return found
	return null


func _is_descendant(node: Node, ancestor: Node) -> bool:
	var current := node.get_parent()
	while current != null:
		if current == ancestor:
			return true
		current = current.get_parent()
	return false


func _native_and_bundle_tests() -> void:
	if not ClassDB.class_exists("GbaCore") or not FileAccess.file_exists("res://../.tools/sc2-original.gba"):
		print("SC3_FORGE_NATIVE_SKIPPED no local ROM or GbaCore")
		return
	var rom := FileAccess.get_file_as_bytes("res://../.tools/sc2-original.gba")
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sc3_patch.json"))
	rom.resize(int(manifest["append_base"]))
	rom.append_array(str(manifest["append_hex"]).hex_decode())
	for change: Dictionary in manifest["writes"]:
		var bytes := str(change["after"]).hex_decode()
		for index in bytes.size():
			rom[int(change["offset"]) + index] = bytes[index]
	var core: RefCounted = ClassDB.instantiate("GbaCore")
	var folder := "/tmp/sc3-forge-runtime-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(folder)
	var error: String = core.open(ProjectSettings.globalize_path("res://native/bin/mgba_libretro.dylib"), rom, "test.gba", folder)
	check(error.is_empty(), "Real native core opens valid local ROM")
	if not error.is_empty():
		return
	core.run_frames(0, 1)
	var fixtures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/sc2_inventory_projection.json"))
	var root_bytes: PackedByteArray = str(fixtures["cases"][0]["before_hex"]).hex_decode()
	root_bytes[BRIDGE.BAG_OFFSET + 50] = 2
	root_bytes[BRIDGE.WEAPONS_OFFSET + 5] = 17
	root_bytes.encode_u32(0x58c, 500)
	var pointer := PackedByteArray()
	pointer.resize(4)
	pointer.encode_u32(0, BRIDGE.ROOT_DEFAULT)
	var free_field := PackedByteArray()
	free_field.resize(GATE.GROUPS_SIZE)
	free_field[0] = 1
	free_field[GATE.FIRST_TASK] = 8
	free_field.encode_u16(GATE.FIRST_TASK + 2, 1)
	check(core.apply_memory_transaction([
		{"address": BRIDGE.ROOT_POINTER, "before": core.read_memory(BRIDGE.ROOT_POINTER, 4), "after": pointer},
		{"address": BRIDGE.ROOT_DEFAULT, "before": core.read_memory(BRIDGE.ROOT_DEFAULT, BRIDGE.ROOT_SIZE), "after": root_bytes},
		{"address": GATE.GROUPS_ADDRESS, "before": core.read_memory(GATE.GROUPS_ADDRESS, GATE.GROUPS_SIZE), "after": free_field},
	]), "Controlled test fixture installs with checked native transaction")
	var bridge: RefCounted = BRIDGE.new(core)
	var link: RefCounted = LINK.new(bridge, rom, func() -> bool: return true)
	var workshop: RefCounted = FORGE.new()
	check(link.sync(workshop)["ok"], "Claim existing original inventory")
	check(workshop.state.weapons.size() == 1 and workshop.state.ore_count(50) == 2, "Claims only real weapon and verified native ore")
	var key: String = workshop.state.selected_weapon_id
	check(workshop.get_instance(key)["tec"] == 17, "Initial native TEC comes from verified record+5")
	workshop.native_link = link
	workshop.state.progression["2"] = {"level": 6, "xp": 130}
	# The original battle commit updates these two fields. Both remain the same
	# weapon identity, but a mutation must reject an unsynchronized snapshot.
	var battle_snapshot: Dictionary = bridge.snapshot()
	var battle_bytes: PackedByteArray = battle_snapshot["bytes"].duplicate()
	battle_bytes[BRIDGE.WEAPONS_OFFSET + 5] = 255
	battle_bytes[BRIDGE.WEAPONS_OFFSET + 2] = maxi(0, int(battle_bytes[BRIDGE.WEAPONS_OFFSET + 2]) - 1)
	check(bridge.commit(battle_snapshot, battle_bytes), "Install original battle commit result in isolated fixture")
	var stale_companion: Dictionary = workshop.state.to_dict()
	check(not workshop.perform("dismantle", key)["ok"] and workshop.state.to_dict() == stale_companion, "Stale TEC and DUR reject transaction instead of overwriting battle growth")
	check(link.sync(workshop)["ok"] and workshop.state.weapons.size() == 1, "Battle TEC change retains the same claimed weapon")
	check(workshop.get_instance(key)["tec"] == 255 and workshop.state.selected_weapon_id == key, "Native TEC255 synchronizes into selected SC3 instance")
	var sharpen_before: Dictionary = workshop.get_instance(key).duplicate(true)
	check(workshop.perform("sharpen", key, {"allocation": [0, 1, 0, 0]})["ok"], "Native-grown TEC unlocks SC3 strongblade")
	check(workshop.get_instance(key)["persistent"][1] == int(sharpen_before["persistent"][1]) + 3, "Strongblade spends allocation using SC3 permanence rule")
	check(workshop.get_instance(key)["tec"] == 0 and bridge.weapon_list(bridge.snapshot())[0]["record"][5] == 0, "Strongblade atomically clears companion and native TEC")
	check(link.sync(workshop)["ok"] and workshop.get_instance(key)["tec"] == 0, "Reopening cannot restore spent native TEC")
	var gold_before: int = bridge.native_gold(bridge.snapshot())
	var exchange: Dictionary = workshop.exchange_material(100, 2)
	check(exchange["ok"] and int(exchange["gold_delta"]) == -20, "Disclosed fusion exchange uses source sell price")
	check(workshop.state.material_count(100) == 2 and bridge.native_gold(bridge.snapshot()) == gold_before - 20, "Exchange atomically debits native gold and credits material")
	check(core.read_memory(BRIDGE.ROOT_CRC, 2).decode_u16(0) == BRIDGE.crc16(bridge.snapshot()["bytes"]), "Exchange updates native root CRC")
	var exchange_before: Dictionary = workshop.state.to_dict()
	var exchange_native: Dictionary = bridge.snapshot()
	for pair in [[100, 0], [100, 100], [100, 98], [147, 1], [99, 1]]:
		check(not workshop.exchange_material(pair[0], pair[1])["ok"], "Invalid overflow or unaffordable exchange rejected")
		check(workshop.state.to_dict() == exchange_before and bridge.snapshot() == exchange_native, "Rejected exchange leaves native gold and all companion fields unchanged")
	var companion_before: Dictionary = workshop.state.to_dict()
	var native_before: Dictionary = bridge.snapshot()
	link.write_gate = Callable()
	check(not workshop.perform("enhance", key, {"slots": [100, 255, 255]})["ok"], "Unproven scene gate blocks mutation")
	check(workshop.state.to_dict() == companion_before and bridge.snapshot() == native_before, "Denied scene leaves both native and companion unchanged")
	link.write_gate = func() -> bool: return true
	check(workshop.perform("enhance", key, {"slots": [100, 255, 255]})["ok"], "Native enhancement transaction succeeds")
	var after: Dictionary = bridge.snapshot()
	var native_row: Dictionary = bridge.weapon_list(after)[0]
	check(native_row["displayed"] == workshop.get_instance(key)["displayed"] and native_row["persistent"] == native_row["displayed"], "Projected effective/base stats match source calculation")
	check(native_row["native_materials"] == [255, 255, 255], "Native slots cleared to avoid applying material twice")
	check(after["bytes"].decode_u16(0x16) == int(after["bytes"].decode_u16(0x1e)) + int(native_row["displayed"][0]), "Equipped weapon cache updates")
	check(core.read_memory(BRIDGE.ROOT_CRC, 2).decode_u16(0) == BRIDGE.crc16(after["bytes"]), "Native root CRC commits with weapon")
	check(workshop.perform("remove", key)["ok"], "Native removal transaction succeeds")
	check(workshop.exchange_material(128, 1)["ok"], "Player can obtain the native-exposed DUR allocation recipe material with gold")
	check(workshop.perform("enhance", key, {"slots": [128, 255, 255], "art_id": 42, "effect_id": 255})["ok"],
		"Forged DUR allocation skill commits through the native inventory transaction")
	after = bridge.snapshot()
	native_row = bridge.weapon_list(after)[0]
	check(int(native_row["native_art"]) == 28, "DUR allocation projects to its verified native combat action slot")
	check(workshop.get_instance(key)["art_id"] == 42, "Authoritative SC3 weapon instance retains DUR allocation")
	check(workshop.perform("remove", key)["ok"], "DUR allocation can be removed before dismantling")
	check(workshop.perform("dismantle", key)["ok"], "Native dismantle transaction succeeds")
	after = bridge.snapshot()
	check(bridge.weapon_list(after)[0]["native_id"] == 200 and int(after["bytes"][0x34]) == 255, "Mold replaces same slot and automatically unequips")
	check(workshop.perform("reforge", key, {"weapon_id": 0})["ok"], "Native reforge transaction succeeds")
	after = bridge.snapshot()
	check(bridge.weapon_list(after)[0]["native_id"] == 0 and bridge.material_count(after, 50) == 1 and workshop.state.ore_count(50) == 1, "Native recipe consumes matching ore exactly once and replaces mold")
	companion_before = workshop.state.to_dict()
	native_before = bridge.snapshot()
	# Simulate a race between detached validation and native commit: a second
	# gate evaluation fails. Both stores must remain at their exact before state.
	var gate_calls := [0]
	link.write_gate = func() -> bool:
		gate_calls[0] += 1
		return gate_calls[0] == 1
	check(not workshop.perform("dismantle", key)["ok"], "Commit gate failure rejects prepared transaction")
	check(workshop.state.to_dict() == companion_before and bridge.snapshot() == native_before, "Commit failure preserves source inventory XP and native bytes")
	link.write_gate = func() -> bool: return true
	check(link.sync(workshop)["ok"] and workshop.state.weapons.size() == 1, "Reopen recognizes existing native ownership without duplication")

	var session: Control = SESSION.new()
	session.core = core
	session.companion = workshop.state
	session.mode = "sc3"
	var native_state: PackedByteArray = core.save_state()
	var bundle: PackedByteArray = session._encode_state_bundle(native_state)
	var saved_companion: Dictionary = workshop.state.to_dict()
	workshop.state.clear()
	core.run_frames(0, 1)
	check(session._restore_state_bundle(bundle), "Paired quick bundle restores real emulator state and sidecar")
	check(session.companion.to_dict() == saved_companion and bridge.snapshot() == native_before, "Quick bundle restores native inventory and all SC3 fields together")
	var corrupt := bundle.duplicate()
	corrupt[corrupt.size() - 1] ^= 1
	check(not session._restore_state_bundle(corrupt), "Corrupt native payload rejected before mutation")
	check(session.companion.to_dict() == saved_companion, "Rejected bundle preserves companion")
	session.core = null
	session.free()
	core.close()
	native_checked = true
