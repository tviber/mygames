extends Node

const EXPLORATION_SCENE = preload("res://scenes/exploration.tscn")

var _exploration: Node
var _boss_emitted := false
var _room_entries: Array[String] = []
var _cutscenes: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	_exploration = EXPLORATION_SCENE.instantiate()
	add_child(_exploration)
	_exploration.boss_requested.connect(_on_boss_requested)
	_exploration.room_entered.connect(_on_room_entered)
	_exploration.cutscene_requested.connect(_on_cutscene_requested)
	var gate_room: Dictionary = DataDB.room("gate-approach")
	_exploration.setup("gate-approach", Vector2i(13, 13), "down")
	await get_tree().create_timer(0.35).timeout
	_exploration.set_world_paused(false)
	_exploration._try_step("up")
	await get_tree().create_timer(0.22).timeout
	if _exploration.player_tile != Vector2i(13, 12):
		_fail("Grid step did not move exactly one tile")
		return
	_exploration.refresh_room()
	await get_tree().process_frame
	_exploration._open_menu()
	await get_tree().process_frame
	if not _exploration._overlay_open:
		_fail("Party menu did not open")
		return
	var menu = _exploration._active_overlay
	GameState.equipment_bag["armor-simpe-plate"] = 1
	menu.set("_selected_id", "kong")
	menu.call("_refresh")
	menu.call("_equip", "armor-simpe-plate")
	if str(GameState.party["kong"]["equipment"].get("armor", "")) != "armor-simpe-plate":
		_fail("Equipping from the party menu failed")
		return
	_exploration._close_overlay()
	await get_tree().process_frame
	var shop_room := "orig-50"
	var shop_tile := Vector2i(14, 7)
	for raw_it in DataDB.room(shop_room).get("interactables", []):
		if raw_it is Dictionary and raw_it.get("id") == "npc-s050-05":
			var arr: Array = raw_it.get("tile", [14, 7])
			shop_tile = Vector2i(int(arr[0]), int(arr[1]))
			break
	var shop_stand := shop_tile + Vector2i.RIGHT
	for off in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		if _exploration._is_tile_walkable_in(DataDB.room(shop_room), shop_tile + off):
			shop_stand = shop_tile + off
			break
	_exploration._activate_room(shop_room, shop_stand, "left", false, false, false, false, 50)
	await get_tree().create_timer(0.25).timeout
	var shop_dir: String = _exploration._direction_from_delta(Vector2(shop_tile - shop_stand))
	Input.action_press("move_" + shop_dir)
	_exploration._try_step(shop_dir, true)
	await get_tree().process_frame
	if not _exploration._overlay_open or _exploration.player_tile != shop_stand:
		_fail("Shop should open without stepping onto its owner")
		return
	var shop = _exploration._active_overlay
	var gold_before: int = GameState.gold
	var potions_before := int(GameState.inventory.get("potion", 0))
	var expected_price := DataDB.shop_price_for_room(shop_room, "item", "potion", 50, "scene-50-potions")
	if expected_price != 40 or not shop.has_method("_buy_item"):
		_fail("Original potion stall did not open with the scene-50 prices")
		return
	shop.call("_buy_item", "potion")
	if GameState.gold != gold_before - expected_price:
		_fail("Shop purchase did not deduct the item price")
		return
	if int(GameState.inventory.get("potion", 0)) != potions_before + 1:
		_fail("Shop purchase did not add the item")
		return
	_exploration._close_overlay()
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("move_" + shop_dir)
	if _exploration._overlay_open or _exploration.player_tile != shop_stand:
		_fail("Holding a direction re-opened a dismissed shop")
		return
	_exploration.setup("orig-5", Vector2i(30, 14), "down")
	await get_tree().create_timer(0.25).timeout
	if _exploration._roam_monsters.size() < 2:
		_fail("orig-5 combat room did not spawn roaming monsters")
		return
	# The stone oracle, not the removed foyer placeholder, owns this overlay.
	var prior_chapter := GameState.chapter
	GameState.chapter = GameState.room_chapter("orig-50")
	_exploration._activate_room("orig-51", Vector2i(5, 8), "up", false, false, false, false, 51)
	await get_tree().process_frame
	if _exploration._marker_layer.find_children("Fairy19", "Sprite2D", true, false).size() != 3:
		_fail("Scene 51 prayer counters should have three orange attendants")
		return
	_exploration._activate_room("orig-39", Vector2i(8, 8), "up", false, false, false, false, 39)
	await get_tree().process_frame
	_exploration._try_step("up")
	await get_tree().process_frame
	if not _exploration._overlay_open or _exploration._active_overlay._prayer_refs != ["scene-39-stone-oracle"]:
		_fail("Approaching the scene 39 statue should open its original prayer")
		return
	if "gate-hall" in DataDB.data.prayerRooms or "orig-50" not in DataDB.data.prayerRooms:
		_fail("The hut should be a teleport destination but the foyer should not")
		return
	var prayer = _exploration._active_overlay
	GameState.party["kong"]["hp"] = 1
	GameState.party["kong"]["mp"] = 0
	prayer.call("_rest_party")
	if int(GameState.party["kong"]["hp"]) <= 1 or int(GameState.party["kong"]["mp"]) <= 0:
		_fail("Prayer rest did not restore the party")
		return
	prayer.call("_save_game")
	prayer.call("_teleport", "orig-50")
	await get_tree().create_timer(0.35).timeout
	GameState.chapter = prior_chapter
	if _exploration.current_room_id != "orig-50":
		_fail("Prayer teleport did not rebuild the destination room")
		return
	# Scene 13: a bookshelf and a bed, not two treasure chests. A tap from
	# two cells away moves a single step, not a remote pickup.
	_exploration._activate_room("catacomb-stairs", Vector2i(4, 9), "down", false, false, false, false, 13)
	await get_tree().process_frame
	var shelf := Vector2i(4, 7)
	var potions := GameState.item_count("potion")
	_exploration._try_tap_to_move(_exploration.get_canvas_transform() * _exploration._tile_center(shelf))
	await get_tree().create_timer(0.22).timeout
	if _exploration.player_tile != Vector2i(4, 8) or GameState.item_count("potion") != potions or _exploration._hud.is_message_open():
		_fail("Approaching the shelf should not give anything away")
		return
	for marker in _exploration._marker_layer.get_children():
		if marker.position in [_exploration._tile_center(shelf), _exploration._tile_center(Vector2i(2, 11))]:
			_fail("Furniture rewards must stay unmarked")
			return
	_exploration._try_tap_to_move(_exploration.get_canvas_transform() * _exploration._tile_center(shelf))
	if not _exploration._hud.is_message_open() or GameState.item_count("potion") != potions + 1:
		_fail("Stepping toward the shelf should discover a potion")
		return
	_exploration._hud.close_message(true)
	_exploration._try_step("up")
	if _exploration._hud.is_message_open() or GameState.item_count("potion") != potions + 1:
		_fail("A second search must not give another potion")
		return
	_exploration._activate_room("catacomb-cistern", Vector2i(12, 7), "down", false, false, false, false, 14)
	_exploration._try_step("up")
	if not _exploration._hud.is_message_open() or not GameState.flags.get("orig-chest-14-12-6", false):
		_fail("Stepping toward a visible chest did not grant its reward")
		return
	_exploration._hud.close_message(true)
	await get_tree().process_frame
	# Some chests are also mission scripts. Keep one owner, not two payouts.
	_exploration._activate_room("orig-44", Vector2i(10, 6), "down", false, false, false, false, 44)
	await get_tree().process_frame
	var gift := Vector2i(10, 7)
	if _chest_art_at(gift) != ["chest_closed_3.png"] or not _exploration._interaction_at(Vector2i(10, 11)).is_empty():
		_fail("Relocated gift must have one chest, not a second pickup at its old coordinates")
		return
	_exploration._try_step("down")
	await get_tree().process_frame
	if not GameState.flags.get("original-event-46", false) or not _exploration._hud.is_message_open():
		_fail("Approaching a script-owned chest should run its mission immediately")
		return
	_exploration._hud.close_message(true)
	if _chest_art_at(gift) != ["chest_open.png"] or not _exploration._interaction_at(gift).is_empty():
		_fail("Opened scripted chest must change art and stop dispensing loot")
		return
	# Scene 25 has a dedicated keyboard route. Check the other three
	# source tile swaps, including the art-30 alchemy book, with the same input.
	for fixture in [
		[40, Vector2i(14, 8), "down", 28, 39],
		[45, Vector2i(16, 11), "left", 29, 64],
		[46, Vector2i(9, 7), "left", 39, 79],
	]:
		var scene: int = fixture[0]
		var item_id := str(DataDB.original_item_target(fixture[3]).get("target_id", ""))
		var prior := GameState.item_count(item_id)
		_exploration._activate_room("orig-%d" % scene, fixture[1], fixture[2], false, false, false, false, scene)
		await get_tree().process_frame
		var books: Array = _exploration._marker_layer.find_children("MagicBook", "Node2D", true, false)
		if books.size() != 1 or books[0].green != (scene == 40):
			_fail("Scene %d should show one book with the correct cover" % scene)
			return
		_exploration._try_step(fixture[2])
		await get_tree().process_frame
		if (not GameState.flags.get("original-event-%d" % fixture[4], false)
			or not _exploration._hud.is_message_open() or _exploration.player_tile != fixture[1]
			or GameState.item_count(item_id) != prior + 1
			or not _exploration._marker_layer.find_children("MagicBook", "Node2D", true, false).is_empty()):
			_fail("Scene %d should remove the book after a single collection" % scene)
			return
		_exploration._hud.close_message(true)
	_exploration.set_world_paused(true)
	var paused_tile: Vector2i = _exploration.player_tile
	_exploration._try_step("down")
	await get_tree().create_timer(0.2).timeout
	if _exploration.player_tile != paused_tile:
		_fail("set_world_paused(true) did not block movement")
		return
	_exploration.set_world_paused(false)
	var seal_locked_tile := Vector2i(16, 3)
	for raw_ex in DataDB.room("orig-65").get("exits", []):
		if raw_ex is Dictionary and not raw_ex.get("requires", {}).is_empty():
			var arr: Array = raw_ex.get("tile", [19, 5])
			seal_locked_tile = Vector2i(int(arr[0]), int(arr[1]))
			break
	_exploration.setup("orig-65", seal_locked_tile + Vector2i.DOWN, "up")
	await get_tree().create_timer(0.25).timeout
	var locked_exit_handled: bool = _exploration._handle_exit_at(seal_locked_tile)
	if locked_exit_handled or _exploration.current_room_id != "orig-65":
		_fail("Locked exit unexpectedly transitioned")
		return
	var seal_event: Array = DataDB.room("library-seal").get("event_tile", [20, 15])
	var seal_ev_tile := Vector2i(int(seal_event[0]), int(seal_event[1]))
	var boss_stand := seal_ev_tile + Vector2i.DOWN
	for off in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
		if _exploration._is_tile_walkable_in(DataDB.room("library-seal"), seal_ev_tile + off):
			boss_stand = seal_ev_tile + off
			break
	_exploration.setup("library-seal", boss_stand, "up")
	await get_tree().create_timer(0.25).timeout
	_exploration._try_step(_exploration._direction_from_delta(Vector2(seal_ev_tile - boss_stand)))
	await get_tree().create_timer(0.35).timeout
	if not _boss_emitted:
		_fail("Boss interaction did not emit boss_requested")
		return
	GameState.flags["iceApostleDefeated"] = true
	_exploration.refresh_room()
	await get_tree().process_frame
	if _exploration._boss_marker.visible:
		_fail("Boss marker stayed visible after its flag was set")
		return
	GameState.flags.erase("iceApostleDefeated")
	_exploration.refresh_room()
	await get_tree().process_frame
	var outbound_exit: Dictionary = {}
	var exits_value: Variant = gate_room.get("exits", [])
	if exits_value is Array:
		for raw_exit in exits_value:
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			if str(exit_data.get("room", "")) == "gate-bailey":
				outbound_exit = exit_data
				break
	if outbound_exit.is_empty():
		_fail("gate-approach has no exit to gate-bailey")
		return
	var exit_tile_raw: Array = outbound_exit.get("tile", [])
	var exit_tile := Vector2i(int(exit_tile_raw[0]), int(exit_tile_raw[1]))
	var approach_raw: Array = outbound_exit.get("spawn_tile", [])
	var approach_tile := exit_tile + Vector2i.DOWN
	if approach_raw.size() >= 2:
		approach_tile = Vector2i(int(approach_raw[0]), int(approach_raw[1]))
	var exit_direction := str(outbound_exit.get("direction", "north"))
	_exploration.setup("gate-approach", approach_tile, exit_direction)
	await get_tree().create_timer(0.25).timeout
	_exploration.set_world_paused(false)
	_exploration._try_step(exit_direction)
	var deadline := Time.get_ticks_msec() + 2000
	while (_exploration._moving or _exploration._transitioning) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _exploration.current_room_id != "gate-bailey":
		_fail("Open exit did not transition through GameState.enter_room")
		return
	if _room_entries.is_empty():
		_fail("room_entered was not emitted")
		return
	if _cutscenes.is_empty():
		_fail("Initial onEnter cutscene was not emitted once")
		return
	var seen_cutscenes := {}
	for cid in _cutscenes:
		if seen_cutscenes.has(cid):
			_fail("onEnter cutscene repeated despite its flag: " + cid)
			return
		seen_cutscenes[cid] = true
	var room_checks := 0
	for raw_room_id in DataDB.rooms_walk.keys():
		var room_id := str(raw_room_id)
		var room_data: Dictionary = DataDB.room(room_id)
		var spawn_tile: Array = room_data.get("spawn_tile", [0, 0])
		_exploration.setup(room_id, Vector2i(int(spawn_tile[0]), int(spawn_tile[1])), "down")
		await get_tree().process_frame
		await get_tree().process_frame
		if _exploration.current_room_id != room_id:
			_fail("Room failed to load: " + room_id)
			return
		room_checks += 1
	print("SMOKE_OK rooms=%d checked=%d cutscenes=%d final_room=%s tile=%s" % [
		_room_entries.size(),
		room_checks,
		_cutscenes.size(),
		_exploration.current_room_id,
		str(_exploration.player_tile),
	])
	_exploration.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()


func _chest_art_at(tile: Vector2i) -> Array:
	var textures := []
	for marker in _exploration._marker_layer.get_children():
		if marker.position == _exploration._tile_center(tile) and not marker.is_queued_for_deletion():
			for sprite in marker.find_children("*", "Sprite2D", true, false):
				textures.append(sprite.texture.resource_path.get_file())
	return textures


func _on_boss_requested(_event_data: Dictionary) -> void:
	_boss_emitted = true


func _on_room_entered(room_data: Dictionary) -> void:
	_room_entries.append(str(room_data.get("id", "")))


func _on_cutscene_requested(cutscene_id: String) -> void:
	_cutscenes.append(cutscene_id)


func _fail(message: String) -> void:
	push_error("SMOKE_FAIL: " + message)
	get_tree().quit(1)
