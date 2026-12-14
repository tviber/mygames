extends Node

const MAIN = preload("res://scenes/main.tscn")
const BATTLE = preload("res://scenes/battle.tscn")
const SHOP = preload("res://scripts/exploration/shop_overlay.gd")
const NPC_SERVICE = preload("res://scripts/exploration/npc_service_overlay.gd")

var _failures: Array[String] = []
var _main: Node
var _world: Node


func _ready() -> void:
	var profile := OS.get_environment("DEMON_CASTLE_TEST_PROFILE")
	var project_name := str(ProjectSettings.get_setting("application/config/name", ""))
	if profile.is_empty() or project_name != profile or not profile.begins_with("DCRegression-"):
		push_error("Run issue_2_regression through tests/run_issue_2_regression.sh; it writes save files.")
		get_tree().quit(2)
		return
	get_tree().create_timer(25.0).timeout.connect(_watchdog)
	_slot_isolation()
	GameState.new_game()
	_main = MAIN.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_main._start_world()
	await get_tree().process_frame
	_world = _main.world
	if _world == null:
		_check(false, "main did not create an exploration world")
	else:
		await _doors()
		await _hut_variant()
		await _map_and_world_input()
		await _source_variant_scenes()
	await _services()
	await _secret_book_gate()
	await _battle_target()
	if _failures.is_empty():
		print("ISSUE_2_REGRESSION_OK")
	else:
		for failure in _failures:
			push_error("ISSUE_2_REGRESSION_FAIL: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _slot_isolation() -> void:
	for slot in range(3):
		GameState.delete_slot(slot)
	GameState.new_game()
	var old_path := "user://blood_summon_save.json"
	_check(GameState.slot_path(0) == old_path, "slot 0 no longer uses legacy path")
	for slot in range(3):
		GameState.gold = 101 + slot
		GameState.play_seconds = 41.0 + slot
		if slot == 1:
			GameState.start_mission("1")
		if slot == 2:
			GameState.complete_mission("1")
		_check(GameState.save_slot(slot), "could not write test slot %d" % slot)
	for slot in range(3):
		var summary := GameState.slot_summary(slot)
		_check(bool(summary.get("exists", false)) and int(summary.get("gold", -1)) == 101 + slot, "wrong summary for slot %d" % slot)
		_check(not str(summary.get("room_name", "")).is_empty() and not summary.get("heroes", []).is_empty(), "slot %d lacks room and hero metadata" % slot)
		_check(float(summary.get("play_seconds", 0.0)) == 41.0 + slot, "slot %d lacks play time" % slot)
		_check(GameState.load_slot(slot) and GameState.current_slot == slot, "loading slot %d did not select it" % slot)
		_check(GameState.mission_state("1") == slot, "slot %d shared mission state with another slot" % slot)
	_check(GameState.load_slot(1), "selecting slot 1 for autosave failed")
	GameState.gold = 225
	_check(GameState.save_game(), "autosave of selected slot failed")
	_check(GameState.slot_summary(0).get("gold") == 101 and GameState.slot_summary(2).get("gold") == 103, "autosave overwrote an inactive slot")
	_check(GameState.slot_summary(1).get("gold") == 225, "autosave missed the selected slot")
	var corrupt := FileAccess.open(GameState.slot_path(1), FileAccess.WRITE)
	if corrupt != null:
		corrupt.store_string("{corrupt}")
		corrupt.close()
		_check(GameState.load_slot(1) and GameState.gold == 102, "corrupt slot did not recover its own backup")
	else:
		_check(false, "couldn't simulate corruption")
	var truncated := FileAccess.open(GameState.slot_path(1), FileAccess.WRITE)
	if truncated != null:
		truncated.store_string('{"version":3,"party":{"kong":{}}}')
		truncated.close()
		_check(bool(GameState.slot_summary(1).get("recovered", false)),
			"syntactically valid but truncated v3 did not report backup recovery")
		_check(GameState.load_slot(1) and GameState.gold == 102 and GameState.party["kong"].has("hp"),
			"truncated v3 was accepted instead of recovering the intact backup")
	else:
		_check(false, "could not exercise truncated v3 recovery")

	GameState.delete_slot(1)
	_check(not GameState.load_slot(1) and not bool(GameState.slot_summary(1).get("exists")), "deleted slot still loads")
	_check(GameState.load_slot(0) and GameState.gold == 101 and GameState.any_slot_saved(), "deleting slot 1 affected its neighbor")


func _lock_fixture(flag: String) -> Dictionary:
	# The flag and original trigger are fixed provenance. Derive the runtime
	# tile from that record so room renames don't create unrelated test failures.
	var rooms: Dictionary = DataDB.rooms_walk
	for id in rooms:
		var room_data: Dictionary = DataDB.room(str(id))
		for exit in room_data.get("exits", []):
			if str(exit.get("unlock", {}).get("flag", "")) == flag:
				return {"room": str(id), "exit": exit}
	return {}


func _doors() -> void:
	var wood_key := str(DataDB.original_item_target(20).get("target_id", ""))
	var cross := str(DataDB.original_item_target(38).get("target_id", ""))
	_check(not wood_key.is_empty() and not cross.is_empty(), "original wood key and cross did not resolve")
	for trigger in [14, 9]:
		var flag := "door-wood-%d" % trigger
		var fixture := _lock_fixture(flag)
		if fixture.is_empty():
			_check(false, "no world exit for " + flag)
			continue
		var door: Dictionary = fixture["exit"]
		await _stand_at_lock(str(fixture["room"]), door)
		if trigger == 14:
			GameState.inventory.erase(wood_key)
			var before: Dictionary = GameState.flags.duplicate(true)
			var bag: Dictionary = GameState.inventory.duplicate(true)
			_check(not _step_into_lock(door), "wood door opened without its key")
			_check(GameState.flags == before and GameState.inventory == bag, "blocked door changed flags or inventory")
			GameState.inventory[wood_key] = 1
		await _open_door(door, "木门已打开。")
		_check(_step_into_lock(door), "wood key failed at " + flag)
		_check(bool(GameState.flags.get(flag, false)) and GameState.item_count(wood_key) == 1, "wood lock did not persist or consumed reusable key")
		await _settle_world()
	if GameState.save_game() and GameState.load_game():
		_check(bool(GameState.flags.get("door-wood-14", false)) and bool(GameState.flags.get("door-wood-9", false)), "wood door flags did not survive reload")
	else:
		_check(false, "could not round-trip door flags")
	var fixture := _lock_fixture("door-cross-66")
	if fixture.is_empty():
		_check(false, "no world exit for door-cross-66")
		return
	var door: Dictionary = fixture["exit"]
	await _stand_at_lock(str(fixture["room"]), door)
	GameState.inventory.erase(cross)
	var before: Dictionary = GameState.flags.duplicate(true)
	_check(not _step_into_lock(door) and GameState.flags == before, "cross door opened or set flags without a cross")
	GameState.inventory[cross] = 1
	var invalid := door.duplicate(true)
	invalid["arrival_tile"] = [-1, -1]
	_check(not _world._portal_passable(invalid) and GameState.item_count(cross) == 1 and GameState.flags == before,
		"bad destination consumed the cross or changed flags")
	await _open_door(door, "封印已解除。")
	_check(_step_into_lock(door) and GameState.item_count(cross) == 0 and bool(GameState.flags.get("door-cross-66", false)), "cross door did not consume exactly one cross and persist its trigger")
	await _settle_world()
	_check(GameState.save_game() and GameState.load_game(), "couldn't round-trip cross door")
	await _stand_at_lock(str(fixture["room"]), door)
	_check(_step_into_lock(door) and GameState.item_count(cross) == 0, "saved cross door required another cross")
	await _settle_world()

	# The tower gate fills two walkable cells, including the approach from above.
	GameState.inventory.erase("bone-key")
	_world._activate_room("orig-32", Vector2i(8, 9), "down", false, false, false, false)
	await get_tree().process_frame
	_world._try_step("down")
	_check(not _world._moving and _world._marker_layer.has_node("door-iron-6"), "tower gate missing on reverse approach")
	_world._activate_room("orig-32", Vector2i(8, 12), "up", false, false, false, false)
	await get_tree().process_frame
	_world._try_step("up")
	_check(not _world._moving, "tower gate did not stop the forward approach")
	GameState.inventory["bone-key"] = 1
	_world._try_step("up")
	_check(GameState.player_tile == Vector2i(8, 12) and _world._hud.is_message_open()
		and _world._hud._message_body.text == "铁门已打开。", "internal gate skipped opening dialog")
	_world._hud.close_message()
	_check(_world._transitioning, "tower gate lost its animation after rebuilding markers")
	await _settle_world()
	_world._try_step("up")
	await _settle_world()
	_check(GameState.player_tile == Vector2i(8, 11) and GameState.item_count("bone-key") == 1
		and not _world._marker_layer.has_node("door-iron-6"), "internal gate remained blocked or consumed key")

	var time_fixture := _lock_fixture("door-magic-83")
	_check(not time_fixture.is_empty(), "late original magic door missing")
	if not time_fixture.is_empty():
		var late_door: Dictionary = time_fixture["exit"]
		var into: Array = late_door.get("tile", [-1, -1])
		var target := Vector2i(int(into[0]), int(into[1]))
		var original_magic := str(DataDB.original_item_target(22).get("target_id", ""))
		GameState.inventory[original_magic] = 1
		await _stand_at_lock(str(time_fixture["room"]), late_door)
		_check(_world._is_tile_walkable_in(_world.room, target),
			"a blocking prop still covers the Time Gate magic door")
		await _open_door(late_door, "魔法门已打开。")
		_world._try_step(str(late_door.get("direction", "up")))
		await get_tree().create_timer(0.65).timeout
		await _settle_world()
		_check(_world.current_room_id == "orig-71" and GameState.item_count(original_magic) == 1,
			"physically crossing the scene-108 magic door failed or consumed the key")


func _open_door(door: Dictionary, message: String) -> void:
	var origin := GameState.current_room
	var approach := GameState.player_tile
	var steps := GameState.steps_taken
	var flag := str(door["unlock"]["flag"])
	var direction: String = _world._exit_step_direction(door)
	var action := "move_" + direction
	Input.action_press(action)
	_world._try_step(direction, true)
	_check(_world._hud.is_message_open() and _world._hud._message_body.text == message, "wrong door dialog: " + flag)
	_check(not _world._moving and not _world._transitioning and not _step_into_lock(door), "early crossing: " + flag)
	_world._hud.close_message(true)
	_check(_world._transitioning and not _world._can_accept_world_input(), "missing opening animation: " + flag)
	await _settle_world()
	await get_tree().process_frame
	_check(not _world._moving and origin == GameState.current_room and approach == GameState.player_tile and steps == GameState.steps_taken,
		"holding the direction crossed the newly opened door: " + flag)
	_check(not _world._marker_layer.has_node(flag), "open door still visible: " + flag)
	Input.action_release(action)
	await get_tree().process_frame


func _stand_at_lock(room_id: String, door: Dictionary) -> void:
	var raw: Array = door.get("spawn_tile", [-1, -1])
	_world._activate_room(room_id, Vector2i(int(raw[0]), int(raw[1])), "down", false, false, false, false)
	await get_tree().process_frame
	await _settle_world()


func _step_into_lock(door: Dictionary) -> bool:
	var raw: Array = door.get("tile", [-1, -1])
	return bool(_world._handle_exit_at(Vector2i(int(raw[0]), int(raw[1])), _world._exit_step_direction(door)))


func _settle_world() -> void:
	for _i in range(40):
		if _world._can_accept_world_input():
			return
		if not _main.cutscene_lines.is_empty():
			_main._finish_cutscene()
		await get_tree().create_timer(0.05).timeout


func _hut_variant() -> void:
	_check(DataDB.room("orig-104").is_empty() and DataDB.room("orig-107").is_empty(), "shop scene variants became duplicate physical rooms")
	_world._activate_room("clock-bridge", Vector2i(-1, -1), "north", false, false, false, false)
	var variant_door: Dictionary = {}
	for raw in _world.room.get("exits", []):
		if int(raw.get("target_scene", -1)) == 104:
			variant_door = raw
			break
	if variant_door.is_empty():
		_check(false, "clock bridge lost the original entrance to hut scene 104")
		return
	await _stand_at_lock("clock-bridge", variant_door)
	if not _step_into_lock(variant_door):
		_check(false, "clock bridge could not enter hut scene 104")
		return
	await _settle_world()
	_check(_world.current_room_id == "orig-50", "hut scene 104 did not use the shared physical room")
	if not DataDB.has_method("active_scene_for_room"):
		_check(false, "runtime cannot query the active hut variant")
		return
	_check(int(DataDB.call("active_scene_for_room", "orig-50")) == 104, "clock bridge arrival did not activate the original 104 scene")
	var purchases: Dictionary = DataDB.shop_stock_for_room("orig-50", 104, "scene-104-potions")
	var early: Dictionary = DataDB.shop_stock_for_room("orig-50", 50, "scene-50-potions")
	var large_potion := str(DataDB.original_item_target(7).get("target_id", ""))
	_check(not large_potion.is_empty() and large_potion in purchases.get("items", []) and not large_potion in early.get("items", []), "hut variant 104 stock leaked into the early scene 50 stock")
	_check(GameState.save_game() and GameState.load_game() and int(DataDB.call("active_scene_for_room", "orig-50")) == 104, "hut scene variant did not survive reload")


func _map_and_world_input() -> void:
	await _settle_world()
	_world._open_map()
	await get_tree().process_frame
	var map_overlay: Variant = _world._active_overlay
	if not (map_overlay is Control) or not map_overlay.has_method("handle_back"):
		_check(false, "exploration did not open MapScreen")
		return
	_check(not _world._can_accept_world_input(), "opening map leaked input to world")
	map_overlay.handle_back()
	await get_tree().process_frame
	_check(_world._can_accept_world_input(), "closing map did not restore exploration controls")
	_world.set_world_paused(true)
	get_node("/root/MapScreen").call("open_map", _world, _world.current_room_id)
	await get_tree().process_frame
	var nested: Variant = _world._active_overlay
	if nested != null and nested.has_method("handle_back"):
		nested.handle_back()
		await get_tree().process_frame
	_check(_world._paused and not _world._can_accept_world_input(), "map closure incorrectly unpaused an already-paused world")
	_world.set_world_paused(false)


func _source_variant_scenes() -> void:
	for scene in [113, 114, 115]:
		GameState.new_game()
		_world._activate_room("orig-74", Vector2i(-1, -1), "down", false, false, false, false, scene)
		var variant: Dictionary = DataDB.room("orig-74")
		var dread_count := 0
		var dragon_count := 0
		var book_ids: Array[String] = []
		for raw in variant.get("interactables", []):
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			if str(item.get("encounter", "")) == "event-dread-lord":
				dread_count += 1
			if str(item.get("id", "")) == "time-gate-dragon-knight":
				dragon_count += 1
			var chest_value: Variant = item.get("chest", {})
			if chest_value is Dictionary:
				var loot: Dictionary = chest_value.get("loot", {})
				var items: Dictionary = loot.get("items", {})
				for book_id in items:
					book_ids.append(str(book_id))
		var event: Dictionary = variant.get("event", {})
		match scene:
			113:
				_check(dread_count == 5 and dragon_count == 0 and event.is_empty(),
					"scene 113 should show five Dread Lords and no later guardian")
			114:
				_check(dread_count == 0 and dragon_count == 0 and str(event.get("flag", "")) == "timeGateDukeDefeated",
					"scene 114 should show only the duke boss event")
				_check(book_ids.has("orig-book-27") and book_ids.has("orig-book-28"),
					"scene 114 lost its variant magic-book chests")
			115:
				_check(dread_count == 0 and dragon_count == 1 and event.is_empty(),
					"scene 115 should show the dragon without the duke event")
				_check(book_ids.has("orig-book-29") and book_ids.has("orig-book-30"),
					"scene 115 lost its variant magic-book chests")


func _services() -> void:
	GameState.new_game()
	_world._activate_room("orig-50", Vector2i(-1, -1), "down", false, false, false, false, 50)
	for exact_tile in [Vector2i(5, 4), Vector2i(6, 4)]:
		var match: Dictionary = _world._interaction_at(exact_tile)
		_check(match.get("tile", Vector2i(-1, -1)) == exact_tile and match.get("type") == "npc",
			"an adjacent service intercepted the exact tile " + str(exact_tile))
	var director := get_node_or_null("/root/MissionDirector")
	if director == null:
		_check(false, "MissionDirector not registered")
	else:
		_world._activate_room("gate-hall", Vector2i(-1, -1), "down", false, false, false, false)
		_check(GameState.mission_state("1") == 1, "scene 7 did not start the fairy mission")
		_world._activate_room("catacomb-ossuary", Vector2i(-1, -1), "down", false, false, false, false)
		var before: Dictionary = GameState.missions.duplicate(true)
		var cancelled: Dictionary = director.call("commit_npc", "npc-s015-01", -1)
		_check(not bool(cancelled.get("ok", false)) and GameState.missions == before, "cancelled fairy choice changed missions")
		var result: Dictionary = director.call("commit_npc", "npc-s015-01", 0)
		_check(bool(result.get("ok", false)) and GameState.mission_state("1") == 2 and GameState.mission_state("2") == 1, "one fairy choice did not complete mission 1 and start mission 2 together")
		var wood_key := str(DataDB.original_item_target(20).get("target_id", ""))
		_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false)
		_check(not wood_key.is_empty() and GameState.item_count(wood_key) == 1, "scene 25 did not grant the original wood key after the escort")
		_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false)
		_check(GameState.item_count(wood_key) == 1, "reentering scene 25 duplicated the wood key")
		_check_upgrade(director)
		_check_synthesis(director)
		_world._activate_room("orig-50", Vector2i(-1, -1), "down", false, false, false, false, 50)
		GameState.gold = 321
		var save_result: Dictionary = director.call("commit_npc", "npc-s050-00", 0)
		_check(bool(save_result.get("ok", false)) and int(GameState.slot_summary(GameState.current_slot).get("gold", -1)) == 321,
			"save fairy script option did not write the active save slot")
		_world._activate_room("orig-40", Vector2i(-1, -1), "down", false, false, false, false, 40)
		var ice_book := str(DataDB.original_item_target(28).get("target_id", ""))
		GameState.inventory.erase(ice_book)
		var book_result: Dictionary = director.call("commit_npc", "npc-s040-04", 0)
		_check(bool(book_result.get("ok", false)) and GameState.item_count(ice_book) == 1,
			"original scene 40 ice-book source was not connected to an NPC service")
		var intro := NPC_SERVICE.new()
		GameState.flags.erase("original-event-12")
		var escort: Dictionary = DataDB.original_npc("npc-s015-01")
		_check("你们可以把我安全送回去吗" in str(intro.call("_intro_text", escort)),
			"guarded escort request is missing from the fairy introduction")
		GameState.flags["original-event-13"] = true
		var librarian: Dictionary = DataDB.original_npc("npc-s025-02")
		var library_intro := str(intro.call("_intro_text", librarian))
		_check("长桌子" in library_intro and not "同伴不见了" in library_intro,
			"guarded rescued-library hint is missing from the fairy introduction")
		intro.free()
		GameState.new_game()
		GameState.flags["original-event-12"] = true
		_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false, 25)
		_check(_world._hud.is_message_open() and "谢谢你们送我回来" in _world._hud._message_body.text,
			"mission and reward text from the library entry script was discarded")
		_world._hud.close_message(false)
		if _world._hud._toast_tween != null and _world._hud._toast_tween.is_valid():
			_world._hud._toast_tween.kill()
		_world._hud._toast_queue.clear()
		_world._hud._toast_showing = false
		_world._hud._toast_panel.visible = false
		_world._hud.show_toast("toast one", "gold", 0.8)
		_world._hud.show_toast("toast two", "rose", 0.8)
		await get_tree().create_timer(0.4).timeout
		_check(_world._hud._toast_label.text == "toast one", "queued toast replaced the active message")
		await get_tree().create_timer(0.85).timeout
		_check(_world._hud._toast_label.text == "toast two" and _world._hud._toast_showing,
			"queued toast was not shown after the active message")
	_check_shop()


func _secret_book_gate() -> void:
	GameState.new_game()
	_world._activate_room("gallery-portrait-hall", Vector2i(-1, -1), "down", false, false, false, false, 25)
	var door: Dictionary = {}
	for raw in _world.room.get("exits", []):
		if raw is Dictionary and str(raw.get("room", "")) == "gallery-sanctum":
			door = raw
			break
	if door.is_empty():
		_check(false, "library secret-room exit is missing")
		return
	var director := get_node_or_null("/root/MissionDirector")
	var book_id := str(DataDB.original_item_target(39).get("target_id", ""))
	var tile: Array = door.get("tile", [-1, -1])
	var target := Vector2i(int(tile[0]), int(tile[1]))
	_world.player_tile = Vector2i(17, 7)
	_check(not _world._handle_exit_at(target, _world._exit_step_direction(door)) and GameState.current_room == "gallery-portrait-hall",
		"library secret room opened before returning the alchemy book")
	GameState.inventory[book_id] = 1
	var result: Dictionary = director.call("commit_npc", "npc-s025-06", 0)
	_check(bool(result.get("ok", false)) and GameState.flags.get("original-event-80", false) and GameState.item_count(book_id) == 0,
		"returning the alchemy book did not trigger the shelf secret")
	_world.player_tile = Vector2i(17, 7)
	_check(_world._handle_exit_at(target, _world._exit_step_direction(door)),
		"library secret room stayed locked after the shelf event")
	await _settle_world()
	_check(GameState.current_room == "gallery-sanctum", "opened secret door did not enter the hidden room")


func _check_upgrade(director: Node) -> void:
	var from_id := str(DataDB.original_item_target(54).get("target_id", ""))
	var to_id := str(DataDB.original_item_target(55).get("target_id", ""))
	var crystal_id := str(DataDB.original_item_target(23).get("target_id", ""))
	if from_id.is_empty() or to_id.is_empty() or crystal_id.is_empty():
		_check(false, "original enhancement ingredients/output did not resolve")
		return
	GameState.equipment_bag[from_id] = 1
	GameState.inventory[crystal_id] = 1
	GameState.start_mission("4")
	_world._activate_room("gallery-mirror-hall", Vector2i(-1, -1), "down", false, false, false, false)
	GameState.gold = 499
	var inventory_before: Dictionary = GameState.inventory.duplicate(true)
	var equipment_before: Dictionary = GameState.equipment_bag.duplicate(true)
	var failure: Dictionary = director.call("commit_npc", "npc-s023-01", 0)
	_check(not bool(failure.get("ok", false)) and GameState.gold == 499 and GameState.inventory == inventory_before and GameState.equipment_bag == equipment_before and GameState.mission_state("4") == 1, "failed enhancement spent materials or completed the mission")
	GameState.gold = 500
	var success: Dictionary = director.call("commit_npc", "npc-s023-01", 0)
	_check(bool(success.get("ok", false)) and GameState.gold == 0 and GameState.item_count(crystal_id) == 0 and GameState.owns_equipment(to_id) and not GameState.owns_equipment(from_id) and GameState.mission_state("4") == 2, "successful enhancement did not consume its exact recipe and finish mission 4")


func _check_synthesis(director: Node) -> void:
	var ingredients: Dictionary = {}
	for original_id in [44, 46, 48, 50, 34, 35, 36]:
		var resolved := DataDB.original_item_target(original_id)
		var target_id := str(resolved.get("target_id", ""))
		if target_id.is_empty():
			_check(false, "synthesis cannot resolve original ingredient %d" % original_id)
			return
		ingredients[target_id] = str(resolved.get("kind", ""))
	var output_id := str(DataDB.original_item_target(41).get("target_id", ""))
	if output_id.is_empty():
		_check(false, "synthesis cannot resolve original output 41")
		return
	_world._activate_room("orig-46", Vector2i(-1, -1), "down", false, false, false, false)
	GameState.gold = 10000
	for id in ingredients:
		if ingredients[id] == "equipment":
			GameState.equipment_bag[id] = 1
		else:
			GameState.inventory[id] = 1
	var missing := str(DataDB.original_item_target(36).get("target_id", ""))
	GameState.inventory.erase(missing)
	var items_before: Dictionary = GameState.inventory.duplicate(true)
	var gear_before: Dictionary = GameState.equipment_bag.duplicate(true)
	var failure: Dictionary = director.call("commit_npc", "npc-s046-02", 0)
	_check(not bool(failure.get("ok", false)) and GameState.gold == 10000 and GameState.inventory == items_before and GameState.equipment_bag == gear_before, "incomplete synthesis consumed ingredients")
	GameState.inventory[missing] = 1
	var success: Dictionary = director.call("commit_npc", "npc-s046-02", 0)
	_check(bool(success.get("ok", false)) and GameState.gold == 0 and GameState.owns_equipment(output_id), "successful synthesis did not spend 10000G and grant sword 41")
	for id in ingredients:
		_check(GameState.item_count(id) == 0 and not GameState.owns_equipment(id), "successful synthesis retained input " + id)


func _check_shop() -> void:
	var overlay: Control = SHOP.new()
	add_child(overlay)
	for info in overlay.get_method_list():
		if info["name"] == "open_shop" and info["args"].size() < 4:
			_check(false, "shop UI does not accept an independent shop_ref")
			overlay.queue_free()
			return
	overlay.call("open_shop", "gallery-sanctum", "all", "", "scene-26-main")
	var id := str(DataDB.original_item_target(108).get("target_id", ""))
	if id.is_empty():
		_check(false, "limited stock 108 is unresolved")
		overlay.queue_free()
		return
	GameState.gold = 6000
	var initial := GameState.item_count(id)
	overlay.call("_buy_item", id)
	_check(GameState.gold == 4500 and GameState.item_count(id) == initial + 1, "scene 26 item 108 did not sell once at the original price")
	overlay.call("_buy_item", id)
	_check(GameState.gold == 4500 and GameState.item_count(id) == initial + 1, "scene 26 exceeded per-item purchase limit")
	_check(GameState.save_game() and GameState.load_game(), "couldn't round-trip purchase limit")
	overlay.call("open_shop", "gallery-sanctum", "all", "", "scene-26-main")
	overlay.call("_buy_item", id)
	_check(GameState.gold == 4500 and GameState.item_count(id) == initial + 1, "reopening shop after reload reset the original purchase cap")
	overlay.queue_free()


func _battle_target() -> void:
	for map_id in range(101, 112):
		var image_path := DataDB.battle_map_background(map_id)
		_check(not image_path.is_empty() and ResourceLoader.exists(image_path), "no original battle background for map %d" % map_id)
	var battle: Node = BATTLE.instantiate()
	battle.setup("gate-patrol", {"auto_battle": false, "pacing": 0.25})
	add_child(battle)
	await get_tree().process_frame
	var skip: Button = battle.find_child("SkipIntro", true, false) as Button
	if skip != null:
		skip.pressed.emit()
	else:
		_check(false, "battle intro has no skip action")
	for _i in range(80):
		if battle.phase == "choose":
			break
		await get_tree().create_timer(0.025).timeout
	_check(battle.phase == "choose", "skip did not enter a command turn")
	var name_view: Label = battle.find_child("TargetName", true, false) as Label
	var hp_view: ProgressBar = battle.find_child("TargetHP", true, false) as ProgressBar
	if name_view == null or hp_view == null or battle.enemies.size() != 2:
		_check(false, "battle missing target HUD or two-enemy fixture")
		battle.queue_free()
		return
	battle._on_attack_pressed()
	_check(name_view.text == str(battle.enemies[0]["name"]), "initial attack target wrong in HUD")
	battle._cycle_target(1)
	var enemy: Dictionary = battle.enemies[1]
	var other: Dictionary = battle.enemies[0]
	_check(name_view.text == str(enemy["name"]), "target switch did not refresh name")
	battle._apply_damage_to_unit(enemy, 1, false, "physical")
	_check(is_equal_approx(hp_view.value / maxf(hp_view.max_value, 1.0), float(enemy["hp"]) / float(enemy["max_hp"])), "damage did not refresh current target HP")
	battle._apply_damage_to_unit(enemy, int(enemy["hp"]), false, "physical")
	_check(name_view.text == str(other["name"]) or is_zero_approx(hp_view.value), "dead target retained positive HP in HUD")
	battle.queue_free()
	await get_tree().process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _watchdog() -> void:
	push_error("ISSUE_2_REGRESSION_FAIL: exceeded the 25-second scenario budget")
	get_tree().quit(1)
