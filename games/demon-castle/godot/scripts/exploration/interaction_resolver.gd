extends RefCounted

# Interaction resolver: proximity detection and execution of world
# interactables (search / synthesis / heal npc / maze switch).  Overlay
# opening and boss/battle dispatch stay on the exploration host; this module
# forwards to it through thin delegators.

var exp


func _init(host) -> void:
	exp = host


func _try_interact() -> void:
	if not exp._can_accept_world_input():
		return
	var interaction := _find_nearby_interaction()
	if interaction.is_empty():
		exp._hud.show_toast("附近没有可以互动的东西。", "sky", 1.4)
		return
	_execute_interaction(interaction)


func _execute_interaction(interaction: Dictionary) -> void:
	var director: Node = exp.get_node_or_null("/root/MissionDirector") if exp is Node else null
	if director != null and director.has_method("on_interact"):
		director.call("on_interact", exp.current_room_id, interaction)
	var type_value := str(interaction.get("type", ""))
	match type_value:
		"boss":
			exp._trigger_boss(interaction)
		"search":
			_interact_search(interaction)
		"chest":
			_interact_chest(interaction)
		"shop":
			exp._open_shop(interaction)
		"prayer":
			exp._open_prayer()
		"heal_npc":
			var heal_data: Dictionary = exp._dictionary_value(interaction.get("data", {}))
			if bool(heal_data.get("can_teleport_hut", false)):
				exp._open_fairy_service(interaction)
			else:
				_interact_heal_npc(interaction)
		"maze_switch":
			_interact_maze_switch(interaction)
		"battle":
			exp._trigger_battle_interaction(interaction)
		"synthesis":
			_interact_synthesis(interaction)
		_:
			exp._hud.show_toast("这里没有反应。", "sky", 1.2)


func _find_interaction_near_tile(tile: Vector2i) -> Dictionary:
	var check_tiles := [
		tile,
		tile + Vector2i.UP,
		tile + Vector2i.DOWN,
		tile + Vector2i.LEFT,
		tile + Vector2i.RIGHT,
	]
	if exp._boss_event_active():
		var event_tile = exp._tile_from_array(exp.room.get("event_tile", []), Vector2i(-1, -1))
		if check_tiles.has(event_tile):
			var event_value: Variant = exp.room.get("event", {})
			if event_value is Dictionary:
				return {"type": "boss", "event": event_value, "tile": event_tile}
	var interactables_value: Variant = exp.room.get("interactables", [])
	if interactables_value is Array:
		for raw_interactable in (interactables_value as Array):
			if not (raw_interactable is Dictionary):
				continue
			var interactable: Dictionary = raw_interactable
			var it_tile = exp._tile_from_array(interactable.get("tile", []), Vector2i(-1, -1))
			if not check_tiles.has(it_tile):
				continue
			var type_value := str(interactable.get("type", ""))
			if type_value == "search":
				var s_val: Variant = interactable.get("search", exp.room.get("search", {}))
				if s_val is Dictionary:
					var sid := str((s_val as Dictionary).get("id", ""))
					if not sid.is_empty() and bool(GameState.flags.get("searched_" + sid, false)):
						continue
			elif type_value == "chest":
				var c_val: Variant = interactable.get("chest", {})
				if c_val is Dictionary:
					var c_flag := str((c_val as Dictionary).get("flag", ""))
					if c_flag.is_empty():
						c_flag = str((c_val as Dictionary).get("id", ""))
					if not c_flag.is_empty() and bool(GameState.flags.get(c_flag, false)):
						continue
			elif type_value == "battle":
				var near_flag := str(interactable.get("flag", ""))
				if not near_flag.is_empty() and bool(GameState.flags.get(near_flag, false)):
					continue
			return {"type": type_value, "data": interactable, "tile": it_tile}
	return {}


func _find_nearby_interaction() -> Dictionary:
	var search_tiles := [
		exp.player_tile,
		exp.player_tile + Vector2i.UP,
		exp.player_tile + Vector2i.DOWN,
		exp.player_tile + Vector2i.LEFT,
		exp.player_tile + Vector2i.RIGHT,
	]
	if exp._boss_event_active():
		var event_tile = exp._tile_from_array(exp.room.get("event_tile", []), Vector2i(-1, -1))
		if search_tiles.has(event_tile):
			var event_value: Variant = exp.room.get("event", {})
			if event_value is Dictionary:
				var event_data: Dictionary = event_value
				return {
					"type": "boss",
					"event": event_data,
					"tile": event_tile,
				}
	var interactables_value: Variant = exp.room.get("interactables", [])
	if interactables_value is Array:
		var interactables: Array = interactables_value
		for raw_interactable in interactables:
			if not (raw_interactable is Dictionary):
				continue
			var interactable: Dictionary = raw_interactable
			var interactable_tile = exp._tile_from_array(interactable.get("tile", []), Vector2i(-1, -1))
			if not search_tiles.has(interactable_tile):
				continue
			var type_value := str(interactable.get("type", ""))
			if type_value == "search":
				var search_value: Variant = interactable.get("search", exp.room.get("search", {}))
				if not (search_value is Dictionary):
					continue
				var search_data: Dictionary = search_value
				var search_id := str(search_data.get("id", ""))
				if bool(GameState.flags.get("searched_" + search_id, false)):
					continue
			elif type_value == "chest":
				var chest_value: Variant = interactable.get("chest", {})
				if not (chest_value is Dictionary):
					continue
				var chest_data: Dictionary = chest_value
				var chest_flag := str(chest_data.get("flag", ""))
				if chest_flag.is_empty():
					chest_flag = str(chest_data.get("id", ""))
				if bool(GameState.flags.get(chest_flag, false)):
					continue
			elif type_value == "battle":
				var nearby_flag := str(interactable.get("flag", ""))
				if not nearby_flag.is_empty() and bool(GameState.flags.get(nearby_flag, false)):
					continue
			return {
				"type": type_value,
				"data": interactable,
				"tile": interactable_tile,
			}
	return {}


func _interact_search(interaction: Dictionary) -> void:
	var interactable = exp._dictionary_value(interaction.get("data", {}))
	var search_data = exp._dictionary_value(interactable.get("search", exp.room.get("search", {})))
	if search_data.is_empty():
		search_data = exp._dictionary_value(exp.room.get("search", {}))
	if search_data.is_empty():
		exp._hud.show_toast("这里已经没有可以调查的东西。", "sky", 1.6)
		return
	var search_id := str(search_data.get("id", ""))
	if search_id.is_empty():
		search_id = "%s-%d-%d" % [exp.current_room_id, exp.player_tile.x, exp.player_tile.y]
	var flag := "searched_" + search_id
	if bool(GameState.flags.get(flag, false)):
		exp._hud.show_toast("这个角落已经调查过了。", "sky", 1.8)
		return
	var required_flag := str(search_data.get("requiresFlag", ""))
	if not required_flag.is_empty() and not bool(GameState.flags.get(required_flag, false)):
		exp._hud.show_toast(str(search_data.get("lockedMessage", "必须合成最终武器才能开启终极宝箱。")), "rose", 2.4)
		return
	var loot = exp._dictionary_value(search_data.get("loot", {}))
	var rewards: Array = GameState.apply_loot(loot)
	GameState.flags[flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	exp._rebuild_markers()
	exp._hud.refresh_world_hud(exp.room)
	exp._update_context_prompt()
	var title_value := str(search_data.get("label", "调查"))
	var body := str(search_data.get("description", ""))
	if body.is_empty():
		body = "你仔细调查了这里。"
	var reward_lines: Array[String] = []
	for raw_reward in rewards:
		reward_lines.append("• " + str(raw_reward))
	if not reward_lines.is_empty():
		body += "\n\n获得\n" + "\n".join(reward_lines)
	exp._hud.set_controls_enabled(false)
	exp._hud.show_message(title_value, body, "gold")


func _interact_chest(interaction: Dictionary) -> void:
	var interactable = exp._dictionary_value(interaction.get("data", {}))
	var chest_data = exp._dictionary_value(interactable.get("chest", {}))
	if chest_data.is_empty():
		exp._hud.show_toast("这里已经没有宝箱了。", "sky", 1.6)
		return
	var chest_id := str(chest_data.get("id", ""))
	var flag := str(chest_data.get("flag", ""))
	if flag.is_empty():
		flag = chest_id
	if not flag.is_empty() and bool(GameState.flags.get(flag, false)):
		exp._hud.show_toast("这个宝箱已经打开了。", "sky", 1.6)
		return
	var required_flag := str(chest_data.get("requiresFlag", ""))
	if not required_flag.is_empty() and not bool(GameState.flags.get(required_flag, false)):
		exp._hud.show_toast(str(chest_data.get("lockedMessage", "这个宝箱暂时无法开启。")), "rose", 2.4)
		return
	var loot = exp._dictionary_value(chest_data.get("loot", {}))
	var rewards: Array = GameState.apply_loot(loot)
	GameState.flags[flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	exp._rebuild_markers()
	exp._hud.refresh_world_hud(exp.room)
	exp._update_context_prompt()
	AudioManager.play_sfx("confirm")
	var title_value := str(chest_data.get("label", "开启宝箱"))
	var body := "你打开了宝箱。"
	var reward_lines: Array[String] = []
	for raw_reward in rewards:
		reward_lines.append("• " + str(raw_reward))
	if not reward_lines.is_empty():
		body += "\n\n获得\n" + "\n".join(reward_lines)
	exp._hud.set_controls_enabled(false)
	exp._hud.show_message(title_value, body, "gold")


func _interact_synthesis(interaction: Dictionary) -> void:
	var data = exp._dictionary_value(interaction.get("data", {}))
	var label := str(data.get("label", "精灵王"))
	var flag := str(data.get("flag", "finalWeaponSynth"))
	if bool(GameState.flags.get(flag, false)):
		exp._hud.show_toast("%s已经为你铸成最终武器。" % label, "gold", 2.0)
		return
	var required_equipment: Array = data.get("requiresEquipment", [])
	var required_items: Dictionary = data.get("requiresItems", {})
	var missing: Array[String] = []
	for raw_id in required_equipment:
		var equipment_id := str(raw_id)
		if not GameState.owns_equipment(equipment_id):
			missing.append(str(DataDB.equipment.get(equipment_id, {}).get("name", equipment_id)))
	for raw_item in required_items.keys():
		var item_id := str(raw_item)
		if GameState.item_count(item_id) < maxi(1, int(required_items[item_id])):
			missing.append(str(DataDB.items.get(item_id, {}).get("name", item_id)))
	if not missing.is_empty():
		exp._hud.show_toast("%s需要集齐材料：%s。" % [label, "、".join(missing)], "rose", 3.0)
		return
	var cost := maxi(0, int(data.get("cost", 10000)))
	if GameState.gold < cost:
		exp._hud.show_toast("金币不足，%s需要 %d G。" % [label, cost], "rose", 2.2)
		return
	for raw_id in required_equipment:
		_consume_equipment(str(raw_id))
	for raw_item in required_items.keys():
		var item_id := str(raw_item)
		GameState.inventory[item_id] = maxi(0, GameState.item_count(item_id) - maxi(1, int(required_items[item_id])))
	GameState.gold -= cost
	GameState.flags[flag] = true
	var rewards := GameState.apply_loot({"equipment": data.get("rewardEquipment", []), "items": {}, "gold": 0})
	GameState.state_changed.emit()
	GameState.save_game()
	exp._rebuild_markers()
	exp._hud.refresh_world_hud(exp.room)
	AudioManager.play_sfx("confirm")
	var reward_lines: Array[String] = []
	for line in rewards:
		reward_lines.append("• " + str(line))
	var body := "材料已交给精灵王，合成完成。\n\n获得\n" + "\n".join(reward_lines)
	exp._hud.set_controls_enabled(false)
	exp._hud.show_message(label, body, "gold")


func _consume_equipment(equipment_id: String) -> void:
	if int(GameState.equipment_bag.get(equipment_id, 0)) > 0:
		GameState.equipment_bag[equipment_id] = int(GameState.equipment_bag[equipment_id]) - 1
		return
	for hero_id in GameState.party.keys():
		var equipped: Dictionary = GameState.party[hero_id].get("equipment", {})
		for slot in equipped.keys():
			if str(equipped[slot]) == equipment_id:
				equipped[slot] = ""
				return


func _interact_heal_npc(interaction: Dictionary) -> void:
	var data = exp._dictionary_value(interaction.get("data", {}))
	var label := str(data.get("label", "治愈小精灵"))
	var cost := maxi(int(data.get("cost", 0)), 0)
	var can_save := bool(data.get("can_save", true))
	if cost > 0 and GameState.gold < cost:
		if can_save:
			GameState.save_game()
			exp._hud.show_toast("已保存进度。但金币不足，%s恢复全队需要 %d G。" % [label, cost], "rose", 2.4)
		else:
			exp._hud.show_toast("金币不足，%s需要 %d G 才能为全队疗伤。" % [label, cost], "rose", 2.2)
		return
	if cost > 0:
		GameState.gold -= cost
	# 免费小精灵（cost 0）同样要真正恢复全队，否则存档了却没治疗。
	GameState.rest_party()
	if can_save:
		GameState.save_game()
	AudioManager.play_sfx("confirm")
	exp._hud.refresh_world_hud(exp.room)
	exp._hud.play_heal_light(1.05)
	if cost == 0:
		exp._hud.show_toast("%s为你恢复了全队 HP/MP%s。" % [label, "并保存了进度" if can_save else ""], "leaf", 2.4)
	else:
		exp._hud.show_toast("%s已为全队恢复全部 HP/MP（-%d G）%s。" % [label, cost, "并保存了进度" if can_save else ""], "leaf", 2.4)


func _interact_maze_switch(interaction: Dictionary) -> void:
	var data = exp._dictionary_value(interaction.get("data", {}))
	var flag := str(data.get("flag", "mazeShiftUnlocked"))
	var label := str(data.get("label", "血月共鸣机关"))
	var message := str(data.get("message", "石壁轰然移位，隐藏捷径已经开启。"))
	if bool(GameState.flags.get(flag, false)):
		exp._hud.show_toast("%s已经启动，前方的捷径保持开启。" % label, "sky", 2.0)
		return
	GameState.flags[flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	AudioManager.play_sfx("confirm")
	exp._rebuild_markers()
	exp._update_context_prompt()
	exp._hud.set_controls_enabled(false)
	exp._hud.show_message(label, message, "gold")
