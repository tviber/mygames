extends Node

const BattleRules := preload("res://scripts/battle/battle_rules.gd")

var failures: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	_check_source_ids_and_drops()
	_check_starting_and_class_restricted_equipment()
	_check_restorative_and_save_alias()
	GameState.clear_save()
	for failure in failures:
		push_error("ORIGINAL_ITEMS_FAIL: " + failure)
	if failures.is_empty():
		print("ORIGINAL_ITEMS_OK")
	get_tree().quit(0 if failures.is_empty() else 1)


func _check_source_ids_and_drops() -> void:
	for id in [6, 7, 8, 9, 10, 11, 18, 20, 21, 22, 37, 38, 39, 108]:
		_check(not DataDB.original_item_target(id).is_empty(), "Missing original item ID " + str(id))
	_check(DataDB.original_item_target(11).get("target_id") == "golden-potion", "ID 11 must not resolve to holy water")
	_check(DataDB.original_item_target(108).get("target_id") == "holy-water", "ID 108 did not resolve to holy water")
	for source in [["boss-ice-apostle", "bone-key"], ["boss-fire-apostle", "candle-flame"], ["event-demon-cross", "cross"]]:
		var drops: Dictionary = {}
		var equipment: Array[String] = []
		BattleRules.collect_definition_drops(DataDB.enemies[source[0]], drops, equipment, DataDB.items, DataDB.equipment)
		_check(drops.get(source[1]) == 1, "%s missing guaranteed %s drop" % source)


func _check_starting_and_class_restricted_equipment() -> void:
	_check(GameState.xp_for_next_level(1) == 55, "Wrong first experience threshold")
	_check(GameState.xp_for_next_level(2) == 75, "Wrong second experience threshold")
	var kong: Dictionary = GameState.party["kong"]
	var helen: Dictionary = GameState.party["helen"]
	_check(kong["equipment"] == {"weapon": "weapon-kong-silver", "armor": "armor-kong-coat"}, "Wrong starting equipment for Kong")
	_check(helen["equipment"] == {"weapon": "weapon-helen-star", "armor": "armor-kong-coat"}, "Wrong starting equipment for Helen")
	_check(DataDB.equipment["relic-clockheart"]["name"] == "会心戒指", "Wrong name for original item 77")
	_check(DataDB.equipment["orig-item-79"]["bonus"]["mp_pct"] == -85, "Evil ring MP bonus is not a percentage")
	_check(DataDB.equipment["orig-item-85"]["bonus"]["hp_pct"] == 10, "Asura ring HP bonus is not a percentage")
	_check(DataDB.equipment["orig-item-85"]["bonus"]["mp_pct"] == 10, "Asura ring MP bonus is not a percentage")
	_check(DataDB.equipment["weapon-simpe-axe"]["elements"] == ["fire"], "Fire sword is missing its element")
	GameState.equipment_bag["weapon-helen-aurora"] = 1
	_check(not GameState.equip_item("kong", "weapon-helen-aurora")["ok"], "Kong equipped a class 2 staff")
	_check(GameState.equipment_bag["weapon-helen-aurora"] == 1, "Rejected equip consumed equipment")
	_check(GameState.equip_item("helen", "weapon-helen-aurora")["ok"], "Helen could not use class 2 equipment")
	_check(DataDB.equipment_allowed("barbara", "weapon-simpe-axe"), "Barbara is not class 1")
	_check(not DataDB.equipment_allowed("barbara", "weapon-barbara-lily"), "Barbara was treated as class 2")


func _check_restorative_and_save_alias() -> void:
	var kong: Dictionary = GameState.party["kong"]
	GameState.apply_loot({"items": {"golden-potion": 1, "orig-item-108": 2}})
	_check(GameState.item_count("holy-water") == 3, "Legacy loot did not merge with holy water")
	_check(GameState.item_count("orig-item-108") == 3, "Legacy alias did not read the canonical quantity")
	_check(not GameState.use_item_on_hero("golden-potion", "kong")["ok"], "Medicine used at full health and magic")
	_check(GameState.item_count("golden-potion") == 1, "Full health and magic consumed medicine")
	var stats := GameState.effective_hero_stats("kong")
	kong["hp"] = 1
	kong["mp"] = 0
	_check(GameState.use_item_on_hero("golden-potion", "kong")["ok"], "Single-target restorative failed")
	_check(kong["hp"] == 1 + roundi(0.6 * float(stats["hp"])), "Golden potion did not restore 60% max HP")
	_check(kong["mp"] == roundi(0.6 * float(stats["mp"])), "Golden potion did not restore 60% max MP")
	_check(GameState.item_count("golden-potion") == 0, "Successful golden potion use did not consume the item")
	var saved: Dictionary = JSON.parse_string(GameState.export_save_json())
	saved["version"] = 2
	saved["inventory"] = {"holy-water": 2, "orig-item-108": 3}
	saved["party"]["kong"]["equipment"]["weapon"] = "weapon-helen-star"
	var existing_staffs := int(GameState.equipment_bag.get("weapon-helen-star", 0))
	_check(GameState.import_save_json(JSON.stringify(saved))["ok"], "Legacy save could not be loaded")
	_check(GameState.inventory == {"holy-water": 5}, "Legacy alias quantities were not added together")
	_check(GameState.equipment_bag.get("weapon-helen-star") == existing_staffs + 1, "Incompatible legacy equipment was lost")
	_check(not GameState.party["kong"]["equipment"].has("weapon"), "Incompatible legacy equipment stayed equipped")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
