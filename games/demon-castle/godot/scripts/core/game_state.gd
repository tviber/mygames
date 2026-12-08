extends Node

signal state_changed

const SAVE_PATH := "user://blood_summon_save.json"
const SAVE_VERSION := 2
const MAX_LEVEL := 99
const STAT_KEYS := ["hp", "mp", "atk", "def", "mag", "mdef", "spd", "luck"]

var current_room := "gate-approach"
var player_tile := Vector2i(-1, -1)
var player_direction := "down"
var last_sanctuary := "gate-approach"
var chapter := 1
var gold := 80
var party: Dictionary = {}
var active_party: Array = []
var inventory: Dictionary = {}
var equipment_bag: Dictionary = {}
var flags: Dictionary = {}
var visited: Dictionary = {}
var event_seen: Dictionary = {}
var encounter_meter := 0
var steps_taken := 0
var play_seconds := 0.0
var settings := {"auto_battle": false, "music": true, "sfx": true, "music_volume": 0.72, "sfx_volume": 0.82}
var created_at := 0
var updated_at := 0
var save_exists := false
var _clock_accumulator := 0.0


func _ready() -> void:
	save_exists = FileAccess.file_exists(SAVE_PATH)
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_clock_accumulator += delta
	if _clock_accumulator >= 1.0:
		play_seconds += _clock_accumulator
		_clock_accumulator = 0.0


func new_game() -> void:
	current_room = "gate-approach"
	player_tile = Vector2i(-1, -1)
	player_direction = "down"
	last_sanctuary = current_room
	chapter = 1
	gold = 80
	party = {
		"kong": new_hero_state("kong"),
		"helen": new_hero_state("helen")
	}
	active_party = ["kong", "helen"]
	inventory = {"potion": 3, "ether": 2, "holy-water": 1}
	equipment_bag = {}
	flags = {}
	visited = {current_room: true}
	event_seen = {}
	encounter_meter = 0
	steps_taken = 0
	play_seconds = 0.0
	settings = {
		"auto_battle": false,
		"music": bool(settings.get("music", true)),
		"sfx": bool(settings.get("sfx", true)),
		"music_volume": float(settings.get("music_volume", 0.72)),
		"sfx_volume": float(settings.get("sfx_volume", 0.82)),
	}
	created_at = Time.get_unix_time_from_system()
	updated_at = created_at
	_apply_default_spawn()
	save_exists = true
	save_game()
	state_changed.emit()


func new_hero_state(character_id: String, level_override: int = -1) -> Dictionary:
	var def: Dictionary = DataDB.characters.get(character_id, {})
	var level: int = int(def.get("startLevel", 1))
	if level_override > 0:
		level = level_override
	var hero := {
		"level": level,
		"xp": 0,
		"hp": 1,
		"mp": 1,
		"equipment": def.get("startingEquipment", {}).duplicate(true)
	}
	var stats := effective_hero_stats_for(character_id, hero)
	hero["hp"] = int(stats.get("hp", 1))
	hero["mp"] = int(stats.get("mp", 1))
	return hero


func effective_hero_stats_for(character_id: String, hero: Dictionary) -> Dictionary:
	var def: Dictionary = DataDB.characters.get(character_id, {})
	var base: Dictionary = def.get("base", {})
	var growth: Dictionary = def.get("growth", {})
	var start_level := maxi(1, int(def.get("startLevel", 1)))
	var level := maxi(start_level, int(hero.get("level", start_level)))
	var stats := {}
	for stat in STAT_KEYS:
		stats[stat] = int(base.get(stat, 0))
	var level_table: Variant = def.get("levelTable", [])
	if level_table is Array and not (level_table as Array).is_empty():
		var rows: Array = level_table
		var table_start := int(def.get("levelTableStart", start_level))
		for lv in range(start_level + 1, level + 1):
			var row_idx := clampi(lv - table_start, 0, rows.size() - 1)
			var row: Array = rows[row_idx]
			if row.size() >= 8:
				stats["hp"] = int(stats["hp"]) + int(row[1])
				stats["mp"] = int(stats["mp"]) + int(row[2])
				stats["atk"] = int(stats["atk"]) + int(row[3])
				stats["mag"] = int(stats["mag"]) + int(row[4])
				stats["def"] = int(stats["def"]) + int(row[5])
				stats["mdef"] = int(stats["mdef"]) + int(row[6])
				stats["spd"] = int(stats["spd"]) + int(row[7])
				stats["luck"] = int(stats["spd"])
	else:
		var offset: int = maxi(0, level - start_level)
		for stat in STAT_KEYS:
			stats[stat] = roundi(float(base.get(stat, 0)) + float(growth.get(stat, 0)) * offset)
	var equipped: Dictionary = hero.get("equipment", {})
	for slot in ["weapon", "armor", "relic"]:
		var equipment_id: String = str(equipped.get(slot, ""))
		var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
		var bonus: Dictionary = piece.get("bonus", {})
		for stat in bonus.keys():
			if str(stat).ends_with("_pct") or str(stat) in ["crit", "dodge", "flee"]:
				continue
			stats[stat] = int(stats.get(stat, 0)) + int(bonus[stat])
		if slot == "armor" and not bonus.has("mdef") and bonus.has("mag"):
			stats["mdef"] = int(stats.get("mdef", 0)) + int(bonus["mag"])
	for stat in STAT_KEYS:
		var pct_key := "%s_pct" % stat
		for slot in ["weapon", "armor", "relic"]:
			var piece: Dictionary = DataDB.equipment.get(str(equipped.get(slot, "")), {})
			var bonus: Dictionary = piece.get("bonus", {})
			if bonus.has(pct_key):
				stats[stat] = roundi(float(stats.get(stat, 0)) * (1.0 + float(bonus[pct_key]) / 100.0))
	for stat in ["crit", "dodge", "flee"]:
		stats["%s_bonus" % stat] = 0
		for slot in ["weapon", "armor", "relic"]:
			var piece: Dictionary = DataDB.equipment.get(str(equipped.get(slot, "")), {})
			var bonus: Dictionary = piece.get("bonus", {})
			stats["%s_bonus" % stat] = int(stats["%s_bonus" % stat]) + int(bonus.get(stat, 0))
	return stats


func effective_hero_stats(character_id: String) -> Dictionary:
	var hero: Dictionary = party.get(character_id, {})
	if hero.is_empty():
		return effective_hero_stats_for(character_id, new_hero_state(character_id))
	return effective_hero_stats_for(character_id, hero)


func active_heroes() -> Array:
	return active_party.filter(func(id): return party.has(id))


func party_heroes() -> Array:
	var result := []
	for id in DataDB.character_order:
		if party.has(id):
			result.append(id)
	return result


func recruit_hero(character_id: String, forced_level: int = -1) -> Dictionary:
	if party.has(character_id):
		return party[character_id]
	var recruited := party_heroes()
	var average_level := float(DataDB.characters.get(character_id, {}).get("startLevel", 1))
	if not recruited.is_empty():
		var total := 0
		for id in recruited:
			total += int(party[id].get("level", 1))
		average_level = float(total) / recruited.size()
	var start_level := int(DataDB.characters.get(character_id, {}).get("startLevel", 1))
	var level := clampi(max(start_level, roundi(average_level)), 1, MAX_LEVEL)
	if forced_level > 0:
		level = clampi(forced_level, 1, MAX_LEVEL)
	var hero := new_hero_state(character_id, level)
	party[character_id] = hero
	if active_party.size() < 3:
		active_party.append(character_id)
	return hero


func add_experience(amount: int) -> Array:
	var level_ups := []
	for id in party_heroes():
		var hero: Dictionary = party[id]
		hero["xp"] = int(hero.get("xp", 0)) + amount
		var guard := 0
		while (
			int(hero.get("level", 1)) < MAX_LEVEL
			and int(hero.get("xp", 0)) >= xp_for_next_level(int(hero.get("level", 1)), id)
			and guard < 50
		):
			hero["xp"] = int(hero.get("xp", 0)) - xp_for_next_level(int(hero.get("level", 1)), id)
			var next_lv := int(hero.get("level", 1)) + 1
			hero["level"] = next_lv
			var stats := effective_hero_stats_for(id, hero)
			hero["hp"] = int(stats["hp"])
			hero["mp"] = int(stats["mp"])
			var learned: Array[String] = []
			var char_def: Dictionary = DataDB.characters.get(id, {})
			for raw_unlock in char_def.get("unlocks", []):
				if raw_unlock is Dictionary and int((raw_unlock as Dictionary).get("level", 0)) == next_lv:
					var sid := str((raw_unlock as Dictionary).get("skill", ""))
					var sdef: Dictionary = DataDB.skills.get(sid, {})
					var sname := str(sdef.get("name", sid))
					if not sname.is_empty():
						learned.append(sname)
			level_ups.append({"hero": id, "level": next_lv, "learned_skills": learned})
			guard += 1
		if int(hero.get("level", 1)) >= MAX_LEVEL:
			hero["xp"] = 0
	if not level_ups.is_empty():
		state_changed.emit()
	return level_ups


func xp_for_next_level(level: int, character_id: String = "kong") -> int:
	var def: Dictionary = DataDB.characters.get(character_id, {})
	var start_level := maxi(1, int(def.get("startLevel", 1)))
	var level_table: Variant = def.get("levelTable", [])
	if level_table is Array and not (level_table as Array).is_empty():
		var rows: Array = level_table
		var table_start := int(def.get("levelTableStart", start_level))
		var idx := level - table_start
		if idx >= 0 and idx < rows.size():
			var row: Array = rows[idx]
			if row.size() >= 1:
				var base_xp := maxi(1, int(row[0]))
				# Original cfg.bin repeats 5800 for Lv.20..25; keep strictly increasing past plateau
				if idx > 0:
					var prev_row: Array = rows[idx - 1]
					if prev_row.size() >= 1 and base_xp <= int(prev_row[0]):
						var plateau_start := idx
						while plateau_start > 0 and int((rows[plateau_start - 1] as Array)[0]) >= base_xp:
							plateau_start -= 1
						return base_xp + (idx - plateau_start) * 300
				return base_xp
		if idx >= rows.size():
			var last_val := maxi(1, int((rows[rows.size() - 1] as Array)[0]))
			var plateau_start := rows.size() - 1
			while plateau_start > 0 and int((rows[plateau_start - 1] as Array)[0]) >= last_val:
				plateau_start -= 1
			return last_val + (idx - plateau_start) * 300
	var n := float(maxi(0, level - 1))
	return roundi(45.0 + 18.0 * n + 10.0 * n * n + 0.35 * n * n * n)


func rest_party() -> void:
	for id in party_heroes():
		var hero: Dictionary = party[id]
		var stats := effective_hero_stats_for(id, hero)
		hero["hp"] = int(stats["hp"])
		hero["mp"] = int(stats["mp"])
	state_changed.emit()


func apply_loot(loot: Dictionary) -> Array:
	var messages := []
	if loot.has("gold"):
		var amount := int(loot["gold"])
		gold += amount
		messages.append("金币 +%d" % amount)
	for item_id in loot.get("items", {}).keys():
		var quantity := int(loot["items"][item_id])
		if DataDB.items.has(item_id) and quantity > 0:
			inventory[item_id] = int(inventory.get(item_id, 0)) + quantity
			messages.append("%s ×%d" % [DataDB.items[item_id].get("name", item_id), quantity])
	for equipment_id in loot.get("equipment", []):
		if DataDB.equipment.has(equipment_id):
			equipment_bag[equipment_id] = int(equipment_bag.get(equipment_id, 0)) + 1
			messages.append("装备：" + str(DataDB.equipment[equipment_id].get("name", equipment_id)))
	return messages


func apply_story_effects(effects: Array) -> Array:
	var messages := []
	for effect in effects:
		var type := str(effect.get("type", ""))
		var effect_id := str(effect.get("id", ""))
		match type:
			"flag":
				flags[effect_id] = true
			"recruit":
				if DataDB.characters.has(effect_id) and not party.has(effect_id):
					recruit_hero(effect_id, int(effect.get("level", -1)))
					messages.append("%s 加入了队伍" % DataDB.characters[effect_id].get("name", effect_id))
					flags["joined-" + effect_id] = true
			"item":
				var amount := int(effect.get("amount", 1))
				inventory[effect_id] = int(inventory.get(effect_id, 0)) + amount
				messages.append("%s ×%d" % [DataDB.items.get(effect_id, {}).get("name", effect_id), amount])
			"equipment":
				equipment_bag[effect_id] = int(equipment_bag.get(effect_id, 0)) + 1
				messages.append("获得装备：" + str(DataDB.equipment.get(effect_id, {}).get("name", effect_id)))
			"gold":
				var amount := int(effect.get("amount", 0))
				gold += amount
				messages.append("金币 +%d" % amount)
			"restore":
				rest_party()
				messages.append("全队生命与魔力已恢复")
			"chapter":
				chapter = max(chapter, int(effect.get("amount", chapter)))
	state_changed.emit()
	return messages


func meets_requirement(requirement: Dictionary) -> Dictionary:
	if requirement.is_empty():
		return {"ok": true, "message": ""}
	var required_flags: Array = requirement.get("flags", [])
	for flag in required_flags:
		if not flags.get(flag, false):
			return {"ok": false, "message": "圣印尚未齐鸣。"}
	var any_flags: Array = requirement.get("anyFlags", [])
	if not any_flags.is_empty():
		var found := false
		for flag in any_flags:
			if flags.get(flag, false):
				found = true
				break
		if not found:
			return {"ok": false, "message": "还没有取得对应的圣印。"}
	for item_id in requirement.get("items", []):
		if item_count(item_id) < 1:
			return {"ok": false, "message": "缺少必要的钥匙或物品。"}
	if int(requirement.get("level", 0)) > 0:
		var highest := 1
		for id in party_heroes():
			highest = max(highest, int(party[id].get("level", 1)))
		if highest < int(requirement["level"]):
			return {"ok": false, "message": "需要队伍达到 Lv.%d。" % int(requirement["level"])}
	return {"ok": true, "message": ""}


func enter_room(room_id: String, tile: Vector2i = Vector2i(-1, -1)) -> void:
	current_room = room_id
	player_tile = tile
	visited[room_id] = true
	var room: Dictionary = DataDB.room(room_id)
	if room.get("prayer", false):
		last_sanctuary = room_id
	if room.get("safe", false):
		encounter_meter = 0
	if player_tile.x < 0:
		_apply_default_spawn()
	state_changed.emit()


func _apply_default_spawn() -> void:
	var room: Dictionary = DataDB.room(current_room)
	var spawn: Array = room.get("spawn_tile", [0, 0])
	player_tile = Vector2i(int(spawn[0]), int(spawn[1]))


func item_count(item_id: String) -> int:
	return int(inventory.get(item_id, 0))


func spend_item(item_id: String) -> bool:
	var count := item_count(item_id)
	if count < 1:
		return false
	if count == 1:
		inventory.erase(item_id)
	else:
		inventory[item_id] = count - 1
	state_changed.emit()
	return true


func use_item_on_hero(item_id: String, character_id: String) -> Dictionary:
	if item_count(item_id) < 1:
		return {"ok": false, "message": "道具数量不足。"}
	if not party.has(character_id):
		return {"ok": false, "message": "找不到目标同伴。"}
	var item: Dictionary = DataDB.items.get(item_id, {})
	var use: Dictionary = item.get("use", {})
	if item.is_empty() or use.is_empty():
		return {"ok": false, "message": "该道具无法在这里直接使用。"}
	var hero: Dictionary = party[character_id]
	var hero_name := str(DataDB.characters.get(character_id, {}).get("name", character_id))
	var stats := effective_hero_stats_for(character_id, hero)
	var max_hp := maxi(1, int(stats.get("hp", 1)))
	var max_mp := maxi(0, int(stats.get("mp", 0)))
	var hp := int(hero.get("hp", max_hp))
	var mp := int(hero.get("mp", max_mp))
	var kind := str(use.get("kind", "heal"))
	match kind:
		"heal":
			if hp <= 0:
				return {"ok": false, "message": "%s 已倒下，请先使用复活道具。" % hero_name}
			if hp >= max_hp:
				return {"ok": false, "message": "%s 的生命值已满。" % hero_name}
			var next_hp := mini(max_hp, hp + int(use.get("power", 0)))
			hero["hp"] = next_hp
			spend_item(item_id)
			return {"ok": true, "message": "%s 恢复了 %d 点生命。" % [hero_name, next_hp - hp]}
		"mana":
			if hp <= 0:
				return {"ok": false, "message": "%s 已倒下，无法恢复魔力。" % hero_name}
			if mp >= max_mp:
				return {"ok": false, "message": "%s 的魔力值已满。" % hero_name}
			var next_mp := mini(max_mp, mp + int(use.get("power", 0)))
			hero["mp"] = next_mp
			spend_item(item_id)
			return {"ok": true, "message": "%s 恢复了 %d 点魔力。" % [hero_name, next_mp - mp]}
		"revive":
			if hp > 0:
				return {"ok": false, "message": "%s 并未倒下，无需复活。" % hero_name}
			var ratio := clampf(float(use.get("power", 0.45)), 0.1, 1.0)
			var revived_hp := maxi(1, roundi(float(max_hp) * ratio))
			hero["hp"] = revived_hp
			spend_item(item_id)
			return {"ok": true, "message": "%s 在圣光中苏醒（HP %d）。" % [hero_name, revived_hp]}
		"cure":
			if hp <= 0:
				return {"ok": false, "message": "%s 已倒下，请先使用复活道具。" % hero_name}
			var power := int(use.get("power", 0))
			if power > 0 and hp < max_hp:
				var healed_hp := mini(max_hp, hp + power)
				hero["hp"] = healed_hp
				spend_item(item_id)
				return {"ok": true, "message": "%s 恢复了 %d 点生命并净化了状态。" % [hero_name, healed_hp - hp]}
			return {"ok": false, "message": "%s 当前状态良好，无需使用。" % hero_name}
		_:
			return {"ok": false, "message": "该道具无法在这里直接使用。"}


func toggle_active_member(character_id: String) -> Dictionary:
	if not party.has(character_id):
		return {"ok": false, "message": "找不到该同伴。"}
	var hero_name := str(DataDB.characters.get(character_id, {}).get("name", character_id))
	if active_party.has(character_id):
		if active_party.size() <= 1:
			return {"ok": false, "message": "出战队伍至少需要 1 名成员。"}
		active_party.erase(character_id)
		state_changed.emit()
		return {"ok": true, "message": "%s 已转为待命。" % hero_name}
	if active_party.size() >= 3:
		return {"ok": false, "message": "出战队伍最多 3 人，请先将一名成员设为待命。"}
	active_party.append(character_id)
	state_changed.emit()
	return {"ok": true, "message": "%s 已加入出战队列。" % hero_name}


func set_party_leader(character_id: String) -> Dictionary:
	if not party.has(character_id):
		return {"ok": false, "message": "找不到该同伴。"}
	var hero_name := str(DataDB.characters.get(character_id, {}).get("name", character_id))
	if active_party.has(character_id):
		active_party.erase(character_id)
	elif active_party.size() >= 3:
		active_party.pop_back()
	active_party.push_front(character_id)
	state_changed.emit()
	return {"ok": true, "message": "已将 %s 设为领队。" % hero_name}


func equip_item(character_id: String, equipment_id: String) -> Dictionary:
	if not party.has(character_id) or not DataDB.equipment.has(equipment_id):
		return {"ok": false, "message": "无法装备该物品。"}
	if int(equipment_bag.get(equipment_id, 0)) < 1:
		return {"ok": false, "message": "背包中没有这件装备。"}
	var piece: Dictionary = DataDB.equipment[equipment_id]
	var slot := str(piece.get("slot", ""))
	if not ["weapon", "armor", "relic"].has(slot):
		return {"ok": false, "message": "未知的装备槽位。"}
	var hero: Dictionary = party[character_id]
	var previous := str(hero.get("equipment", {}).get(slot, ""))
	hero["equipment"][slot] = equipment_id
	equipment_bag[equipment_id] = int(equipment_bag.get(equipment_id, 0)) - 1
	if int(equipment_bag[equipment_id]) <= 0:
		equipment_bag.erase(equipment_id)
	if not previous.is_empty():
		equipment_bag[previous] = int(equipment_bag.get(previous, 0)) + 1
	var stats := effective_hero_stats_for(character_id, hero)
	hero["hp"] = mini(int(hero.get("hp", 1)), int(stats["hp"]))
	hero["mp"] = mini(int(hero.get("mp", 1)), int(stats["mp"]))
	state_changed.emit()
	return {"ok": true, "message": "装备已更换。"}


func _build_save_payload() -> Dictionary:
	updated_at = Time.get_unix_time_from_system()
	return {
		"version": SAVE_VERSION,
		"current_room": current_room,
		"player_tile": [player_tile.x, player_tile.y],
		"player_direction": player_direction,
		"last_sanctuary": last_sanctuary,
		"chapter": chapter,
		"gold": gold,
		"party": party,
		"active_party": active_party,
		"inventory": inventory,
		"equipment_bag": equipment_bag,
		"flags": flags,
		"visited": visited,
		"event_seen": event_seen,
		"encounter_meter": encounter_meter,
		"steps_taken": steps_taken,
		"play_seconds": play_seconds,
		"settings": settings,
		"created_at": created_at,
		"updated_at": updated_at
	}


func _apply_save_payload(parsed: Dictionary) -> bool:
	if int(parsed.get("version", 0)) != SAVE_VERSION:
		return false
	if not parsed.has("party") or not (parsed["party"] is Dictionary) or not parsed["party"].has("kong"):
		return false
	current_room = str(parsed.get("current_room", "gate-approach"))
	if not DataDB.rooms.has(current_room):
		current_room = "gate-approach"
	var tile: Array = parsed.get("player_tile", [-1, -1])
	player_tile = Vector2i(int(tile[0]), int(tile[1])) if tile.size() >= 2 else Vector2i(-1, -1)
	player_direction = str(parsed.get("player_direction", "down"))
	last_sanctuary = str(parsed.get("last_sanctuary", "gate-approach"))
	chapter = int(parsed.get("chapter", 1))
	gold = int(parsed.get("gold", 0))
	party = parsed.get("party", {}).duplicate(true)
	active_party = parsed.get("active_party", ["kong", "helen"]).duplicate()
	active_party = active_party.filter(func(id): return party.has(id)).slice(0, 3)
	if active_party.is_empty():
		active_party = ["kong"]
	inventory = parsed.get("inventory", {}).duplicate(true)
	equipment_bag = parsed.get("equipment_bag", {}).duplicate(true)
	flags = parsed.get("flags", {}).duplicate(true)
	visited = parsed.get("visited", {}).duplicate(true)
	event_seen = parsed.get("event_seen", {}).duplicate(true)
	encounter_meter = int(parsed.get("encounter_meter", 0))
	steps_taken = int(parsed.get("steps_taken", 0))
	play_seconds = float(parsed.get("play_seconds", 0.0))
	var loaded_settings: Variant = parsed.get("settings", {})
	settings = loaded_settings.duplicate(true) if loaded_settings is Dictionary else {}
	settings["auto_battle"] = bool(settings.get("auto_battle", false))
	settings["music"] = bool(settings.get("music", true))
	settings["sfx"] = bool(settings.get("sfx", true))
	settings["music_volume"] = clampf(float(settings.get("music_volume", 0.72)), 0.0, 1.0)
	settings["sfx_volume"] = clampf(float(settings.get("sfx_volume", 0.82)), 0.0, 1.0)
	created_at = int(parsed.get("created_at", 0))
	updated_at = int(parsed.get("updated_at", 0))
	save_exists = true
	state_changed.emit()
	return true


func save_game() -> bool:
	var payload := _build_save_payload()
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	save_exists = true
	return true


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not parsed is Dictionary:
		return false
	return _apply_save_payload(parsed)


func export_save_json() -> String:
	return JSON.stringify(_build_save_payload())


func import_save_json(raw_json: String) -> Dictionary:
	var text := raw_json.strip_edges()
	if text.is_empty():
		return {"ok": false, "message": "请先粘贴存档内容。"}
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {"ok": false, "message": "存档格式无效，无法解析 JSON。"}
	if not _apply_save_payload(parsed):
		return {"ok": false, "message": "存档版本不匹配或缺少角色数据。"}
	save_game()
	return {"ok": true, "message": "存档已导入并立即生效！"}


func has_save() -> bool:
	save_exists = FileAccess.file_exists(SAVE_PATH)
	return save_exists


func clear_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	save_exists = false
