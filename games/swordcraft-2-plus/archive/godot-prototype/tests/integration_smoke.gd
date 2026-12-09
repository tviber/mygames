extends Node

var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: %s" % msg)


func _ready() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	# 1. DataDB completeness (Full SC2 14 rooms + authentic SC3 240 weapons + 48 accessories)
	_assert(DataDB.weapon_classes.size() == 6, "Expected 6 weapon classes")
	_assert(DataDB.weapon_classes.has("bow"), "Missing 3rd-gen bow class")
	_assert(DataDB.recipes.size() == 240, "Expected 240 authentic SC3 recipes")
	_assert(DataDB.accessories.size() == 48, "Expected 48 authentic SC3 accessories")
	_assert(DataDB.guardians.size() == 4, "Expected 4 guardians")
	_assert(DataDB.rooms.size() == 14, "Expected 14 authentic original SC2 rooms")

	# 2. Authentic SC2 start: choose female protagonist (艾尔), NO guardian contracted yet!
	GameState.start_new_game("female")
	_assert(GameState.hero_name == "艾尔", "Female protagonist should be 艾尔")
	_assert(not GameState.has_guardian(), "Prologue must start before guardian contract")
	_assert(GameState.weapons.size() == 2, "Starter should have 2 weapons (sword + bow)")

	# Contract guardian at ruins_b2 story beat
	GameState.contract_guardian("dinah")
	_assert(GameState.has_guardian() and GameState.guardian_id == "dinah", "Contracting dinah should succeed")

	# 3. 3rd-gen Forge -> Enhance -> Secret Art -> Dismantle loop
	GameState.gold = 2000
	GameState.add_material("sc3_ore_00", 10)
	GameState.add_material("sc3_ore_03", 4)
	GameState.add_material("sc3_mat_06", 3)
	GameState.add_material("sc3_ore_08", 4)

	var forge_res := GameState.forge_weapon("sc3_w160", "sc3_mat_06")
	_assert(forge_res["ok"], "Forging 初心者钻头 with 炎结晶的碎片 should succeed")
	var drill: Dictionary = forge_res["weapon"]
	_assert(drill["affix_id"] == "affix_flame", "Forged weapon should inherit affix_flame")

	var base_atk := int(GameState.get_weapon_stats(drill)["atk"])
	var e1 := GameState.enhance_weapon(drill["uid"])
	var e2 := GameState.enhance_weapon(drill["uid"])
	_assert(e1["ok"] and e2["ok"], "Enhancing drill to +2 should succeed")
	var enh_atk := int(GameState.get_weapon_stats(drill)["atk"])
	_assert(enh_atk > base_atk, "Enhanced ATK (%d) must exceed base ATK (%d)" % [enh_atk, base_atk])

	GameState.unlocked_secret_arts["art_weapon_shatter"] = true
	_assert(GameState.assign_secret_art(drill["uid"], "art_weapon_shatter"), "Assigning universal secret art should succeed")

	var gold_before_dis := GameState.gold
	var dis_res := GameState.dismantle_weapon(drill["uid"])
	_assert(dis_res["ok"], "Dismantling drill should succeed")
	_assert(GameState.gold > gold_before_dis, "Dismantling should refund gold")
	_assert(dis_res["materials"].has("sc3_ore_08"), "Dismantling +2 weapon should return 大铁矿石 bonus")
	_assert(dis_res["materials"].size() >= 2, "Dismantling +2 affixed weapon should extract affix material")

	# 4. Save / Load round-trip
	var snap := GameState.to_save_dict()
	var saved_gold := GameState.gold
	GameState.gold = 1
	GameState.from_save_dict(snap)
	_assert(GameState.gold == saved_gold, "Save/Load round-trip must restore gold")

	# 5. Exploration camera 2.0x zoom, chest solid -> open -> disappears, AND ALL 14 ROOM EXITS ENTERABLE!
	var exp_scene := ExplorationScene.new()
	add_child(exp_scene)
	exp_scene.load_room("smithery")
	_assert(exp_scene._camera.zoom == Vector2(2.0, 2.0), "Camera zoom must stay locked at 2.0x GBA view")
	var chest_tile: Vector2i = exp_scene._prop_nodes["chest_home_starter"]["tile"]
	_assert(exp_scene._is_tile_blocked(chest_tile), "Unopened chest tile must be solid")
	_assert(exp_scene.open_chest("chest_home_starter"), "Opening chest should succeed")
	_assert(not exp_scene._is_tile_blocked(chest_tile), "Opened chest collision must vanish immediately")

	# Verify EVERY SINGLE EXIT across all 14 rooms triggers transition cleanly!
	GameState.flags["boss_vanguard_knight_defeated"] = true
	GameState.flags["boss_iron_crusher_defeated"] = true
	GameState.flags["boss_thunder_mech_defeated"] = true
	var tested_exits := 0
	for rid in DataDB.rooms.keys():
		var rdata: Dictionary = DataDB.rooms[rid]
		for ex in rdata.get("exits", []):
			exp_scene.load_room(rid)
			exp_scene._exit_cooldown = 0.0
			var t0: Array = ex["tiles"][0]
			exp_scene.player_pos = exp_scene._tile_to_world(Vector2i(int(t0[0]), int(t0[1])))
			exp_scene._check_exits()
			_assert(exp_scene.room_id == ex["target_room"], "Exit %s -> %s failed!" % [rid, ex["target_room"]])
			tested_exits += 1
	_assert(tested_exits >= 26, "Expected >=26 room transitions verified, got %d" % tested_exits)

	# 6. Battle HUD hidden outside battle, Bust-on-screen Dialogue, SC3 Accessories, PauseMenu Cancel
	var b_scene := SideBattleScene.new()
	add_child(b_scene)
	_assert(not b_scene._hud_layer.visible, "Battle HUD CanvasLayer must stay hidden outside battle")
	var dlg := DialogueOverlay.new()
	add_child(dlg)
	dlg.play_lines(DataDB.cutscenes["opening_intro"]["lines"])
	_assert(dlg._card.size.x >= 1000.0 and dlg._card.size.y >= 170.0, "Dialogue card must stay spacious")
	_assert(dlg._bust_right.visible, "Summon Night style speaker bust must appear on-screen above dialogue box")
	GameState.gold = 5000
	_assert(GameState.buy_accessory("sc3_acc_12"), "Buying authentic SC3 accessory should succeed")
	GameState.equip_accessory("sc3_acc_12")
	_assert(GameState.get_effective_max_hp() > GameState.max_hp, "Equipped SC3 accessory must boost effective Max HP")

	var pmenu := PauseMenu.new()
	add_child(pmenu)
	pmenu.open()
	pmenu.request_return_to_title()
	_assert(pmenu.is_confirm_visible(), "Confirm modal should be visible")
	pmenu.cancel_return_to_title()
	_assert(not pmenu.is_confirm_visible() and pmenu.visible, "Cancel must keep PauseMenu visible without black screen")

	if _failures.is_empty():
		print("INTEGRATION_SMOKE_PASS exits_verified=%d" % tested_exits)
		get_tree().quit(0)
	else:
		print("INTEGRATION_SMOKE_FAIL count=%d" % _failures.size())
		get_tree().quit(1)
