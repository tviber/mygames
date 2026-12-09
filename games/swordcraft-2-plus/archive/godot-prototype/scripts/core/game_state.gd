extends Node

signal state_changed

const SAVE_PATH := "user://swordcraft2plus_save.json"

var hero_gender: String = "male"
var hero_name: String = "艾奇"
var level: int = 1
var exp: int = 0
var hp: int = 160
var max_hp: int = 160
var mp: int = 60
var max_mp: int = 60
var base_atk: int = 14
var base_def: int = 10
var gold: int = 280

var guardian_id: String = "kuuya"
var guardian_affinity: int = 10

var current_room_id: String = "smithery"
var player_tile: Vector2i = Vector2i(8, 7)

var materials: Dictionary = {}
var consumables: Dictionary = {}
var owned_accessories: Array = []
var equipped_accessory_id: String = ""
var weapons: Array = []
var equipped_weapon_uids: Array = ["", "", ""]
var active_slot_idx: int = 0
var unlocked_recipes: Dictionary = {}
var unlocked_secret_arts: Dictionary = {}
var flags: Dictionary = {}
var _next_uid: int = 1


func start_new_game(chosen_gender: String = "male") -> void:
	level = 1
	exp = 0
	max_hp = 160
	hp = max_hp
	max_mp = 60
	mp = max_mp
	base_atk = 14
	base_def = 10
	gold = 320
	hero_gender = "female" if chosen_gender == "female" else "male"
	hero_name = "艾尔" if hero_gender == "female" else "艾奇"
	guardian_id = ""
	guardian_affinity = 10
	current_room_id = "smithery"
	player_tile = Vector2i(8, 7)
	flags.clear()
	weapons.clear()
	equipped_weapon_uids = ["", "", ""]
	active_slot_idx = 0
	_next_uid = 1

	materials = {
		"sc3_ore_00": 6,
		"sc3_ore_01": 3,
		"sc3_mat_14": 3,
		"sc3_mat_06": 2,
		"sc3_mat_02": 2,
	}
	consumables = {
		"sc3_item_00": 3,
		"sc3_item_01": 2,
		"sc3_item_08": 2,
	}
	owned_accessories = ["sc3_acc_00"]
	equipped_accessory_id = "sc3_acc_00"
	unlocked_recipes.clear()
	for r in DataDB.recipes:
		if r.get("unlocked_by_default", false):
			unlocked_recipes[r["id"]] = true

	unlocked_secret_arts.clear()
	for aid in DataDB.secret_arts.keys():
		if DataDB.secret_arts[aid].get("unlocked_by_default", false):
			unlocked_secret_arts[aid] = true

	var w1 := _create_weapon_instance("sc3_w000", "")
	var w2 := _create_weapon_instance("sc3_w200", "affix_pierce")
	weapons.append(w1)
	weapons.append(w2)
	equipped_weapon_uids[0] = w1["uid"]
	equipped_weapon_uids[1] = w2["uid"]
	active_slot_idx = 0
	state_changed.emit()


func _create_weapon_instance(recipe_id: String, affix_id: String = "") -> Dictionary:
	var rec: Dictionary = DataDB.recipes_by_id[recipe_id]
	var uid := "wpn_%d" % _next_uid
	_next_uid += 1
	var dur_bonus := 0
	if affix_id != "" and DataDB.affixes.has(affix_id):
		dur_bonus = int(DataDB.affixes[affix_id].get("dur_bonus", 0))
	var max_d := int(rec["dur"]) + dur_bonus
	return {
		"uid": uid,
		"recipe_id": recipe_id,
		"name": rec["name"],
		"weapon_class": rec["weapon_class"],
		"enhance_level": 0,
		"base_atk": int(rec["atk"]),
		"base_def": int(rec["def"]),
		"base_agl": int(rec["agl"]),
		"max_dur": max_d,
		"dur": max_d,
		"affix_id": affix_id,
		"secret_art_id": rec["secret_art_id"],
		"icon": rec["icon"],
		"broken": false,
	}


func get_weapon_by_uid(uid: String) -> Dictionary:
	for w in weapons:
		if w["uid"] == uid:
			return w
	return {}


func get_active_weapon() -> Dictionary:
	var uid: String = equipped_weapon_uids[active_slot_idx]
	var w := get_weapon_by_uid(uid)
	if not w.is_empty():
		return w
	for s_uid in equipped_weapon_uids:
		var cand := get_weapon_by_uid(s_uid)
		if not cand.is_empty():
			return cand
	return weapons[0] if not weapons.is_empty() else {}


func get_weapon_stats(w: Dictionary) -> Dictionary:
	if w.is_empty():
		return { "atk": 6, "def": 0, "agl": 0, "max_dur": 10, "break_bonus": 0.0, "lifesteal": 0.0, "crit_bonus": 0.0 }
	var enh := int(w.get("enhance_level", 0))
	var atk_add := 0
	var def_add := 0
	var dur_add := 0
	if enh > 0 and enh <= DataDB.enhance_curve.size():
		var c: Dictionary = DataDB.enhance_curve[enh - 1]
		atk_add = int(c["atk_add"])
		def_add = int(c["def_add"])
		dur_add = int(c["dur_add"])
	var atk := int(w["base_atk"]) + atk_add
	var def := int(w["base_def"]) + def_add
	var agl := int(w["base_agl"]) + enh
	var max_d := int(w["max_dur"]) + dur_add
	var break_bonus := 0.0
	var lifesteal := 0.0
	var crit_bonus := 0.0
	var aid: String = w.get("affix_id", "")
	if aid != "" and DataDB.affixes.has(aid):
		var af: Dictionary = DataDB.affixes[aid]
		var affix_scale: float = 1.0 + 0.12 * floorf(float(enh) / 3.0)
		atk = int(round(atk * (1.0 + float(af.get("bonus_atk_pct", 0.0)) * affix_scale)))
		break_bonus = float(af.get("break_bonus", 0.0)) * affix_scale
		lifesteal = float(af.get("lifesteal", 0.0)) * affix_scale
		crit_bonus = float(af.get("crit_bonus", 0.0)) * affix_scale
	if w.get("broken", false):
		atk = max(5, int(atk * 0.35))
		def = max(0, int(def * 0.35))
	return {
		"atk": atk,
		"def": def,
		"agl": agl,
		"max_dur": max_d,
		"break_bonus": break_bonus,
		"lifesteal": lifesteal,
		"crit_bonus": crit_bonus,
	}


func get_weapon_display_name(w: Dictionary) -> String:
	var n: String = w.get("name", "无武器")
	var enh := int(w.get("enhance_level", 0))
	if enh > 0:
		n += " +%d" % enh
	var aid: String = w.get("affix_id", "")
	if aid != "" and DataDB.affixes.has(aid):
		n += " [%s]" % DataDB.affixes[aid]["name"]
	if w.get("broken", false):
		n += " (破损)"
	return n


func can_forge(recipe_id: String, extra_mat_id: String = "") -> Dictionary:
	if not DataDB.recipes_by_id.has(recipe_id):
		return { "ok": false, "reason": "未知配方" }
	if not unlocked_recipes.get(recipe_id, false):
		return { "ok": false, "reason": "配方尚未解锁" }
	var rec: Dictionary = DataDB.recipes_by_id[recipe_id]
	if gold < int(rec["cost_gold"]):
		return { "ok": false, "reason": "金币不足" }
	var needed: Dictionary = rec["materials"].duplicate()
	if extra_mat_id != "":
		needed[extra_mat_id] = int(needed.get(extra_mat_id, 0)) + 1
	for mid in needed.keys():
		if int(materials.get(mid, 0)) < int(needed[mid]):
			var mname: String = DataDB.materials.get(mid, {}).get("name", mid)
			return { "ok": false, "reason": "%s不足" % mname }
	return { "ok": true, "reason": "" }


func forge_weapon(recipe_id: String, extra_mat_id: String = "") -> Dictionary:
	var chk := can_forge(recipe_id, extra_mat_id)
	if not chk["ok"]:
		return chk
	var rec: Dictionary = DataDB.recipes_by_id[recipe_id]
	gold -= int(rec["cost_gold"])
	for mid in rec["materials"].keys():
		add_material(mid, -int(rec["materials"][mid]))
	var affix_id := ""
	if extra_mat_id != "" and DataDB.materials.has(extra_mat_id):
		add_material(extra_mat_id, -1)
		affix_id = str(DataDB.materials[extra_mat_id].get("affix_id", ""))
	var inst := _create_weapon_instance(recipe_id, affix_id)
	weapons.append(inst)
	# Auto-equip into first empty slot
	for i in range(3):
		if equipped_weapon_uids[i] == "":
			equipped_weapon_uids[i] = inst["uid"]
			break
	guardian_affinity += 2
	AudioManager.play_sfx("forge")
	state_changed.emit()
	return { "ok": true, "weapon": inst }


func can_enhance(uid: String) -> Dictionary:
	var w := get_weapon_by_uid(uid)
	if w.is_empty():
		return { "ok": false, "reason": "未找到武器" }
	var cur := int(w["enhance_level"])
	if cur >= DataDB.enhance_curve.size():
		return { "ok": false, "reason": "已达最高强化 +9" }
	var step: Dictionary = DataDB.enhance_curve[cur]
	if gold < int(step["gold"]):
		return { "ok": false, "reason": "金币不足" }
	var mid: String = step["material_id"]
	var qty := int(step["material_qty"])
	if int(materials.get(mid, 0)) < qty:
		var mname: String = DataDB.materials.get(mid, {}).get("name", mid)
		return { "ok": false, "reason": "%s不足" % mname }
	return { "ok": true, "step": step }


func enhance_weapon(uid: String) -> Dictionary:
	var chk := can_enhance(uid)
	if not chk["ok"]:
		return chk
	var w := get_weapon_by_uid(uid)
	var step: Dictionary = chk["step"]
	gold -= int(step["gold"])
	add_material(step["material_id"], -int(step["material_qty"]))
	w["enhance_level"] = int(w["enhance_level"]) + 1
	w["broken"] = false
	var st := get_weapon_stats(w)
	w["dur"] = st["max_dur"]
	guardian_affinity += 1
	AudioManager.play_sfx("forge")
	state_changed.emit()
	return { "ok": true, "weapon": w }


func repair_all_weapons() -> void:
	for w in weapons:
		w["broken"] = false
		var st := get_weapon_stats(w)
		w["dur"] = st["max_dur"]
	state_changed.emit()


func dismantle_weapon(uid: String) -> Dictionary:
	if weapons.size() <= 1:
		return { "ok": false, "reason": "至少保留一把武器" }
	var idx := -1
	for i in range(weapons.size()):
		if weapons[i]["uid"] == uid:
			idx = i
			break
	if idx == -1:
		return { "ok": false, "reason": "未找到武器" }
	var w: Dictionary = weapons[idx]
	var rec: Dictionary = DataDB.recipes_by_id[w["recipe_id"]]
	var rules: Dictionary = DataDB.dismantle_rules
	var mat_ratio := float(rules.get("base_material_return_ratio", 0.65))
	var returned_mats: Dictionary = {}
	for mid in rec["materials"].keys():
		var qty: int = maxi(1, int(ceilf(float(rec["materials"][mid]) * mat_ratio)))
		add_material(mid, qty)
		returned_mats[mid] = int(returned_mats.get(mid, 0)) + qty
	var enh := int(w["enhance_level"])
	if enh >= 2:
		var bonus_ore: String = rules.get("enhance_bonus_ore_per_2_levels", "sc3_ore_08")
		var bonus_qty := int(enh / 2)
		add_material(bonus_ore, bonus_qty)
		returned_mats[bonus_ore] = int(returned_mats.get(bonus_ore, 0)) + bonus_qty
	# Extract affix core material if enhanced >= min
	var aid: String = w.get("affix_id", "")
	if aid != "" and enh >= int(rules.get("affix_core_min_enhance", 2)):
		for mid in DataDB.materials.keys():
			if DataDB.materials[mid].get("affix_id", "") == aid:
				add_material(mid, 1)
				returned_mats[mid] = int(returned_mats.get(mid, 0)) + 1
				break
	var gold_refund := int(round(float(rec["cost_gold"]) * float(rules.get("gold_refund_ratio", 0.45)))) + enh * 45
	gold += gold_refund

	weapons.remove_at(idx)
	for s in range(3):
		if equipped_weapon_uids[s] == uid:
			equipped_weapon_uids[s] = ""
	if get_active_weapon().is_empty() and not weapons.is_empty():
		equipped_weapon_uids[0] = weapons[0]["uid"]
		active_slot_idx = 0
	AudioManager.play_sfx("break")
	state_changed.emit()
	return { "ok": true, "gold": gold_refund, "materials": returned_mats }


func equip_weapon_to_slot(uid: String, slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= 3:
		return
	for i in range(3):
		if equipped_weapon_uids[i] == uid:
			equipped_weapon_uids[i] = ""
	equipped_weapon_uids[slot_idx] = uid
	active_slot_idx = slot_idx
	state_changed.emit()


func assign_secret_art(uid: String, art_id: String) -> bool:
	var w := get_weapon_by_uid(uid)
	if w.is_empty() or not unlocked_secret_arts.get(art_id, false):
		return false
	var art: Dictionary = DataDB.secret_arts[art_id]
	if art["weapon_class"] != "any" and art["weapon_class"] != w["weapon_class"]:
		return false
	w["secret_art_id"] = art_id
	state_changed.emit()
	return true


func add_material(mat_id: String, delta: int) -> void:
	var cur := int(materials.get(mat_id, 0)) + delta
	if cur <= 0:
		materials.erase(mat_id)
	else:
		materials[mat_id] = cur


func add_consumable(item_id: String, delta: int) -> void:
	var cur := int(consumables.get(item_id, 0)) + delta
	if cur <= 0:
		consumables.erase(item_id)
	else:
		consumables[item_id] = cur


func use_consumable(item_id: String) -> Dictionary:
	if int(consumables.get(item_id, 0)) <= 0 or not DataDB.consumables.has(item_id):
		return { "ok": false, "msg": "道具不足" }
	var item: Dictionary = DataDB.consumables[item_id]
	add_consumable(item_id, -1)
	var heal := int(item.get("heal_hp", 0))
	var hmp := int(item.get("heal_mp", 0))
	var rdur := int(item.get("restore_dur", 0))
	if heal > 0:
		hp = min(get_effective_max_hp(), hp + heal)
	if hmp > 0:
		mp = min(get_effective_max_mp(), mp + hmp)
	if rdur > 0:
		var w := get_active_weapon()
		if not w.is_empty():
			var st := get_weapon_stats(w)
			w["broken"] = false
			w["dur"] = min(st["max_dur"], int(w["dur"]) + rdur)
	state_changed.emit()
	return { "ok": true, "msg": "使用了 %s" % item["name"] }


func gain_exp(amount: int) -> bool:
	exp += amount
	var leveled := false
	while exp >= exp_to_next_level():
		exp -= exp_to_next_level()
		level += 1
		max_hp += 26
		hp = max_hp
		max_mp += 10
		mp = max_mp
		base_atk += 4
		base_def += 3
		leveled = true
	state_changed.emit()
	return leveled


func exp_to_next_level() -> int:
	return 60 + (level - 1) * 45 + (level - 1) * (level - 1) * 12


func full_restore() -> void:
	hp = get_effective_max_hp()
	mp = get_effective_max_mp()
	repair_all_weapons()
	state_changed.emit()



func get_accessory_bonus() -> Dictionary:
	if equipped_accessory_id != "" and DataDB.accessories.has(equipped_accessory_id):
		return DataDB.accessories[equipped_accessory_id]
	return { "atk": 0, "def": 0, "max_hp": 0, "max_mp": 0, "crit": 0.0, "break_bonus": 0.0 }


func get_effective_max_hp() -> int:
	return max_hp + int(get_accessory_bonus().get("max_hp", 0))


func get_effective_max_mp() -> int:
	return max_mp + int(get_accessory_bonus().get("max_mp", 0))


func buy_accessory(acc_id: String) -> bool:
	if not DataDB.accessories.has(acc_id) or owned_accessories.has(acc_id):
		return false
	var price := int(DataDB.accessories[acc_id]["buy_price"])
	if gold < price:
		return false
	gold -= price
	owned_accessories.append(acc_id)
	if equipped_accessory_id == "":
		equipped_accessory_id = acc_id
	state_changed.emit()
	return true


func equip_accessory(acc_id: String) -> void:
	if acc_id == "" or owned_accessories.has(acc_id):
		equipped_accessory_id = acc_id
		hp = min(hp, get_effective_max_hp())
		mp = min(mp, get_effective_max_mp())
		state_changed.emit()



func has_guardian() -> bool:
	return guardian_id != "" and flags.get("guardian_contracted", false) and DataDB.guardians_by_id.has(guardian_id)


func contract_guardian(gid: String) -> void:
	if DataDB.guardians_by_id.has(gid):
		guardian_id = gid
		flags["guardian_contracted"] = true
		guardian_affinity = 15
		state_changed.emit()


func get_hero_walk_sprite() -> String:
	return "res://assets/sprites/hero_female_walk.png" if hero_gender == "female" else "res://assets/sprites/hero_walk.png"


func get_hero_portrait() -> String:
	return "res://assets/characters/hero_female.png" if hero_gender == "female" else "res://assets/characters/hero.png"


func get_guardian() -> Dictionary:
	return DataDB.guardians_by_id.get(guardian_id, DataDB.guardians[0])


func to_save_dict() -> Dictionary:
	return {
		"level": level,
		"exp": exp,
		"hp": hp,
		"max_hp": max_hp,
		"mp": mp,
		"max_mp": max_mp,
		"base_atk": base_atk,
		"base_def": base_def,
		"gold": gold,
		"hero_gender": hero_gender,
		"hero_name": hero_name,
		"guardian_id": guardian_id,
		"guardian_affinity": guardian_affinity,
		"current_room_id": current_room_id,
		"player_tile": [player_tile.x, player_tile.y],
		"materials": materials,
		"consumables": consumables,
		"owned_accessories": owned_accessories,
		"equipped_accessory_id": equipped_accessory_id,
		"weapons": weapons,
		"equipped_weapon_uids": equipped_weapon_uids,
		"active_slot_idx": active_slot_idx,
		"unlocked_recipes": unlocked_recipes,
		"unlocked_secret_arts": unlocked_secret_arts,
		"flags": flags,
		"next_uid": _next_uid,
	}


func from_save_dict(d: Dictionary) -> void:
	level = int(d.get("level", 1))
	exp = int(d.get("exp", 0))
	max_hp = int(d.get("max_hp", 160))
	hp = int(d.get("hp", max_hp))
	max_mp = int(d.get("max_mp", 60))
	mp = int(d.get("mp", max_mp))
	base_atk = int(d.get("base_atk", 14))
	base_def = int(d.get("base_def", 10))
	gold = int(d.get("gold", 200))
	hero_gender = str(d.get("hero_gender", "male"))
	hero_name = str(d.get("hero_name", "艾奇"))
	guardian_id = str(d.get("guardian_id", ""))
	guardian_affinity = int(d.get("guardian_affinity", 10))
	current_room_id = str(d.get("current_room_id", "smithery"))
	var pt: Array = d.get("player_tile", [8, 7])
	player_tile = Vector2i(int(pt[0]), int(pt[1]))
	materials = d.get("materials", {}).duplicate(true)
	consumables = d.get("consumables", {}).duplicate(true)
	owned_accessories = d.get("owned_accessories", ["sc3_acc_00"]).duplicate()
	equipped_accessory_id = str(d.get("equipped_accessory_id", "sc3_acc_00"))
	weapons = d.get("weapons", []).duplicate(true)
	equipped_weapon_uids = d.get("equipped_weapon_uids", ["", "", ""]).duplicate()
	active_slot_idx = int(d.get("active_slot_idx", 0))
	unlocked_recipes = d.get("unlocked_recipes", {}).duplicate(true)
	unlocked_secret_arts = d.get("unlocked_secret_arts", {}).duplicate(true)
	flags = d.get("flags", {}).duplicate(true)
	_next_uid = int(d.get("next_uid", weapons.size() + 1))
	state_changed.emit()


func save_game() -> bool:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_save_dict(), "\t"))
	f.close()
	return true


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func load_game() -> bool:
	if not has_save():
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	from_save_dict(parsed)
	return true
