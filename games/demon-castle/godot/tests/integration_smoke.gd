extends Node

const SHOP_OVERLAY = preload("res://scripts/exploration/shop_overlay.gd")
const PRAYER_OVERLAY = preload("res://scripts/exploration/prayer_overlay.gd")

var _failures: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	_check(DataDB.rooms.size() == 78, "expected 78 walkable rooms")
	_check(DataDB.characters.size() == 6, "expected 6 characters")
	_check(DataDB.enemies.size() >= 19, "expected at least 19 enemies")
	_check(DataDB.encounters.size() >= 36, "expected at least 36 encounters")
	_check_xp_curve()
	_check_original_services()
	_check_art_manifest()
	_check_boss_routing()
	_check_new_ux_and_original_fidelity()

	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_check(main.active_overlay != null, "title screen did not appear")

	GameState.save_game()
	main._request_new_game()
	await get_tree().process_frame
	_check(main._modal_overlay != null, "new game confirm modal did not open when save exists")
	main._close_modal()
	await get_tree().process_frame
	_check(main._modal_overlay == null, "new game confirm modal did not close")
	_check(main.active_overlay != null, "cancelling new game confirm caused a black screen")

	main._show_guide()
	await get_tree().process_frame
	_check(main._modal_overlay != null, "guide modal did not open")
	main._handle_back_request()
	await get_tree().process_frame
	_check(main._modal_overlay == null and main.active_overlay != null, "closing guide via back request did not keep title screen")
	main._handle_back_request()
	await get_tree().process_frame
	_check(main.active_overlay != null, "back request on title screen caused a black screen")
	GameState.clear_save()

	main._begin_new_game()
	await get_tree().process_frame
	_check(main.intro_index == 0, "new game did not begin at the first intro slide")
	for _index in range(4):
		main._next_intro_slide()
	await get_tree().create_timer(0.8).timeout
	_check(main.world != null, "exploration scene did not start after the intro")
	_check(main.world.current_room_id == "gate-approach", "world did not open at gate-approach")

	if main.world != null:
		var world: Node = main.world
		if world._paused and not main.cutscene_lines.is_empty():
			main._finish_cutscene()
			await get_tree().process_frame
		var ready_waited := 0.0
		while not world._can_accept_world_input() and ready_waited < 2.0:
			await get_tree().create_timer(0.05).timeout
			ready_waited += 0.05
		var origin: Vector2i = world.player_tile
		var direction := ""
		var delta := Vector2i.ZERO
		for candidate in [
			["up", Vector2i.UP],
			["down", Vector2i.DOWN],
			["left", Vector2i.LEFT],
			["right", Vector2i.RIGHT],
		]:
			if world._is_tile_walkable_in(world.room, origin + candidate[1]):
				direction = candidate[0]
				delta = candidate[1]
				break
		_check(not direction.is_empty(), "no walkable tile beside the spawn")
		if not direction.is_empty():
			var original_danger: float = float(world.room.get("danger", 0.12))
			world.room["danger"] = 0.0
			var target: Vector2i = origin + delta
			var target_walkable: bool = world._is_tile_walkable_in(world.room, target)
			world._try_step(direction)
			print("MOVE_START target=%s walkable=%s moving=%s tween=%s paused=%s" % [
				str(target),
				str(target_walkable),
				str(world._moving),
				str(world._step_tween != null and world._step_tween.is_valid()),
				str(world._paused),
			])
			await get_tree().create_timer(0.24).timeout
			world.room["danger"] = original_danger
			print("MOVE_DEBUG direction=%s origin=%s expected=%s actual=%s moving=%s transition=%s" % [
				direction,
				str(origin),
				str(origin + delta),
				str(world.player_tile),
				str(world._moving),
				str(world._transitioning),
			])
			_check(world.player_tile == origin + delta, "grid movement was not exactly one tile")

	GameState.save_game()
	_check(GameState.has_save(), "save file was not written")
	GameState.clear_save()
	_check(not GameState.has_save(), "save file was not removed")

	if main.world != null:
		GameState.add_experience(400)
		main._start_battle("gate-patrol", {
			"pacing": 0.02,
			"auto_battle": true,
			"apply_rewards": true,
		})
		await get_tree().process_frame
		var battle: Node = main.battle_scene
		_check(battle != null, "battle scene did not open through main")
		if battle != null:
			await get_tree().process_frame
			var ally_ok: bool = not battle.allies.is_empty() and battle.allies[0].get("view") != null
			var enemy_ok: bool = not battle.enemies.is_empty() and battle.enemies[0].get("view") != null
			if ally_ok:
				_check(bool(battle.allies[0].view._has_frames), "hero battle sheet did not load")
			if enemy_ok:
				_check(bool(battle.enemies[0].view._has_art), "enemy illustration did not load")
				var first_enemy_frames: Dictionary = DataDB.enemy_battle_frames(
					str(battle.enemies[0].get("id", ""))
				)
				if not first_enemy_frames.is_empty():
					_check(
						bool(battle.enemies[0].view._has_frames),
						"enemy battle animation manifest did not load"
					)
			_check(bool(battle.auto_battle), "auto battle did not start enabled")
			var gold_before: int = GameState.gold
			var xp_before := int(GameState.party["kong"].get("xp", 0))
			var waited := 0.0
			while main.battle_scene != null and waited < 12.0:
				await get_tree().create_timer(0.1).timeout
				waited += 0.1
			_check(main.battle_scene == null, "battle did not finish and return control")
			_check(GameState.gold > gold_before, "victory rewards did not apply gold")
			var kong: Dictionary = GameState.party["kong"]
			_check(
				int(kong.get("xp", 0)) > xp_before or int(kong.get("level", 1)) > 4,
				"victory rewards did not apply experience"
			)
			await get_tree().create_timer(0.3).timeout
			_check(main.world != null, "exploration did not resume after battle")
			_check(not main.world._paused, "exploration stayed paused after battle")

	if _failures.is_empty():
		GameState.clear_save()
		print("INTEGRATION_OK party=%d rooms=%d enemies=%d auto=%s" % [
			GameState.party.size(),
			GameState.visited.size(),
			DataDB.enemies.size(),
			str(GameState.settings.get("auto_battle", false)),
		])
		get_tree().quit(0)
	else:
		GameState.clear_save()
		for failure in _failures:
			push_error("INTEGRATION_FAIL: " + failure)
		get_tree().quit(1)


func _check_xp_curve() -> void:
	var prev := 0
	for lvl in range(1, GameState.MAX_LEVEL):
		var req := GameState.xp_for_next_level(lvl)
		_check(req > prev, "xp_for_next_level must strictly increase at level %d" % lvl)
		prev = req
	_check(GameState.xp_for_next_level(1) == 55, "level 1 xp curve mismatch")
	_check(GameState.xp_for_next_level(50) < 100000, "level 50 xp requirement too high")
	_check(GameState.xp_for_next_level(98) < 500000, "level 98 xp requirement too high")


func _check_art_manifest() -> void:
	for character_id in DataDB.character_order:
		var frames: Dictionary = DataDB.character_battle_frames(str(character_id))
		var sheet := str(frames.get("sheet", ""))
		var portrait := "res://assets/characters/%s/portrait.png" % str(character_id)
		_check(not frames.is_empty(), "missing battle manifest for " + str(character_id))
		_check(ResourceLoader.exists(sheet), "missing battle sheet for " + str(character_id))
		_check(ResourceLoader.exists(portrait), "missing portrait for " + str(character_id))
	for enemy_id in DataDB.enemies.keys():
		var art_path: String = DataDB.enemy_art(str(enemy_id))
		_check(ResourceLoader.exists(art_path), "missing enemy art for " + str(enemy_id))
		var enemy_frames: Dictionary = DataDB.enemy_battle_frames(str(enemy_id))
		if not enemy_frames.is_empty():
			var sheet := str(enemy_frames.get("sheet", ""))
			_check(
				ResourceLoader.exists(sheet),
				"missing enemy animation sheet for " + str(enemy_id)
			)
			_check(
				int(enemy_frames.get("frame_width", 0)) > 0
				and int(enemy_frames.get("frame_height", 0)) > 0,
				"invalid enemy animation frame size for " + str(enemy_id)
			)
			var idle_frames: Array = enemy_frames.get("idle", [])
			var attack_frames: Array = enemy_frames.get("attack", [])
			_check(
				idle_frames.size() >= 2,
				"enemy animation needs at least two idle frames for " + str(enemy_id)
			)
			_check(
				attack_frames.size() >= 2,
				"enemy animation needs at least two attack frames for " + str(enemy_id)
			)
	for area_id in DataDB.areas.keys():
		_check(
			ResourceLoader.exists(DataDB.battle_background(str(area_id))),
			"missing battle background for " + str(area_id)
		)
	_check(
		ResourceLoader.exists("res://assets/ui/key-art.png"),
		"missing title key art"
	)


func _check_original_services() -> void:
	_check(not DataDB.original_services.is_empty(), "original service data did not load")
	var shops: Dictionary = DataDB.original_services.get("shops", {})
	_check(shops.size() == 12, "expected 12 original shop stock groups")
	var prayers: Dictionary = DataDB.original_services.get("prayers", {})
	_check(prayers.size() == 7, "expected 7 original prayer definitions")

	var orig_50_stock := DataDB.shop_stock_for_room("orig-50")
	var orig_50_items: Array = orig_50_stock.get("items", [])
	_check("potion" in orig_50_items, "orig-50 does not expose the mapped potion")
	_check("ether" in orig_50_items, "orig-50 does not expose the mapped ether")
	_check(
		DataDB.shop_price_for_room("orig-50", "item", "potion") == 40,
		"orig-50 potion price is not the original 40 G"
	)
	_check(
		DataDB.shop_price_for_room("orig-50", "item", "ether") == 75,
		"orig-50 ether price is not the original 75 G"
	)
	_check(
		DataDB.shop_stock_for_room("library-atrium").is_empty(),
		"library-atrium should keep using the global shop fallback"
	)
	var gallery_services := DataDB.service_room("gallery-sanctum")
	_check(not gallery_services.is_empty(), "scene 26 is missing its gallery service mapping")
	var gallery_shop_found := false
	var gallery_interactables: Array = DataDB.room("gallery-sanctum").get("interactables", [])
	for raw_interactable in gallery_interactables:
		if raw_interactable is Dictionary:
			var interactable: Dictionary = raw_interactable
			if str(interactable.get("type", "")) == "shop":
				gallery_shop_found = true
	_check(gallery_shop_found, "gallery-sanctum has no shop interactable")
	_check(
		DataDB.prayers_for_room("orig-51").size() == 6,
		"orig-51 prayer definitions did not load"
	)
	for heal_room_id in ["library-seal", "orig-32", "orig-53"]:
		var has_heal_npc := false
		for raw_item in DataDB.room(heal_room_id).get("interactables", []):
			if raw_item is Dictionary and str(raw_item.get("type", "")) == "heal_npc":
				has_heal_npc = true
		_check(has_heal_npc, heal_room_id + " is missing paid heal_npc interactable")
	var has_maze_switch := false
	for raw_item in DataDB.room("orig-61").get("interactables", []):
		if raw_item is Dictionary and str(raw_item.get("type", "")) == "maze_switch":
			has_maze_switch = true
	_check(has_maze_switch, "orig-61 is missing maze_switch interactable")

	var shop = SHOP_OVERLAY.new()
	add_child(shop)
	shop.open_shop("orig-50")
	var gold_before: int = GameState.gold
	var potions_before := GameState.item_count("potion")
	shop.call("_buy_item", "potion")
	_check(
		GameState.gold == gold_before - 40,
		"orig-50 purchase did not use the original 40 G price"
	)
	_check(
		GameState.item_count("potion") == potions_before + 1,
		"orig-50 purchase did not add the potion"
	)
	shop.open_shop("library-atrium")
	gold_before = GameState.gold
	shop.call("_buy_item", "potion")
	_check(
		GameState.gold == gold_before - 40,
		"global shop fallback did not use the current potion price"
	)
	shop.queue_free()

	var prayer = PRAYER_OVERLAY.new()
	add_child(prayer)
	prayer.open_prayer("orig-51")
	GameState.flags.erase("original-prayer-51-blessing-102")
	GameState.gold = 500
	var blessing: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-blessing-102"
	)
	_check(bool(blessing.get("ok", false)), "one-time blessing 102 did not execute")
	_check(GameState.gold == 600, "blessing 102 did not apply its 200 G reward")
	_check(
		bool(GameState.flags.get("original-prayer-51-blessing-102", false)),
		"blessing 102 did not persist its one-time flag"
	)
	gold_before = GameState.gold
	var duplicate: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-blessing-102"
	)
	_check(not bool(duplicate.get("ok", false)), "blessing 102 could be claimed twice")
	_check(GameState.gold == gold_before, "duplicate blessing still deducted gold")

	GameState.gold = 100
	var insufficient: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-lottery-1000",
		[0]
	)
	_check(not bool(insufficient.get("ok", false)), "1000 G lottery accepted insufficient gold")
	_check(GameState.gold == 100, "insufficient lottery attempt deducted gold")

	GameState.gold = 500
	var unresolved: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-lottery-100",
		[4, 4, 3]
	)
	_check(
		str(unresolved.get("reason", "")) == "unresolved_reward",
		"unresolved lottery branch was not rejected"
	)
	_check(GameState.gold == 500, "unresolved lottery branch deducted gold")

	prayer.open_prayer("orig-39")
	GameState.gold = 500
	var stone_oracle: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-39-stone-oracle",
		[0]
	)
	_check(not bool(stone_oracle.get("ok", false)), "stone oracle ran without its item")
	_check(GameState.gold == 500, "unavailable stone oracle deducted gold")
	prayer.queue_free()


func _check_boss_routing() -> void:
	var expected := {
		"library-seal": "iceApostle",
		"orig-38": "fireApostle",
		"orig-55": "williamFallen",
		"orig-66": "dracula",
	}
	for room_id in expected:
		var event_data: Dictionary = DataDB.room(room_id).get("event", {})
		_check(
			str(event_data.get("id", "")) == str(expected[room_id]),
			"boss event %s is not on %s" % [expected[room_id], room_id]
		)
	for old_room in ["catacomb-sanctum", "clock-sanctum", "gallery-sanctum"]:
		_check(
			DataDB.room(old_room).get("event", {}).is_empty(),
			"old boss room %s still triggers an event" % old_room
		)
	_check(
		str(DataDB.room("throne-hall").get("event", {}).get("id", "")) == "demonCross",
		"throne-hall (map 4) should host the original S4 demonCross event"
	)
	var final_door_ok := false
	for exit_data in DataDB.room("library-seal").get("exits", []):
		if str(exit_data.get("room", "")) != "throne-antechamber":
			continue
		var flags: Array = exit_data.get("requires", {}).get("flags", [])
		final_door_ok = (
			"sigilIce" in flags
			and "sigilFire" in flags
			and "sigilDawn" in flags
		)
	if not final_door_ok:
		_failures.append("library-seal seal door does not require all three sigils")
	final_door_ok = false
	for exit_data in DataDB.room("orig-65").get("exits", []):
		if str(exit_data.get("room", "")) != "orig-66":
			continue
		var flags: Array = exit_data.get("requires", {}).get("flags", [])
		final_door_ok = "sigilDawn" in flags
	if not final_door_ok:
		_failures.append("orig-65 -> orig-66 is not gated by sigilDawn")
	var no_self_loop := true
	var exit_requires_victory := false
	for exit_data in DataDB.room("orig-66").get("exits", []):
		var target_room := str(exit_data.get("room", ""))
		if target_room == "orig-66":
			no_self_loop = false
		if target_room == "gate-approach":
			var flags: Array = exit_data.get("requires", {}).get("flags", [])
			exit_requires_victory = "draculaDefeated" in flags
	_check(no_self_loop, "orig-66 still contains a self-loop exit")
	_check(exit_requires_victory, "orig-66 exit is not gated by draculaDefeated")


func _check_new_ux_and_original_fidelity() -> void:
	# 1. Original William + Simpe + Barbara + Asura 4-part / 3-battle opening sequence + aftermath
	var cutscenes: Dictionary = DataDB.story.get("cutscenes", {})
	var intro_gate: Dictionary = cutscenes.get("intro-gate", {})
	var intro_asura: Dictionary = cutscenes.get("intro-asura-guide", {})
	var intro_split: Dictionary = cutscenes.get("intro-dracula-split", {})
	var aftermath_cutscene: Dictionary = cutscenes.get("intro-gate-aftermath", {})
	_check(str(intro_gate.get("next_battle", {}).get("encounter", "")) == "prologue-hall-mobs", "intro-gate should lead to prologue-hall-mobs")
	_check(str(intro_asura.get("next_battle", {}).get("encounter", "")) == "prologue-dracula-solo", "intro-asura-guide should lead to prologue-dracula-solo")
	_check(str(intro_split.get("next_battle", {}).get("encounter", "")) == "prologue-dracula-twin", "intro-dracula-split should lead to prologue-dracula-twin")
	_check(aftermath_cutscene.get("lines", []).size() >= 5, "intro-gate-aftermath missing Kong & Helen arrival lines")
	var speakers := {}
	for cs in [intro_gate, intro_asura, intro_split, aftermath_cutscene]:
		for line in cs.get("lines", []):
			if line is Dictionary:
				speakers[str(line.get("speaker", ""))] = true
	for req_speaker in ["威廉", "辛普", "芭芭拉", "阿修罗", "魔王德古拉", "箜", "海伦"]:
		_check(speakers.has(req_speaker), "opening flow missing speaker: " + req_speaker)

	# 2. Restored free healing/save fairy at gate-bailey, and NO boss/lock blocking gate-hall
	var bailey: Dictionary = DataDB.room("gate-bailey")
	var bailey_fairy := false
	for raw_item in bailey.get("interactables", []):
		if raw_item is Dictionary and str(raw_item.get("type", "")) == "heal_npc" and int(raw_item.get("cost", -1)) == 0:
			bailey_fairy = true
	_check(bailey_fairy, "gate-bailey should have the original free healing/save fairy")
	_check(bailey.get("event", {}).is_empty(), "gate-bailey should NOT have a blocking boss event")
	for raw_exit in bailey.get("exits", []):
		if raw_exit is Dictionary and str(raw_exit.get("room", "")) == "gate-hall":
			_check(raw_exit.get("requires", {}).is_empty(), "gate-bailey -> gate-hall should NOT be locked")

	# 3. Original per-map monster alignment from scene-events.json
	var outer_encs: Array = DataDB.room("orig-5").get("encounters", [])
	_check("orig-map-5-a" in outer_encs, "orig-5 encounters not aligned with original map 5")
	var tower_encs: Array = DataDB.room("orig-32").get("encounters", [])
	_check("orig-map-32-a" in tower_encs, "orig-32 encounters not aligned with original fire tower")
	_check(DataDB.room("gate-approach").get("encounters", []).is_empty(), "gate-approach (map 1) should be a safe zone")
	_check(DataDB.room("gate-bailey").get("encounters", []).is_empty(), "gate-bailey (map 2) should be a safe zone")

	# 4. Out-of-battle consumable item usage
	GameState.new_game()
	GameState.party["kong"]["hp"] = 10
	var potions_before := GameState.item_count("potion")
	var use_res := GameState.use_item_on_hero("potion", "kong")
	_check(bool(use_res.get("ok", false)), "out-of-battle potion usage failed")
	_check(int(GameState.party["kong"]["hp"]) > 10, "potion did not restore Kong HP")
	_check(GameState.item_count("potion") == potions_before - 1, "potion count did not decrement")

	# 5. Original level-up full HP/MP restore
	GameState.party["kong"]["hp"] = 1
	GameState.party["kong"]["mp"] = 0
	var level_ups := GameState.add_experience(GameState.xp_for_next_level(int(GameState.party["kong"]["level"])))
	_check(not level_ups.is_empty(), "expected Kong to level up")
	var stats := GameState.effective_hero_stats("kong")
	_check(int(GameState.party["kong"]["hp"]) == int(stats["hp"]), "level up did not fully restore HP")
	_check(int(GameState.party["kong"]["mp"]) == int(stats["mp"]), "level up did not fully restore MP")

	# 6. Battle starts with AUTO OFF and cycles OFF -> 1x -> 2x -> OFF
	GameState.settings["auto_battle"] = true
	var battle_script: Script = load("res://scripts/battle/battle.gd")
	var test_battle: Node = battle_script.new()
	test_battle.setup("orig-hall1-a", {"pacing": 1.0})
	test_battle.call("_load_encounter")
	_check(not bool(test_battle.auto_battle) and int(test_battle.auto_speed_mode) == 0, "battle must default to AUTO OFF")
	test_battle.free()
	GameState.new_game()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
