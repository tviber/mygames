extends Node

const HEROES := {1: "kong", 2: "helen", 3: "william", 4: "simpe", 5: "barbara", 6: "asura"}
const BATTLE_SOURCES := {
	"demonCrossDefeated": "4:hotspot:1", "iceDemonsDefeated": "29:hotspot:1",
	"iceApostleDefeated": "31:hotspot:1", "fireApostleDefeated": "38:hotspot:1",
	"fireSpiritsDefeated": "40:hotspot:3", "williamFreed": "55:hotspot:1",
}


func on_enter_room(room_id: String) -> Dictionary:
	var scene := DataDB.active_scene_for_room(room_id)
	var scripts: Dictionary = DataDB.original_services.get("entry_scripts", {})
	if not scripts.has(str(scene)):
		return {}
	return _resolve(scene, "entry", scripts[str(scene)], {})


func on_interact(room_id: String, interaction: Dictionary) -> Dictionary:
	var data: Dictionary = interaction.get("data", interaction)
	var npc := DataDB.original_npc(str(data.get("id", "")))
	if not DataDB.npc_active(room_id, npc):
		return {}
	return npc


func service_options(npc_id: String) -> Array:
	var npc := DataDB.original_npc(npc_id)
	if npc.has("dialogue_after_event") and _has_event(int(npc["dialogue_after_event"])):
		return []
	return npc.get("options", [])


func commit_npc(npc_id: String, option_index: int) -> Dictionary:
	var npc := DataDB.original_npc(npc_id)
	var scene := int(npc.get("scene", 0))
	if not DataDB.npc_active(GameState.current_room, npc):
		return _failure("这位角色已离开。")
	var options := service_options(npc_id)
	if option_index < 0 or option_index >= options.size():
		return _failure("")
	var once_flag := "npc-used:" + npc_id
	var needs_event := int(npc.get("requires_event", 0))
	if needs_event > 0 and not _has_event(needs_event):
		return _failure("请先解决附近的威胁。")
	var option: Dictionary = options[option_index]
	var action := str(option.get("action", "script"))
	if action == "decline":
		return {"ok": true, "declined": true}
	var cost := int(option.get("cost", 0))
	if GameState.gold < cost:
		return _failure("金币不足，需要 %d G。" % cost)
	if str(npc.get("service", "")) == "save":
		var saved := GameState.save_game()
		return {"ok": saved, "message": "进度已保存。" if saved else "保存失败，请重试。"}
	if action == "save":
		return {"ok": GameState.save_game(), "message": "存档。"}
	if action == "heal":
		GameState.gold -= cost
		GameState.rest_party()
		GameState.save_game()
		return {"ok": true, "message": "全队 HP/MP 已恢复。", "rested": true}
	if action == "teleport":
		var destination := _destination(int(option.get("scene", 0)), [])
		if destination.is_empty():
			return _failure("传送地点不可用。")
		GameState.gold -= cost
		GameState.state_changed.emit()
		return destination.merged({"ok": true, "message": "传送。"})
	var context := {
		"choice": int(option.get("choice", -1)),
		"nested_choice": npc_id in ["npc-s103-00", "npc-s046-03"],
		"pay": 1 if bool(npc.get("free_payment", false)) else -1,
		"npc_id": npc_id, "once": once_flag if bool(npc.get("once", false)) else "",
	}
	return _resolve(scene, str(npc.get("source_ref", "")), npc.get("commands", []), context)


func resolve_unlock(room_id: String, trigger: int) -> void:
	var scene := DataDB.active_scene_for_room(room_id)
	for state in _mission_changes(scene, "", {}, trigger):
		_apply_mission(state)


func resolve_victory(room_id: String, interaction: Dictionary) -> Dictionary:
	var scene := int(interaction.get("source_scene", DataDB.active_scene_for_room(room_id)))
	var key := str(BATTLE_SOURCES.get(str(interaction.get("flag", "")), ""))
	if key.is_empty() and interaction.has("source_ref"):
		key = "%d:%s" % [scene, str(interaction["source_ref"])]
	if key.is_empty() and scene in [114, 115]:
		key = "%d:hotspot:1" % scene
	if key.is_empty():
		return {}
	var source_scene := int(key.get_slice(":", 0))
	var ref := key.substr(key.find(":") + 1)
	var scripts: Dictionary = DataDB.original_services.get("victory_scripts", {})
	if not scripts.has(key):
		return {}
	var result := _resolve(source_scene, ref, scripts[key], {"result": 1, "victory": true})
	if result.get("ok", false):
		var item_id := "cross" if source_scene == 4 else "candle-flame" if source_scene == 38 else ""
		if not item_id.is_empty() and not GameState.has_item(item_id):
			GameState.apply_loot({"items": {item_id: 1}})
		if source_scene == 55:
			result.merge(_destination(107, []), true)
	return result


func _mission_changes(scene: int, source_ref: String, context: Dictionary, unlock_trigger: int = -1) -> Array:
	var result: Array = []
	for data in DataDB.missions.values():
		for command in data.get("completes", []):
			if int(command.get("scene", -1)) != scene:
				continue
			if unlock_trigger >= 0:
				var found := false
				for trigger in command.get("sets_events", []):
					if int(trigger) == unlock_trigger:
						found = true
						break
				if not found:
					continue
			elif source_ref != str(command.get("source_ref", "")):
				continue
			if _guards(command.get("guards", []), context):
				result.append({
					"id": str(data["id"]), "state": int(command["state"]),
					"index": int(command["command_index"]),
				})
	result.sort_custom(func(a, b): return int(a["index"]) < int(b["index"]))
	return result


func _apply_mission(change: Dictionary) -> bool:
	var mission_id := str(change["id"])
	if int(change["state"]) == 1:
		return GameState.start_mission(mission_id)
	return GameState.complete_mission(mission_id)


func _has_event(event_id: int) -> bool:
	return bool(GameState.flags.get("original-event-%d" % event_id, false))


func _guards(raw_guards: Array, context: Dictionary) -> bool:
	var guard_choice_count := 0
	for raw_guard in raw_guards:
		for raw_term in str(raw_guard).split("&", false):
			var term := str(raw_term)
			var negated := term.begins_with("!")
			if negated:
				term = term.substr(1)
			var satisfied := false
			if term.begins_with("event["):
				satisfied = _has_event(int(term.trim_prefix("event[").trim_suffix("]")))
			elif term.begins_with("item["):
				var parts := term.trim_prefix("item[").trim_suffix("]").split(",")
				if parts.size() != 2:
					return false
				var target := DataDB.original_item_target(int(parts[0]))
				if target.is_empty():
					return false
				satisfied = _owned(target) >= maxi(1, int(parts[1]))
			elif term.begins_with("money<"):
				satisfied = GameState.gold < int(term.trim_prefix("money<"))
			elif term.contains("="):
				var name := term.get_slice("=", 0)
				var actual := int(context.get(name, -1))
				if name == "choice":
					if bool(context.get("nested_choice", false)) and guard_choice_count == 0:
						actual = 0
					guard_choice_count += 1
				satisfied = actual == int(term.get_slice("=", 1))
			else:
				return false
			if satisfied == negated:
				return false
	return true


func _resolve(scene: int, source_ref: String, commands: Array, context: Dictionary) -> Dictionary:
	# Original guards observe pre-transaction state. All validation precedes
	# deductions and all mission states precede published event flags.
	var mission_changes := _mission_changes(scene, source_ref, context)
	var items: Array = []
	var learned: Array = []
	var triggers: Array[int] = []
	var recruit := ""
	var heal := false
	var currency := 0
	var destination := {}
	var dialogue: Array[String] = []
	var requirement_deltas := {}
	var ignored_victory_items: Array[int] = [37, 38]
	for raw in commands:
		var cmd: Dictionary = raw
		if not _guards(cmd.get("guards", []), context):
			continue
		var args: Array = cmd.get("args", [])
		match str(cmd.get("op", "")):
			"halt":
				break
			"say":
				if args.size() >= 3 and not str(args[2]).is_valid_int():
					dialogue.append(str(args[2]))
			"info":
				if args.size() > 0 and (str(args[0]).contains("获得") or str(args[0]).begins_with("找到")):
					dialogue.append(str(args[0]))
			"item":
				if args.size() != 2:
					return _failure("道具配置无效。")
				var original_id := int(args[0])
				if context.get("victory", false) and ignored_victory_items.has(original_id):
					continue
				var target := DataDB.original_item_target(original_id)
				if target.is_empty():
					return _failure("找不到原版道具 %d。" % original_id)
				var count := int(args[1])
				var target_id := str(target["target_id"])
				var remaining := int(requirement_deltas.get(target_id, _owned(target))) + count
				if remaining < 0:
					return _failure("所需材料不足。")
				requirement_deltas[target_id] = remaining
				items.append({"target": target, "count": count, "original": original_id})
			"money":
				if args.size() > 0:
					currency += int(args[0])
			"trigger":
				if args.size() > 0:
					triggers.append(int(args[0]))
			"magic":
				if args.size() < 3 or int(args[0]) != 1:
					continue
				var hero := str(HEROES.get(int(args[1]), ""))
				var skill := DataDB.original_skill_id(int(args[2]))
				if hero.is_empty() or skill.is_empty():
					return _failure("技能配置无效。")
				if not GameState.party.has(hero) and hero != recruit:
					return _failure("学习该技能的角色不在队伍中。")
				if GameState.party.has(hero) and GameState.has_service_skill(hero, skill):
					return _failure("该技能已经学会，或已有更高阶。")
				learned.append({"hero": hero, "skill": skill})
			"aplayer":
				if args.size() > 0:
					recruit = str(HEROES.get(int(args[0]), ""))
			"state":
				if args.size() > 1 and int(args[0]) == -1 and int(args[1]) == -1:
					heal = true
			"scene":
				if args.size() > 0:
					destination = _destination(int(args[0]), args)
					if destination.is_empty():
						return _failure("传送地点不可用。")
	if GameState.gold + currency < 0:
		return _failure("金币不足，需要 %d G。" % -currency)
	if scene in [22, 23, 45, 46, 103] and not source_ref.is_empty() and source_ref != "entry":
		var npc := DataDB.original_npc(str(context.get("npc_id", "")))
		if str(npc.get("service", "")) in ["magic", "enhance", "synthesis", "exchange"]:
			if items.is_empty() and learned.is_empty():
				return _failure(dialogue[-1] if not dialogue.is_empty() else "所需材料不足或条件不符。")
	if not recruit.is_empty() and GameState.party.has(recruit):
		return _failure("这位同伴已经在队伍中。")
	var commit := not items.is_empty() or not learned.is_empty() or not triggers.is_empty() 			or heal or currency != 0 or not recruit.is_empty() or not destination.is_empty()
	if not commit:
		return _failure(dialogue[-1] if not dialogue.is_empty() else "条件不符。")
	for item in items:
		_apply_item(item)
	GameState.gold += currency
	if not recruit.is_empty():
		GameState.recruit_hero(recruit)
	for skill in learned:
		GameState.grant_service_skill(str(skill["hero"]), str(skill["skill"]))
		if DataDB.skills.has(str(skill["skill"])):
			dialogue.append("已学会：" + str(DataDB.skills[str(skill["skill"])].get("name", skill["skill"])))
	if heal:
		GameState.rest_party()
	for change in mission_changes:
		_apply_mission(change)
	for trigger in triggers:
		GameState.flags["original-event-%d" % trigger] = true
	if scene == 46 and source_ref == "sprite:2":
		GameState.flags["finalSwordSynth" if int(context.get("choice", -1)) == 0 else "finalStaffSynth"] = true
		if _has_event(98):
			GameState.flags["finalWeaponSynth"] = true
	var once := str(context.get("once", ""))
	if not once.is_empty():
		GameState.flags[once] = true
	GameState.state_changed.emit()
	GameState.save_game()
	var result := {"ok": true, "message": "\n".join(dialogue), "rested": heal}
	result.merge(destination)
	return result


func _destination(scene: int, args: Array) -> Dictionary:
	var destination_room := DataDB.room_for_original_scene(scene)
	if destination_room.is_empty():
		return {}
	var result := {"destination_room": destination_room, "destination_scene": scene}
	if args.size() >= 4:
		result["destination_tile"] = Vector2i(int(args[1]), int(args[2]))
		result["destination_direction"] = ["up", "right", "down", "left"][clampi(int(args[3]), 0, 3)]
	return result


func _owned(target: Dictionary) -> int:
	var id := str(target["target_id"])
	if str(target["kind"]) != "equipment":
		return GameState.item_count(id)
	var count := int(GameState.equipment_bag.get(id, 0))
	for hero in GameState.party.values():
		for wearing in hero.get("equipment", {}).values():
			if str(wearing) == id:
				count += 1
	return count


func _apply_item(item: Dictionary) -> void:
	var target: Dictionary = item["target"]
	var id := str(target["target_id"])
	var count := int(item["count"])
	if str(target["kind"]) != "equipment":
		if count > 0:
			GameState.apply_loot({"items": {id: count}})
		else:
			GameState.inventory[id] = GameState.item_count(id) + count
		return
	if count >= 0:
		GameState.equipment_bag[id] = int(GameState.equipment_bag.get(id, 0)) + count
		return
	for ignored in range(-count):
		if int(GameState.equipment_bag.get(id, 0)) > 0:
			GameState.equipment_bag[id] = int(GameState.equipment_bag[id]) - 1
			continue
		var removed := false
		for hero_id in GameState.party:
			var hero: Dictionary = GameState.party[hero_id]
			var equipment: Dictionary = hero.get("equipment", {})
			for slot in equipment:
				if equipment[slot] == id:
					equipment[slot] = ""
					var stats := GameState.effective_hero_stats(str(hero_id))
					hero["hp"] = mini(int(hero.get("hp", 1)), int(stats.get("hp", 1)))
					hero["mp"] = mini(int(hero.get("mp", 0)), int(stats.get("mp", 0)))
					removed = true
					break
			if removed:
				break


func _failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
