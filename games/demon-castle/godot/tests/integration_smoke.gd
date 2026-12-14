extends Node

const SHOP_OVERLAY = preload("res://scripts/exploration/shop_overlay.gd")
const PRAYER_OVERLAY = preload("res://scripts/exploration/prayer_overlay.gd")
const BATTLE_RULES = preload("res://scripts/battle/battle_rules.gd")

var _failures: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	_check(DataDB.rooms_walk.size() == 67, "expected 67 walkable rooms")
	_check(DataDB.characters.size() == 6, "expected 6 characters")
	_check(DataDB.enemies.size() >= 19, "expected at least 19 enemies")
	_check(DataDB.encounters.size() >= 36, "expected at least 36 encounters")
	_check_xp_curve()
	_check_original_services()
	_check_art_manifest()
	_check_boss_routing()
	_check_new_ux_and_original_fidelity()
	_check_cutscene_actor_positions()
	_check_restored_enemy_skills()
	_check_exit_tiles()
	_check_chapter_progress()

	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_check(main.active_overlay != null, "title screen did not appear")
	_check(_has_button_text(main.active_overlay, "退出游戏"), "title screen is missing the quit button")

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
			print("MOVE_DEBUG direction=%s origin=%s expected=%s actual=%s moving=%s transition=%s" % [
				direction,
				str(origin),
				str(origin + delta),
				str(world.player_tile),
				str(world._moving),
				str(world._transitioning),
			])
			_check(world.player_tile == origin + delta, "grid movement was not exactly one tile")

		world._open_menu()
		await get_tree().process_frame
		var menu: Node = world._active_overlay
		_check(menu != null, "party menu did not open")
		if menu != null:
			menu._select_layer("system")
			await get_tree().process_frame
			_check(_has_button_text(menu, "退出游戏"), "system menu is missing the quit button")
			world._close_overlay()
			await get_tree().process_frame
			_check(world._active_overlay == null, "closing the party menu left an active overlay")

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
	_check(GameState.MAX_LEVEL == 25, "max level must match the original cap of 25")
	var prev := 0
	for lvl in range(1, GameState.MAX_LEVEL):
		var req := GameState.xp_for_next_level(lvl)
		_check(req >= prev, "xp_for_next_level must not decrease at level %d" % lvl)
		prev = req
	_check(GameState.xp_for_next_level(1) == 55, "level 1 xp curve mismatch")
	_check(GameState.xp_for_next_level(25) == 5800, "max level xp plateau mismatch")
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

	var orig_50_stock := DataDB.shop_stock_for_room("orig-50", 50, "scene-50-potions")
	var orig_50_items: Array = orig_50_stock.get("items", [])
	_check("potion" in orig_50_items, "orig-50 does not expose the mapped potion")
	_check("ether" in orig_50_items, "orig-50 does not expose the mapped ether")
	_check(
		DataDB.shop_price_for_room("orig-50", "item", "potion", 50, "scene-50-potions") == 40,
		"orig-50 potion price is not the original 40 G"
	)
	_check(
		DataDB.shop_price_for_room("orig-50", "item", "ether", 50, "scene-50-potions") == 75,
		"orig-50 ether price is not the original 75 G"
	)
	# Original equipment ids are derived from game_data (originalItemId), so the
	# hut gear shop must show its own stock instead of the global relic fallback.
	var orig_50_equipment: Array = DataDB.shop_stock_for_room("orig-50", 50, "scene-50-gear").get("equipment", [])
	_check(
		"weapon-simpe-axe" in orig_50_equipment,
		"orig-50 did not derive original equipment 43 (weapon-simpe-axe)"
	)
	_check(
		DataDB.shop_price_for_room("orig-50", "equipment", "weapon-simpe-axe", 50, "scene-50-gear") == 1080,
		"orig-50 derived equipment price is not the original 1080 G"
	)
	_check(
		DataDB.shop_stock_for_room("library-atrium").is_empty(),
		"library-atrium should not expose a global shop fallback"
	)
	var gallery_services := DataDB.service_room("gallery-sanctum")
	_check(not gallery_services.is_empty(), "scene 26 is missing its gallery service mapping")
	var gallery_shop_found := false
	var gallery_interactables: Array = DataDB.room("gallery-sanctum").get("interactables", [])
	for raw_interactable in gallery_interactables:
		if raw_interactable is Dictionary:
			var interactable: Dictionary = raw_interactable
			if interactable.get("type") == "npc" and interactable.get("service") == "shop":
				gallery_shop_found = true
	_check(gallery_shop_found, "gallery-sanctum has no shop interactable")
	_check(
		DataDB.prayers_for_room("orig-51").size() == 6,
		"orig-51 prayer definitions did not load"
	)
	for heal_room_id in ["library-seal", "orig-32", "orig-53"]:
		var has_heal_npc := false
		for raw_item in DataDB.room(heal_room_id).get("interactables", []):
			if raw_item is Dictionary and raw_item.get("type") == "npc" and raw_item.get("service") == "heal-save":
				for option in DataDB.original_npc(raw_item["id"]).get("options", []):
					if option.get("action") == "heal":
						var cost := int(option.get("cost", 0))
						has_heal_npc = cost > 0
						_check(option.get("label") == "回复 · %d G" % cost, heal_room_id + " must show the healing price")
		_check(has_heal_npc, heal_room_id + " is missing paid heal_npc interactable")
	var has_maze_switch := false
	for raw_item in DataDB.room("orig-61").get("interactables", []):
		if raw_item is Dictionary and str(raw_item.get("type", "")) == "maze_switch":
			has_maze_switch = true
	_check(has_maze_switch, "orig-61 is missing maze_switch interactable")

	var shop = SHOP_OVERLAY.new()
	add_child(shop)
	shop.open_shop("orig-50", "all", "", "scene-50-potions")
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
		GameState.gold == gold_before,
		"room with no original shop charged the player"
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

	GameState.gold = 600
	var third_early: Dictionary = prayer.call("_perform_prayer", "scene-51-blessing-104")
	_check(not bool(third_early.get("ok", false)) and GameState.gold == 600,
		"third blessing ran before its predecessor")
	_check(bool(prayer.call("_perform_prayer", "scene-51-blessing-103").get("ok", false)),
		"second original blessing did not run")
	var before_third := GameState.gold
	var ruby := str(DataDB.original_item_target(35).get("target_id", ""))
	var fruit := str(DataDB.original_item_target(14).get("target_id", ""))
	var ruby_count := GameState.item_count(ruby)
	var fruit_count := GameState.item_count(fruit)
	_check(bool(prayer.call("_perform_prayer", "scene-51-blessing-104").get("ok", false))
		and GameState.gold == before_third + 1400
		and GameState.item_count(ruby) == ruby_count + 1 and GameState.item_count(fruit) == fruit_count + 1,
		"third ordinary blessing did not apply the source cost and rewards")
	_check(GameState.save_game() and GameState.load_game(), "could not reload the prayer save")
	_check(not bool(prayer.call("_perform_prayer", "scene-51-blessing-104").get("ok", false))
		and GameState.gold == before_third + 1400, "third blessing repeated after reloading")

	GameState.gold = 100
	var insufficient: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-lottery-1000",
		[0]
	)
	_check(not bool(insufficient.get("ok", false)), "1000 G lottery accepted insufficient gold")
	_check(GameState.gold == 100, "insufficient lottery attempt deducted gold")

	GameState.gold = 500
	var fruit_before := GameState.item_count("life-fruit")
	var fruit_reward: Dictionary = prayer.call("_perform_prayer", "scene-51-lottery-100", [4, 4, 5])
	_check(bool(fruit_reward.get("ok", false)), "original item 12 could not be awarded")
	_check(GameState.gold == 400 and GameState.item_count("life-fruit") == fruit_before + 1,
		"life-fruit branch did not award the original item and debit exactly 100 G")

	# Item 69 (originally unresolved) is now derived from equipment data, so the
	# matching lottery branch must actually pay out instead of being rejected.
	GameState.gold = 500
	var derived_reward: Dictionary = prayer.call(
		"_perform_prayer",
		"scene-51-lottery-100",
		[4, 4, 3]
	)
	_check(bool(derived_reward.get("ok", false)), "derived lottery item 69 was rejected")
	_check(GameState.gold == 900, "derived lottery branch paid out the wrong gold")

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
	for exit_data in DataDB.room("library-seal").get("exits", []):
		_check(str(exit_data.get("room", "")) != "throne-antechamber",
			"water dungeon still exposes an invented path to the final maze")
	var final_door_ok := false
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
		if raw_item is Dictionary and raw_item.get("id") == "npc-s002-01":
			for option in DataDB.original_npc("npc-s002-01").get("options", []):
				if option.get("action") == "heal" and int(option.get("cost", -1)) == 0:
					bailey_fairy = true
					_check(option.get("label") == "回复", "Free healing should say just 回复")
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

	# 7. UX feedback: hit-shake amplitudes and the heal white-light overlay
	var constants: Dictionary = battle_script.get_script_constant_map()
	_check(is_equal_approx(float(constants.get("SHAKE_HIT", 0.0)), 2.0), "normal hit shake must be 2.0")
	_check(is_equal_approx(float(constants.get("SHAKE_CRITICAL", 0.0)), 14.25), "critical hit shake must be 14.25")
	var hud_script: Script = load("res://scripts/exploration/exploration_hud.gd")
	var test_hud: CanvasLayer = hud_script.new()
	add_child(test_hud)
	var heal_light := test_hud.find_child("HealLight", true, false) as TextureRect
	_check(heal_light != null, "exploration HUD must ship a HealLight overlay")
	if heal_light != null:
		_check(heal_light.visible, "HealLight must stay visible so its alpha fade still draws")
		_check(is_zero_approx(heal_light.modulate.a), "HealLight must start fully transparent")
		_check(heal_light.mouse_filter == Control.MOUSE_FILTER_IGNORE, "HealLight must not block input")
	test_hud.free()


func _check_cutscene_actor_positions() -> void:
	var cutscenes: Dictionary = DataDB.story.get("cutscenes", {})
	for cutscene_id in cutscenes.keys():
		var scene: Dictionary = cutscenes[cutscene_id]
		var default_stage: Dictionary = scene.get("stage", {}) if scene.get("stage") is Dictionary else {}
		var lines: Array = scene.get("lines", [])
		for line_index in lines.size():
			var line: Dictionary = lines[line_index]
			var stage: Dictionary = default_stage
			var line_stage: Variant = line.get("stage", {})
			if line_stage is Dictionary and not (line_stage as Dictionary).is_empty():
				stage = line_stage
			var room_id := str(stage.get("room", default_stage.get("room", "")))
			if room_id.is_empty():
				continue
			var room: Dictionary = DataDB.rooms_walk.get(room_id, {})
			_check(not room.is_empty(), "cutscene %s line %d uses unknown room %s" % [cutscene_id, line_index, room_id])
			if room.is_empty():
				continue
			var solid: Array = room.get("solid", [])
			var width := int(room.get("width", 0))
			var height := int(room.get("height", 0))
			var seen := {}
			for raw_actor in stage.get("actors", []):
				if not (raw_actor is Dictionary):
					continue
				var actor: Dictionary = raw_actor
				var tile: Array = actor.get("tile", [])
				if tile.size() < 2:
					_check(false, "cutscene %s line %d actor %s has no tile" % [cutscene_id, line_index, str(actor.get("id", ""))])
					continue
				var x := int(tile[0])
				var y := int(tile[1])
				var walkable := x >= 0 and y >= 0 and x < width and y < height and str(solid[y])[x] != "1"
				_check(
					walkable,
					"cutscene %s line %d actor %s stands on a wall in %s" % [cutscene_id, line_index, str(actor.get("id", "")), room_id]
				)
				var key := "%d,%d" % [x, y]
				_check(
					not seen.has(key),
					"cutscene %s line %d has overlapping actors at %s in %s" % [cutscene_id, line_index, key, room_id]
				)
				seen[key] = true
			for raw_clone_tile in line.get("fxTiles", []):
				if not (raw_clone_tile is Array) or (raw_clone_tile as Array).size() < 2:
					_check(false, "cutscene %s line %d has a malformed fxTiles entry" % [cutscene_id, line_index])
					continue
				var cx := int(raw_clone_tile[0])
				var cy := int(raw_clone_tile[1])
				var clone_walkable := cx >= 0 and cy >= 0 and cx < width and cy < height and str(solid[cy])[cx] != "1"
				_check(
					clone_walkable,
					"cutscene %s line %d split clone stands on a wall in %s" % [cutscene_id, line_index, room_id]
				)
				_check(
					not seen.has("%d,%d" % [cx, cy]),
					"cutscene %s line %d split clone overlaps an actor in %s" % [cutscene_id, line_index, room_id]
				)


func _check_restored_enemy_skills() -> void:
	var split_a: Dictionary = DataDB.enemies.get("prologue-dracula-a", {})
	var split_b: Dictionary = DataDB.enemies.get("prologue-dracula-b", {})
	var ai_a: Dictionary = split_a.get("ai", {})
	var ai_b: Dictionary = split_b.get("ai", {})
	_check(str(ai_a.get("sequence", [])) == "[\"狂雷\"]", "split Dracula A lost its original skill sequence")
	_check(str(ai_b.get("sequence", [])) == "[\"地狱震魂歌\"]", "split Dracula B lost its original skill sequence")
	var magic_move: Dictionary = (split_b.get("moves", []) as Array)[0]
	_check(str(magic_move.get("kind", "")) == "magic" and float(magic_move.get("power", 0.0)) >= 1.5, "hellsong no longer uses original magic power")
	var hit: Dictionary = BATTLE_RULES.calculate_damage(
		{"mag": int(split_b.get("mag", 0)), "luck": int(split_b.get("luck", 0))},
		{"mdef": 174, "hp": 207},
		float(magic_move.get("power", 1.0)),
		true
	)
	_check(int(hit.get("amount", 0)) >= 207, "scripted split Dracula can no longer one-shot a Lv.20 hero")
	var final_ids: Array = DataDB.encounters.get("boss-dracula-twin", {}).get("enemies", [])
	_check(
		["dracula-fake", "boss-dracula"] == final_ids,
		"final Dracula battle must keep the original fake + real pair"
	)
	var chest: Dictionary = DataDB.enemies.get("orig-demon-chest", {})
	_check("逃跑" in str(chest.get("ai", {}).get("sequence", [])), "demon chest no longer flees like the original")
	_check(DataDB.equipment.size() == 57, "equipment table does not contain all 57 original pieces")
	var time_gate_room: Dictionary = DataDB.room("orig-74")
	var dread_points := 0
	var duel_points := 0
	var room_event: Dictionary = time_gate_room.get("event", {})
	if str(room_event.get("encounter", "")).begins_with("event-time-gate-"):
		duel_points += 1
	for raw_interactable in time_gate_room.get("interactables", []):
		if not (raw_interactable is Dictionary):
			continue
		var interactable: Dictionary = raw_interactable
		if str(interactable.get("encounter", "")) == "event-dread-lord":
			dread_points += 1
		if str(interactable.get("encounter", "")).begins_with("event-time-gate-"):
			duel_points += 1
	_check(dread_points == 5, "Dread Lord should have five original encounter sprites")
	_check(duel_points == 2, "time-gate guardians should be two separate battles")
	var post_lines: Array = (DataDB.story.get("cutscenes", {}).get("dracula-post", {}) as Dictionary).get("lines", [])
	var has_mirror_gates := false
	if post_lines.size() > 3 and post_lines[3] is Dictionary:
		has_mirror_gates = str((post_lines[3] as Dictionary).get("stage", {})).contains("mirror-gate")
	_check(has_mirror_gates, "mirror gates are not rendered after Dracula's defeat")


func _check_exit_tiles() -> void:
	var gears: Dictionary = DataDB.room("clock-gears")
	var east_exit: Dictionary = {}
	for raw_exit in gears.get("exits", []):
		if raw_exit is Dictionary and str((raw_exit as Dictionary).get("room", "")) == "orig-50":
			east_exit = raw_exit
			break
	var east_tile: Array = east_exit.get("tile", [])
	_check(east_tile.size() >= 2 and int(east_tile[0]) == 13 and int(east_tile[1]) == 27, "clock-gears east door should be on the room boundary")
	var east_spawn: Array = east_exit.get("spawn_tile", [])
	_check(
		east_spawn.size() >= 2 and absi(int(east_spawn[0]) - 13) + absi(int(east_spawn[1]) - 27) == 1,
		"clock-gears east door needs an inside tile next to it"
	)
	_check(_room_tile_walkable(gears, east_spawn), "clock-gears east door inside tile is inside a wall")
	# A wide doorway must fire on every walkable tile of its opening, and its
	# trigger list must contain the primary door tile.  gate-bailey's north
	# archway is the reported case: only the middle column used to switch rooms.
	if east_exit.has("tiles"):
		var east_keys: Array = []
		for raw_tile in east_exit.get("tiles", []):
			if raw_tile is Array and (raw_tile as Array).size() >= 2:
				east_keys.append("%d,%d" % [int(raw_tile[0]), int(raw_tile[1])])
		_check(
			east_keys.has("%d,%d" % [int(east_tile[0]), int(east_tile[1])]),
			"clock-gears east door trigger list omits its own door tile"
		)
	var bailey: Dictionary = DataDB.room("gate-bailey")
	for raw_exit in bailey.get("exits", []):
		if raw_exit is Dictionary and str((raw_exit as Dictionary).get("room", "")) == "gate-hall":
			var arch: Array = (raw_exit as Dictionary).get("tiles", [])
			_check(arch.size() == 4, "gate-bailey north archway must fire on all four tiles")
			for raw_tile in arch:
				_check(_room_tile_walkable(bailey, raw_tile), "gate-bailey archway trigger tile is inside a wall")
			break
	# The furnace seat must lead back to the bell tower on the way down and to
	# the library atrium through the upper archway; it must not shortcut to the
	# bridge and it must not reuse the bell tower's arrival tile.
	var sanctum: Dictionary = DataDB.room("clock-sanctum")
	var sanctum_targets: Dictionary = {}
	for raw_exit in sanctum.get("exits", []):
		if raw_exit is Dictionary:
			sanctum_targets[str((raw_exit as Dictionary).get("room", ""))] = raw_exit
	_check(sanctum_targets.has("library-atrium"), "clock-sanctum has no exit through the upper archway")
	_check(sanctum_targets.has("clock-bell"), "clock-sanctum has no exit back to the bell tower")
	_check(not sanctum_targets.has("clock-bridge"), "clock-sanctum still has an invented clock-bridge exit")
	var up_exit: Dictionary = sanctum_targets.get("library-atrium", {})
	var up_tile: Array = up_exit.get("tile", [])
	_check(
		up_tile.size() >= 2 and _room_tile_walkable(sanctum, up_tile),
		"clock-sanctum upper archway door tile is not walkable"
	)
	var down_exit: Dictionary = sanctum_targets.get("clock-bell", {})
	var down_spawn: Array = down_exit.get("spawn_tile", [])
	_check(
		down_spawn.size() >= 2 and int(down_spawn[0]) == 12 and int(down_spawn[1]) == 15,
		"clock-sanctum return door must be entered from the landing tile (12,15)"
	)
	# The upper-left archway in clock-bell is a visible door, so its trigger has
	# to sit on the walkable pocket tile, not in the wall above it.
	var bell: Dictionary = DataDB.room("clock-bell")
	var sanctum_exit: Dictionary = {}
	for raw_exit in bell.get("exits", []):
		if raw_exit is Dictionary and str((raw_exit as Dictionary).get("room", "")) == "clock-sanctum":
			sanctum_exit = raw_exit
			break
	var sanctum_tile: Array = sanctum_exit.get("tile", [])
	_check(
		sanctum_tile.size() >= 2 and int(sanctum_tile[0]) == 4 and int(sanctum_tile[1]) == 6,
		"clock-bell stair portal must use original scene 10 threshold (4,6)"
	)
	_check(_room_tile_walkable(bell, sanctum_tile), "clock-bell west door tile is inside a wall")

	for room_id in DataDB.rooms_walk.keys():
		var room_data: Dictionary = DataDB.rooms_walk[room_id]
		var owners: Dictionary = {}
		for raw_exit in room_data.get("exits", []):
			if not (raw_exit is Dictionary):
				continue
			var tiles: Array = []
			var main_tile: Array = raw_exit.get("tile", [])
			if main_tile.size() >= 2:
				tiles.append("%d,%d" % [int(main_tile[0]), int(main_tile[1])])
			for raw_tile in raw_exit.get("tiles", []):
				if raw_tile is Array and (raw_tile as Array).size() >= 2:
					tiles.append("%d,%d" % [int(raw_tile[0]), int(raw_tile[1])])
			for key in tiles:
				if not owners.has(key):
					owners[key] = []
				(owners[key] as Array).append(str(raw_exit.get("room", "")))
		for key in owners.keys():
			var destinations: Array = owners[key]
			var unique: Dictionary = {}
			for destination in destinations:
				unique[destination] = true
			_check(unique.size() <= 1, "%s has overlapping exits at %s: %s" % [room_id, key, str(destinations)])


func _has_button_text(root: Node, needle: String) -> bool:
	if root == null:
		return false
	for child in root.find_children("*", "Button", true, false):
		if (child as Button).text.begins_with(needle):
			return true
	return false


func _room_tile_walkable(room_data: Dictionary, tile: Array) -> bool:
	if tile.size() < 2:
		return false
	var x := int(tile[0])
	var y := int(tile[1])
	var solid: Array = room_data.get("solid", [])
	if y < 0 or y >= solid.size():
		return false
	var row := str(solid[y])
	return x >= 0 and x < row.length() and row.substr(x, 1) != "1"


func _check_chapter_progress() -> void:
	GameState.new_game()
	GameState.chapter = 5
	GameState.sync_chapter_to_progress()
	_check(GameState.chapter == 1, "chapter leaked ahead without any story progress")
	_check(not GameState.chapter_unlocked_for("orig-50"), "memory hut teleport unlocked before its chapter")
	GameState.flags["sigilDawn"] = true
	GameState.chapter = 5
	GameState.sync_chapter_to_progress()
	_check(GameState.chapter == 5, "story flag did not unlock its chapter")
	_check(GameState.chapter_unlocked_for("orig-50"), "memory hut teleport stayed locked after its chapter")
	GameState.new_game()
	GameState.enter_room("gate-hall", Vector2i(1, 1), true)
	_check(GameState.chapter == 2, "walking into a chapter-2 room did not advance the chapter")
	GameState.new_game()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)