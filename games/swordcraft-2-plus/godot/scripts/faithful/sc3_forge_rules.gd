class_name Sc3ForgeRules
extends RefCounted

## Pure original SC3 rules; this class never writes ROM, bag or save files.
## Instance arrays use [ATK, DEF, AGL, DUR]. Core functions mirror the original
## RAM routines; try_* wrappers enforce the menu gates and atomic transactions.

const EMPTY := 255
const STAT_KEYS := ["atk", "def", "agl", "dur"]
const LOW_PERCENT := [0, 0, 5, 5, 10, 10, 15, 15, 20, 20]
const HIGH_PERCENT := [0, 5, 10, 15, 20, 25, 30, 35, 40, 45]
const FULL_TEC_PERCENT := [5, 10, 15, 20, 25, 30, 35, 40, 45, 50]
const XP_THRESHOLDS := [0, 4, 10, 18, 38, 74, 130, 210, 318, 458]

var data: Dictionary
var _materials: Dictionary = {}
var _weapons: Dictionary = {}
var _arts: Dictionary = {}
var _effects: Dictionary = {}


func _init(source: Dictionary = {}) -> void:
	data = source.duplicate(true)
	for row in data.get("materials", []):
		_materials[int(row["id"])] = row
	for row in data.get("weapons", []):
		_weapons[int(row["id"])] = row
	for row in data.get("arts", []):
		_arts[int(row["id"])] = row
	for row in data.get("effects", []):
		_effects[int(row["id"])] = row


func material(material_id: int) -> Dictionary:
	return _materials.get(material_id, {}).duplicate(true)


func weapon(weapon_id: int) -> Dictionary:
	return _weapons.get(weapon_id, {}).duplicate(true)


func name_image(kind: String, record_id: int) -> String:
	var tables := {"materials": _materials, "weapons": _weapons, "arts": _arts, "effects": _effects}
	var table: Dictionary = tables.get(kind, {})
	return str(table.get(record_id, {}).get("name_image", ""))


static func signed16(value: int) -> int:
	return ((value + 0x8000) & 0xFFFF) - 0x8000


@warning_ignore("integer_division")
static func trunc_div(numerator: int, denominator: int) -> int:
	return numerator / denominator


static func clamp_stats(values: Array) -> Array:
	if values.size() != 4:
		return []
	var lower := [0, 0, -128, 1]
	var result: Array = []
	for index in 4:
		result.append(clampi(signed16(int(values[index])), lower[index], 999))
	return result


static func slot_limit(forge_level: int) -> int:
	if forge_level < 0 or forge_level > 9:
		return 0
	return 0 if forge_level == 0 else 1 if forge_level == 1 else 2 if forge_level < 4 else 3


static func sharpen_points(forge_level: int) -> int:
	if forge_level < 0 or forge_level > 9:
		return 0
	return 0 if forge_level < 3 else 1 if forge_level <= 6 else forge_level - 5


static func inheritance_rate_q12(forge_level: int, tec: int) -> int:
	if forge_level < 0 or forge_level > 9 or tec < 0 or tec > 255:
		return -1
	if tec == 255:
		return int(FULL_TEC_PERCENT[forge_level]) << 12
	var start := int(LOW_PERCENT[forge_level]) << 12
	var finish := int(HIGH_PERCENT[forge_level]) << 12
	var fraction := trunc_div(tec << 12, 254)
	return start + trunc_div((finish - start) * fraction, 4096)


static func is_blank(instance: Dictionary) -> bool:
	return int(instance.get("weapon_id", EMPTY)) in range(240, 246)


func weapon_class(instance: Dictionary) -> int:
	return int(_weapons.get(int(instance.get("weapon_id", EMPTY)), {}).get("weapon_class", -1))


func instance_error(instance: Dictionary) -> String:
	if not _weapons.has(int(instance.get("weapon_id", EMPTY))):
		return "未知武器"
	for key in ["persistent", "displayed"]:
		var values: Variant = instance.get(key)
		if not values is Array or values.size() != 4:
			return "武器属性不完整"
	var slots: Variant = instance.get("slots")
	if not slots is Array or slots.size() != 3:
		return "强化槽记录不完整"
	for item_id in slots:
		if int(item_id) != EMPTY and not _materials.has(int(item_id)):
			return "未知强化素材"
	if int(instance.get("tec", -1)) not in range(256):
		return "TEC 超出范围。"
	return ""


func construct(weapon_id: int, alternate_quality: bool = false) -> Dictionary:
	if not _weapons.has(weapon_id):
		return {}
	var record: Dictionary = _weapons[weapon_id]
	var initial: Dictionary = record["alternate_quality_initial_stats" if alternate_quality else "normal_initial_stats"]
	var stats: Array = []
	for key in STAT_KEYS:
		stats.append(int(initial[key]))
	return {"weapon_id": weapon_id, "persistent": stats.duplicate(), "displayed": stats.duplicate(),
		"current_dur": stats[3], "slots": [EMPTY, EMPTY, EMPTY], "tec": 0,
		"art_id": int(record["default_art_id_30"]), "effect_id": int(record["default_effect_id_2F"]),
		"quality_flag": int(alternate_quality), "flags": 1 if weapon_id >= 240 else 0, "byte_1b": 0}


func recalculate(instance: Dictionary) -> Dictionary:
	if not instance_error(instance).is_empty():
		return {}
	var result := instance.duplicate(true)
	var stats := clamp_stats(instance["persistent"])
	for value in instance["slots"]:
		var item_id := int(value)
		if item_id == EMPTY:
			continue
		var delta: Dictionary = _materials[item_id]["deltas"]
		var next_stats: Array = []
		for index in 4:
			next_stats.append(int(stats[index]) + int(delta[STAT_KEYS[index]]))
		stats = clamp_stats(next_stats)
	result["displayed"] = stats
	return result


static func normalized_inventory(inventory: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in inventory:
		result[str(int(key))] = int(inventory[key])
	return result


static func inventory_count(inventory: Dictionary, item_id: int) -> int:
	return int(inventory.get(str(item_id), inventory.get(item_id, 0)))


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}


static func _transaction(instance: Dictionary, inventory: Dictionary) -> Dictionary:
	return {"ok": true, "error": "", "instance": instance, "inventory": inventory, "gold_delta": 0}


func apply_enhancement(instance: Dictionary, slots: Array, forge_level: int, inventory: Dictionary,
		art_id: int = EMPTY, effect_id: int = EMPTY) -> Dictionary:
	var problem := instance_error(instance)
	if not problem.is_empty():
		return _failure(problem)
	if slots.size() != 3 or forge_level not in range(10):
		return _failure("强化槽或锻造等级无效")
	var occupied := 0
	var needs: Dictionary = {}
	for index in 3:
		var before := int(instance["slots"][index])
		var after := int(slots[index])
		if after != EMPTY:
			occupied += 1
			if not _materials.has(after):
				return _failure("未知强化素材")
		if before != EMPTY and before != after:
			return _failure("已使用的槽需要先强化解除")
		if before == EMPTY and after != EMPTY:
			needs[after] = int(needs.get(after, 0)) + 1
	if occupied > slot_limit(forge_level):
		return _failure("锻造等级不足以使用这些槽")
	for item_id in needs:
		if inventory_count(inventory, item_id) < int(needs[item_id]):
			return _failure("强化素材不足")
	var quantities := normalized_inventory(inventory)
	for item_id in needs:
		quantities[str(item_id)] = inventory_count(quantities, item_id) - int(needs[item_id])
	var result := instance.duplicate(true)
	result["slots"] = slots.duplicate()
	result["art_id"] = art_id
	result["effect_id"] = effect_id
	result = recalculate(result)
	result["current_dur"] = result["displayed"][3]
	return _transaction(result, quantities)


func remove_enhancement(instance: Dictionary, inventory: Dictionary) -> Dictionary:
	var problem := instance_error(instance)
	if not problem.is_empty():
		return _failure(problem)
	var quantities := normalized_inventory(inventory)
	for value in instance["slots"]:
		var item_id := int(value)
		if item_id != EMPTY:
			quantities[str(item_id)] = mini(99, inventory_count(quantities, item_id) + 1)
	var result := instance.duplicate(true)
	result["slots"] = [EMPTY, EMPTY, EMPTY]
	result["art_id"] = EMPTY
	result["effect_id"] = EMPTY
	result["tec"] = 0
	result = recalculate(result)
	result["current_dur"] = mini(int(result["current_dur"]), int(result["displayed"][3]))
	return _transaction(result, quantities)


func dismantle(instance: Dictionary, class_code: int, forge_level: int) -> Dictionary:
	if not instance_error(instance).is_empty() or class_code not in range(2, 8):
		return {}
	var rate := inheritance_rate_q12(forge_level, int(instance["tec"]))
	if rate < 0:
		return {}
	var inherited: Array = []
	for value in instance["displayed"]:
		inherited.append(trunc_div(int(value) * rate, 100 << 12))
	inherited[2] = maxi(0, int(inherited[2]))
	var keep := int(instance["tec"]) == 255 and forge_level >= 5
	return {"weapon_id": 240 + class_code - 2, "persistent": [0, 0, 0, 0], "displayed": clamp_stats(inherited),
		"current_dur": 0, "slots": [EMPTY, EMPTY, EMPTY], "tec": 0,
		"art_id": int(instance["art_id"]) if keep else EMPTY,
		"effect_id": int(instance["effect_id"]) if keep else EMPTY,
		"quality_flag": 0, "flags": 1, "byte_1b": 0}


func sharpen(instance: Dictionary, forge_level: int, allocation: Array) -> Dictionary:
	if not instance_error(instance).is_empty() or allocation.size() != 4 or int(instance["tec"]) != 255:
		return {}
	var total := 0
	for value in allocation:
		if int(value) < 0:
			return {}
		total += int(value)
	if total == 0 or total != sharpen_points(forge_level):
		return {}
	var factors := [2, 3, 1, 5]
	var lower := [0, 0, -128, 0]
	var permanent: Array = instance["persistent"].duplicate()
	for index in 4:
		permanent[index] = clampi(signed16(int(permanent[index]) + int(allocation[index]) * factors[index]), lower[index], 999)
	var result := instance.duplicate(true)
	result["persistent"] = permanent
	result["tec"] = 0
	return recalculate(result)


func strongblade(instance: Dictionary, forge_level: int, allocation: Array) -> Dictionary:
	return sharpen(instance, forge_level, allocation)


func reforge(blank: Dictionary, new_weapon_id: int, alternate_quality: bool = false,
		guardian_present: bool = true) -> Dictionary:
	if not instance_error(blank).is_empty() or not _weapons.has(new_weapon_id) or new_weapon_id >= 240:
		return {}
	var record: Dictionary = _weapons[new_weapon_id]
	if int(blank["weapon_id"]) != 240 + int(record["weapon_class"]) - 2:
		return {}
	var initial: Dictionary = record["alternate_quality_initial_stats" if alternate_quality else "normal_initial_stats"]
	var combined: Array = []
	var permanent: Array = []
	var lower := [0, 0, -128, 0]
	for index in 4:
		var value := signed16(int(blank["displayed"][index]) + int(initial[STAT_KEYS[index]]))
		if not guardian_present and value > 0:
			value = trunc_div(value, 2)
		combined.append(value)
		permanent.append(clampi(value, lower[index], 999))
	return {"weapon_id": new_weapon_id, "persistent": permanent, "displayed": clamp_stats(combined),
		"current_dur": clampi(int(combined[3]), 1, 999), "slots": [EMPTY, EMPTY, EMPTY], "tec": int(blank["tec"]),
		"art_id": int(record["default_art_id_30"]), "effect_id": int(record["default_effect_id_2F"]),
		"quality_flag": int(alternate_quality), "flags": 0, "byte_1b": 0}


func matching_recipes(slots: Array, kind: String, class_code: int = -1) -> Array:
	if slots.size() != 3 or kind not in ["arts", "effects"]:
		return []
	var selected: Dictionary = {}
	for value in slots:
		var item_id := int(value)
		if item_id != EMPTY:
			selected[item_id] = int(selected.get(item_id, 0)) + 1
	if selected.is_empty():
		return []
	var matches: Array = []
	for row in data.get(kind, []):
		if kind == "arts":
			if class_code not in range(2, 8) or (int(row["weapon_mask"]) & (1 << (class_code - 2))) == 0:
				continue
		for variant in 2:
			var needed: Dictionary = {}
			for value in row["recipes"][variant]:
				var item_id := int(value)
				if item_id != EMPTY:
					needed[item_id] = int(needed.get(item_id, 0)) + 1
			var valid := not needed.is_empty()
			for item_id in needed:
				if int(selected.get(item_id, 0)) < int(needed[item_id]):
					valid = false
			if valid:
				matches.append({"id": int(row["id"]), "recipe_variant": variant})
				break
	return matches


func candidates(instance: Dictionary, slots: Array, kind: String) -> Array:
	var result: Array = []
	var field := "art_id" if kind == "arts" else "effect_id"
	var existing := int(instance.get(field, EMPTY))
	if existing != EMPTY:
		result.append(existing)
	for row in matching_recipes(slots, kind, weapon_class(instance)):
		var result_id := int(row["id"])
		if not result.has(result_id):
			result.append(result_id)
	return result


func can_enhance(instance: Dictionary, forge_level: int) -> bool:
	return instance_error(instance).is_empty() and not is_blank(instance) and (int(instance.get("flags", 0)) & 1) == 0 and slot_limit(forge_level) > 0


func can_remove(instance: Dictionary, forge_level: int) -> bool:
	return can_enhance(instance, forge_level) and forge_level >= 6 and instance["slots"].any(func(value): return int(value) != EMPTY)


func can_sharpen(instance: Dictionary, forge_level: int) -> bool:
	return can_enhance(instance, forge_level) and sharpen_points(forge_level) > 0 and int(instance["tec"]) == 255


func can_dismantle(instance: Dictionary) -> bool:
	return instance_error(instance).is_empty() and not is_blank(instance) and (int(instance.get("flags", 0)) & 1) == 0


func try_enhance(instance: Dictionary, slots: Array, forge_level: int, inventory: Dictionary,
		art_id: int = EMPTY, effect_id: int = EMPTY) -> Dictionary:
	if not can_enhance(instance, forge_level):
		return _failure("该武器或锻造等级不能强化")
	if slots.size() != 3:
		return _failure("强化槽记录不完整")
	for index in 3:
		if index >= slot_limit(forge_level) and int(slots[index]) != EMPTY:
			return _failure("该强化槽尚未解锁")
	if art_id != EMPTY and not candidates(instance, slots, "arts").has(art_id):
		return _failure("该必杀技不能与当前素材组合。")
	if effect_id != EMPTY and not candidates(instance, slots, "effects").has(effect_id):
		return _failure("该附加效果不能与当前素材组合。")
	return apply_enhancement(instance, slots, forge_level, inventory, art_id, effect_id)


func try_remove(instance: Dictionary, forge_level: int, inventory: Dictionary) -> Dictionary:
	if not can_remove(instance, forge_level):
			return _failure("需要锻造等级6及已使用的强化槽")
	return remove_enhancement(instance, inventory)


func try_dismantle(instance: Dictionary, forge_level: int, inventory: Dictionary) -> Dictionary:
	if not can_dismantle(instance) or forge_level not in range(10):
		return _failure("该武器不能解体")
	return _transaction(dismantle(instance, weapon_class(instance), forge_level), normalized_inventory(inventory))


func try_sharpen(instance: Dictionary, forge_level: int, allocation: Array, inventory: Dictionary) -> Dictionary:
	if not can_sharpen(instance, forge_level):
			return _failure("需要锻造等级3及TEC255")
	var result := sharpen(instance, forge_level, allocation)
	if result.is_empty():
		return _failure("必须分配本等级全部强刃点数")
	return _transaction(result, normalized_inventory(inventory))


func try_reforge(blank: Dictionary, new_weapon_id: int, ore_inventory: Dictionary, alternate_quality: bool = false,
		guardian_present: bool = true, art_id: int = -1, effect_id: int = -1) -> Dictionary:
	var result := reforge(blank, new_weapon_id, alternate_quality, guardian_present)
	if result.is_empty():
		return _failure("只有同类模具才能选择矿石。")
	var record: Dictionary = _weapons[new_weapon_id]
	var ore_id := int(record["ore_item_id"])
	if inventory_count(ore_inventory, ore_id) < 1:
		return _failure("对应矿石不足")
	for selection in [["art_id", art_id], ["effect_id", effect_id]]:
		var field: String = selection[0]
		var chosen := int(selection[1])
		if chosen < 0:
			continue
		if chosen != EMPTY and chosen != int(blank[field]) and chosen != int(result[field]):
			return _failure("该技能不能保留到这件武器。")
		result[field] = chosen
	var quantities := normalized_inventory(ore_inventory)
	quantities[str(ore_id)] = inventory_count(quantities, ore_id) - 1
	return _transaction(result, quantities)


func xp_award(operation: String, weapon_id: int, forge_level: int, new_material_count: int = 0) -> int:
	if not _weapons.has(weapon_id) or forge_level not in range(10):
		return 0
	var record: Dictionary = _weapons[weapon_id]
	if forge_level >= int(record["forge_level_requirement_2D"]):
		return 0
	var base := int(record["forge_xp_base_2E"])
	if operation in ["forge", "reforge"]:
		return base
	if operation in ["dismantle", "sharpen", "strongblade", "remove"]:
		return trunc_div(base, 2)
	if operation in ["enhance", "enhancement"]:
		return trunc_div(base, 2) * clampi(new_material_count, 0, 3)
	return 0


static func advance_xp(current_xp: int, forge_level: int, awarded: int) -> Dictionary:
	if current_xp < 0 or forge_level not in range(10) or awarded < 0:
		return _failure("锻造经验记录无效")
	# Original0x17D84 caps class XP458;0x8A1FA checks the next threshold once.
	var total := mini(458, (current_xp + awarded) & 0xFFFF)
	var next_level := forge_level
	if forge_level < 9 and total >= int(XP_THRESHOLDS[forge_level + 1]):
		next_level += 1
	return {"ok": true, "xp": total, "level": next_level, "leveled_up": next_level != forge_level}
