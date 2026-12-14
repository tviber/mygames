extends Node

signal state_changed
signal mission_started(mission_id: String, text: String)
signal mission_completed(mission_id: String)

const SAVE_PATH := "user://blood_summon_save.json"
const SAVE_BAK_PATH := "user://blood_summon_save.json.bak"
const SAVE_TMP_PATH := "user://blood_summon_save.json.tmp"
const SAVE_VERSION := 3
const SLOT_COUNT := 3
const MISSION_ACTIVE := 1
const MISSION_DONE := 2
const DEFAULT_SETTINGS := {
	"auto_battle": false,
	"music": true,
	"sfx": true,
	"music_volume": 0.72,
	"sfx_volume": 0.82,
}
const MAX_LEVEL := 25
# The original battle screen places up to six party sprites (t.java y[]), and
# l.java adds the whole party to a fight, so six is the roster ceiling.
const MAX_PARTY_MEMBERS := 6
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
var missions: Dictionary = {}
var current_slot := 0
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
	missions = {}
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
	_clear_save_artifacts(false)
	save_exists = true
	if save_game():
		_clear_save_artifacts(false)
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
	# The original battle engine fields the whole party (l.java fight adds every
	# member of this.h), so a recruit fights immediately instead of waiting for
	# a bench slot that never existed in the source game.
	if not active_party.has(character_id) and active_party.size() < MAX_PARTY_MEMBERS:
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
		# Row j describes level table_start + j, so the xp needed to leave the
		# current level is stored in the next row.
		var idx := level - table_start + 1
		if idx >= 0 and idx < rows.size():
			var row: Array = rows[idx]
			if row.size() >= 1:
				return maxi(1, int(row[0]))
		if idx >= rows.size():
			return maxi(1, int((rows[rows.size() - 1] as Array)[0]))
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
	for equipment_id in requirement.get("equipment", []):
		if not owns_equipment(equipment_id):
			return {"ok": false, "message": "缺少必要的装备。"}
	if int(requirement.get("level", 0)) > 0:
		var highest := 1
		for id in party_heroes():
			highest = max(highest, int(party[id].get("level", 1)))
		if highest < int(requirement["level"]):
			return {"ok": false, "message": "需要队伍达到 Lv.%d。" % int(requirement["level"])}
	return {"ok": true, "message": ""}


func enter_room(room_id: String, tile: Vector2i = Vector2i(-1, -1), allow_chapter_advance: bool = true) -> void:
	current_room = room_id
	player_tile = tile
	visited[room_id] = true
	var room: Dictionary = DataDB.room(room_id)
	if room.get("prayer", false):
		last_sanctuary = room_id
	if allow_chapter_advance:
		var target_chapter := int(room.get("chapter", chapter))
		chapter = maxi(chapter, mini(target_chapter, chapter + 1))
	if player_tile.x < 0:
		_apply_default_spawn()
	state_changed.emit()


func room_chapter(room_id: String) -> int:
	var room: Dictionary = DataDB.room(room_id)
	return maxi(1, int(room.get("chapter", 1)))


func chapter_unlocked_for(room_id: String) -> bool:
	return room_chapter(room_id) <= chapter


func story_chapter_ceiling() -> int:
	if bool(flags.get("draculaDefeated", false)):
		return 9
	if bool(flags.get("asuraJoined", false)):
		return 7
	if bool(flags.get("sigilDawn", false)):
		return 5
	if bool(flags.get("sigilFire", false)):
		return 4
	if bool(flags.get("sigilIce", false)):
		return 3
	if bool(event_seen.get("intro-gate-aftermath", false)):
		return 2
	return 1


func sync_chapter_to_progress() -> void:
	chapter = clampi(chapter, 1, story_chapter_ceiling())


func _apply_default_spawn() -> void:
	var room: Dictionary = DataDB.room(current_room)
	var spawn: Array = room.get("spawn_tile", [0, 0])
	player_tile = Vector2i(int(spawn[0]), int(spawn[1]))


func item_count(item_id: String) -> int:
	return int(inventory.get(item_id, 0))


func has_item(item_id: String) -> bool:
	return item_count(item_id) > 0


func mission_state(mission_id: String) -> int:
	return int(missions.get(mission_id, 0))


func start_mission(mission_id: String) -> bool:
	if mission_id.is_empty() or mission_state(mission_id) != 0:
		return false
	missions[mission_id] = MISSION_ACTIVE
	mission_started.emit(mission_id, str(DataDB.mission(mission_id).get("text", "")))
	state_changed.emit()
	return true


func complete_mission(mission_id: String) -> bool:
	if mission_state(mission_id) != MISSION_ACTIVE:
		return false
	missions[mission_id] = MISSION_DONE
	mission_completed.emit(mission_id)
	state_changed.emit()
	return true


func active_missions() -> Array:
	var result := []
	for mission_id in missions.keys():
		if int(missions[mission_id]) == MISSION_ACTIVE:
			result.append(str(mission_id))
	return result


func finished_missions() -> Array:
	var result := []
	for mission_id in missions.keys():
		if int(missions[mission_id]) == MISSION_DONE:
			result.append(str(mission_id))
	return result


func owns_equipment(equipment_id: String) -> bool:
	if int(equipment_bag.get(equipment_id, 0)) > 0:
		return true
	for hero_id in party.keys():
		var equipment: Dictionary = party[hero_id].get("equipment", {})
		for slot in equipment.keys():
			if str(equipment[slot]) == equipment_id:
				return true
	return false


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


func _use_party_item(item_id: String, item: Dictionary, use: Dictionary) -> Dictionary:
	var hp_ratio := float(use.get("hp_pct", 0.0))
	var mp_ratio := float(use.get("mp_pct", 0.0))
	var changed := 0
	for hero_id in party_heroes():
		var hero: Dictionary = party[hero_id]
		var stats := effective_hero_stats_for(str(hero_id), hero)
		var max_hp := maxi(1, int(stats.get("hp", 1)))
		var max_mp := maxi(0, int(stats.get("mp", 0)))
		if int(hero.get("hp", 0)) <= 0:
			continue
		if hp_ratio > 0.0 and int(hero.get("hp", 0)) < max_hp:
			hero["hp"] = mini(max_hp, int(hero.get("hp", 0)) + roundi(float(max_hp) * hp_ratio))
			changed += 1
		if mp_ratio > 0.0 and int(hero.get("mp", 0)) < max_mp:
			hero["mp"] = mini(max_mp, int(hero.get("mp", 0)) + roundi(float(max_mp) * mp_ratio))
			changed += 1
	if changed == 0:
		return {"ok": false, "message": "全体同伴的状态良好，无需使用。"}
	spend_item(item_id)
	state_changed.emit()
	return {"ok": true, "message": "全体同伴恢复了生命与魔力。"}


func use_item_on_hero(item_id: String, character_id: String) -> Dictionary:
	if item_count(item_id) < 1:
		return {"ok": false, "message": "道具数量不足。"}
	if not party.has(character_id):
		return {"ok": false, "message": "找不到目标同伴。"}
	var item: Dictionary = DataDB.items.get(item_id, {})
	var use: Dictionary = item.get("use", {})
	if item.is_empty() or use.is_empty():
		return {"ok": false, "message": "该道具无法在这里直接使用。"}
	if str(use.get("target", "")) == "all-allies":
		return _use_party_item(item_id, item, use)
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
	if active_party.size() >= MAX_PARTY_MEMBERS:
		return {"ok": false, "message": "出战队伍最多 %d 人。" % MAX_PARTY_MEMBERS}
	active_party.append(character_id)
	state_changed.emit()
	return {"ok": true, "message": "%s 已加入出战队列。" % hero_name}


func set_party_leader(character_id: String) -> Dictionary:
	if not party.has(character_id):
		return {"ok": false, "message": "找不到该同伴。"}
	var hero_name := str(DataDB.characters.get(character_id, {}).get("name", character_id))
	if not active_party.has(character_id) and active_party.size() >= MAX_PARTY_MEMBERS:
		return {"ok": false, "message": "出战队伍最多 %d 人。" % MAX_PARTY_MEMBERS}
	if active_party.has(character_id):
		active_party.erase(character_id)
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
		"missions": missions,
		"slot": current_slot,
		"steps_taken": steps_taken,
		"play_seconds": play_seconds,
		"settings": settings,
		"created_at": created_at,
		"updated_at": updated_at
	}


func _migrate_payload(parsed: Dictionary) -> Dictionary:
	var raw_version: Variant = parsed.get("version", 0)
	var version := 0
	if raw_version is int:
		version = int(raw_version)
	elif raw_version is float:
		version = int(raw_version)
	elif raw_version is String and (raw_version as String).is_valid_int():
		version = int(raw_version)
	var party_variant: Variant = parsed.get("party", null)
	var has_party := party_variant is Dictionary and (party_variant as Dictionary).has("kong")
	if version == SAVE_VERSION:
		return parsed
	if version > SAVE_VERSION:
		push_warning("存档版本 %d 高于当前支持版本 %d，无法加载。" % [version, SAVE_VERSION])
		return {}
	if version == 1 or version == 2 or (not parsed.has("version") and has_party):
		if not has_party:
			push_warning("旧版存档缺少角色数据，无法迁移。")
			return {}
		return _upgrade_legacy_payload(parsed)
	push_warning("无法识别的存档版本：%s" % str(raw_version))
	return {}


func _upgrade_legacy_payload(parsed: Dictionary) -> Dictionary:
	var upgraded: Dictionary = parsed.duplicate(true)
	var defaults := {
		"current_room": "gate-approach",
		"player_tile": [-1, -1],
		"player_direction": "down",
		"last_sanctuary": "gate-approach",
		"chapter": 1,
		"gold": 0,
		"active_party": ["kong", "helen"],
		"steps_taken": 0,
		"play_seconds": 0.0,
		"created_at": 0,
		"updated_at": 0,
	}
	for key in defaults:
		if not upgraded.has(key) or upgraded[key] == null:
			upgraded[key] = defaults[key]
	for key in ["inventory", "equipment_bag", "flags", "visited", "event_seen", "missions"]:
		if not (upgraded.get(key) is Dictionary):
			upgraded[key] = {}
	if not (upgraded.get("active_party") is Array):
		upgraded["active_party"] = ["kong", "helen"]
	var raw_tile: Variant = upgraded.get("player_tile", null)
	if not (raw_tile is Array) or (raw_tile as Array).size() < 2:
		upgraded["player_tile"] = [-1, -1]
	var merged_settings: Dictionary = {}
	var raw_settings: Variant = upgraded.get("settings", null)
	if raw_settings is Dictionary:
		merged_settings = (raw_settings as Dictionary).duplicate(true)
	for setting_key in DEFAULT_SETTINGS:
		if not merged_settings.has(setting_key) or merged_settings[setting_key] == null:
			merged_settings[setting_key] = DEFAULT_SETTINGS[setting_key]
	upgraded["settings"] = merged_settings
	upgraded["version"] = SAVE_VERSION
	return upgraded


func _apply_save_payload(parsed: Dictionary) -> bool:
	var migrated := _migrate_payload(parsed)
	if migrated.is_empty():
		return false
	if not migrated.has("party") or not (migrated["party"] is Dictionary):
		return false
	if not (migrated["party"] as Dictionary).has("kong"):
		return false
	current_room = str(migrated.get("current_room", "gate-approach"))
	if not DataDB.rooms_walk.has(current_room):
		current_room = "gate-approach"
	var tile: Array = migrated.get("player_tile", [-1, -1])
	player_tile = Vector2i(int(tile[0]), int(tile[1])) if tile.size() >= 2 else Vector2i(-1, -1)
	player_direction = str(migrated.get("player_direction", "down"))
	last_sanctuary = str(migrated.get("last_sanctuary", "gate-approach"))
	chapter = int(migrated.get("chapter", 1))
	gold = int(migrated.get("gold", 0))
	party = migrated.get("party", {}).duplicate(true)
	active_party = migrated.get("active_party", ["kong", "helen"]).duplicate()
	active_party = active_party.filter(func(id): return party.has(id))
	active_party = active_party.slice(0, MAX_PARTY_MEMBERS)
	if active_party.is_empty():
		active_party = ["kong"]
	inventory = migrated.get("inventory", {}).duplicate(true)
	equipment_bag = migrated.get("equipment_bag", {}).duplicate(true)
	flags = migrated.get("flags", {}).duplicate(true)
	visited = migrated.get("visited", {}).duplicate(true)
	event_seen = migrated.get("event_seen", {}).duplicate(true)
	var raw_missions: Variant = migrated.get("missions", {})
	missions = {}
	if raw_missions is Dictionary:
		for mission_id in (raw_missions as Dictionary).keys():
			var state := int((raw_missions as Dictionary)[mission_id])
			if state == MISSION_ACTIVE or state == MISSION_DONE:
				missions[str(mission_id)] = state
	sync_chapter_to_progress()
	steps_taken = int(migrated.get("steps_taken", 0))
	play_seconds = float(migrated.get("play_seconds", 0.0))
	var loaded_settings: Variant = migrated.get("settings", {})
	settings = loaded_settings.duplicate(true) if loaded_settings is Dictionary else {}
	settings["auto_battle"] = bool(settings.get("auto_battle", false))
	settings["music"] = bool(settings.get("music", true))
	settings["sfx"] = bool(settings.get("sfx", true))
	settings["music_volume"] = clampf(float(settings.get("music_volume", 0.72)), 0.0, 1.0)
	settings["sfx_volume"] = clampf(float(settings.get("sfx_volume", 0.82)), 0.0, 1.0)
	created_at = int(migrated.get("created_at", 0))
	updated_at = int(migrated.get("updated_at", 0))
	save_exists = true
	state_changed.emit()
	return true


func slot_path(slot: int) -> String:
	if slot <= 0:
		return SAVE_PATH
	return "user://blood_summon_save_%d.json" % (slot + 1)


func _slot_bak_path(slot: int) -> String:
	return slot_path(slot) + ".bak"


func _slot_tmp_path(slot: int) -> String:
	return slot_path(slot) + ".tmp"


func save_game() -> bool:
	return save_slot(current_slot)


func save_slot(slot: int) -> bool:
	var slot_index := clampi(slot, 0, SLOT_COUNT - 1)
	var payload := _build_save_payload()
	payload["slot"] = slot_index
	var save_path := slot_path(slot_index)
	var bak_path := _slot_bak_path(slot_index)
	var tmp_path := _slot_tmp_path(slot_index)
	var tmp_global := ProjectSettings.globalize_path(tmp_path)
	var save_global := ProjectSettings.globalize_path(save_path)
	var bak_global := ProjectSettings.globalize_path(bak_path)
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_warning("无法写入临时存档文件，保留原有正式存档。")
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(tmp_path))
	if not (parsed is Dictionary):
		push_warning("临时存档校验失败，保留原有正式存档。")
		DirAccess.remove_absolute(tmp_global)
		return false
	if FileAccess.file_exists(save_path):
		if FileAccess.file_exists(bak_path):
			DirAccess.remove_absolute(bak_global)
		var copy_error := DirAccess.copy_absolute(save_global, bak_global)
		if copy_error != OK:
			push_warning("备份旧存档失败，保留原有正式存档。")
			DirAccess.remove_absolute(tmp_global)
			return false
		var remove_error := DirAccess.remove_absolute(save_global)
		if remove_error != OK:
			push_warning("清理旧存档失败，保留原有正式存档。")
			DirAccess.remove_absolute(tmp_global)
			return false
	var rename_error := DirAccess.rename_absolute(tmp_global, save_global)
	if rename_error != OK:
		push_warning("替换正式存档失败，尝试从备份恢复。")
		if FileAccess.file_exists(bak_path):
			DirAccess.copy_absolute(bak_global, save_global)
		DirAccess.remove_absolute(tmp_global)
		save_exists = FileAccess.file_exists(slot_path(current_slot))
		return false
	save_exists = FileAccess.file_exists(slot_path(current_slot))
	return true


func load_game() -> bool:
	return load_slot(current_slot)


func load_slot(slot: int) -> bool:
	var slot_index := clampi(slot, 0, SLOT_COUNT - 1)
	if _apply_save_file(slot_path(slot_index)):
		current_slot = slot_index
		save_exists = true
		return true
	if FileAccess.file_exists(_slot_bak_path(slot_index)) and _apply_save_file(_slot_bak_path(slot_index)):
		push_warning("正式存档不可用，已从备份存档恢复。")
		current_slot = slot_index
		save_exists = true
		return true
	push_warning("正式存档与备份存档均无法读取。")
	return false


func slot_summary(slot: int) -> Dictionary:
	var slot_index := clampi(slot, 0, SLOT_COUNT - 1)
	var path := slot_path(slot_index)
	if not FileAccess.file_exists(path):
		return {"slot": slot_index, "exists": false}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {"slot": slot_index, "exists": false, "corrupted": true}
	var data: Dictionary = parsed
	var heroes: Array = []
	var party_value: Variant = data.get("party", {})
	if party_value is Dictionary:
		for hero_id in (party_value as Dictionary).keys():
			var hero: Dictionary = (party_value as Dictionary)[hero_id]
			heroes.append({"id": str(hero_id), "level": int(hero.get("level", 1))})
	var room_id := str(data.get("current_room", ""))
	return {
		"slot": slot_index,
		"exists": true,
		"room": room_id,
		"room_name": DataDB.room_display_name(room_id),
		"gold": int(data.get("gold", 0)),
		"play_seconds": float(data.get("play_seconds", 0.0)),
		"updated_at": int(data.get("updated_at", 0)),
		"heroes": heroes,
	}


func delete_slot(slot: int) -> void:
	var slot_index := clampi(slot, 0, SLOT_COUNT - 1)
	_clear_slot_artifacts(slot_index, true)
	if slot_index == current_slot:
		save_exists = false


func _apply_save_file(path: String) -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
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
	save_exists = FileAccess.file_exists(slot_path(current_slot))
	return save_exists


func any_slot_saved() -> bool:
	for slot_index in SLOT_COUNT:
		if FileAccess.file_exists(slot_path(slot_index)):
			return true
	return false


func clear_save() -> void:
	delete_slot(current_slot)


func _clear_save_artifacts(remove_save: bool) -> void:
	_clear_slot_artifacts(current_slot, remove_save)


func _clear_slot_artifacts(slot: int, remove_save: bool) -> void:
	var paths: Array[String] = [_slot_bak_path(slot), _slot_tmp_path(slot)]
	if remove_save:
		paths.append(slot_path(slot))
	for path in paths:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
