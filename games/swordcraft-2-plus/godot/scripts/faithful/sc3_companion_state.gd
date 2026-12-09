class_name Sc3CompanionState
extends RefCounted

## Additional SC3 inventory and per-weapon properties are separate from SC2's
## 200-item bag: IDs100..147 in SC2 are accessories, not SC3 forge materials.
## This state is paired with every quickstate. A separate savedata sidecar may
## only be restored when its native EEPROM hash matches the current save.

const SCHEMA_VERSION := 2
const QUEUE := preload("res://scripts/faithful/sc3_skill_queue.gd")
var materials: Dictionary = {}
var ores: Dictionary = {}
var weapons: Dictionary = {}
var learned_skills: Dictionary = {}
var progression: Dictionary = {}
var selected_weapon_id := ""
var next_weapon_id := 1
var native_save_sha256 := ""


func clear() -> void:
	materials.clear()
	ores.clear()
	weapons.clear()
	learned_skills.clear()
	progression.clear()
	selected_weapon_id = ""
	next_weapon_id = 1
	native_save_sha256 = ""


func to_dict() -> Dictionary:
	return {
		"schema": SCHEMA_VERSION,
		"materials": materials.duplicate(true),
		"ores": ores.duplicate(true),
		"weapons": weapons.duplicate(true),
		"learned_skills": learned_skills.duplicate(true),
		"progression": progression.duplicate(true),
		"selected_weapon_id": selected_weapon_id,
		"next_weapon_id": next_weapon_id,
		"native_save_sha256": native_save_sha256,
	}


func from_dict(value: Dictionary) -> bool:
	if not _integer_in_range(value.get("schema", 0), 1, SCHEMA_VERSION):
		return false
	var next_materials: Variant = value.get("materials", {})
	var next_ores: Variant = value.get("ores", {})
	var next_weapons: Variant = value.get("weapons", {})
	var next_skills: Variant = value.get("learned_skills", {})
	var next_progression: Variant = value.get("progression", {})
	if not (next_materials is Dictionary and next_ores is Dictionary and next_weapons is Dictionary and next_skills is Dictionary and next_progression is Dictionary):
		return false
	if not _valid_inventory(next_materials, 100, 147) or not _valid_inventory(next_ores, 50, 89):
		return false
	if not _valid_weapons(next_weapons):
		return false
	for class_id in next_progression:
		var row: Variant = next_progression[class_id]
		if str(class_id) == "sc3_skill_queue_v1":
			if not QUEUE.new().read({"sc3_skill_queue_v1": row}).get("ok", false):
				return false
			continue
		if not str(class_id).is_valid_int() or int(class_id) not in range(2, 8) or not row is Dictionary:
			return false
		if not _integer_in_range(row.get("level", -1), 0, 9) or not _integer_in_range(row.get("xp", -1), 0, 458):
			return false
	var selection := str(value.get("selected_weapon_id", ""))
	if not selection.is_empty() and not next_weapons.has(selection):
		return false
	if not _integer_in_range(value.get("next_weapon_id", 1), 1, 2147483647):
		return false
	materials = _normalize_inventory(next_materials)
	ores = _normalize_inventory(next_ores)
	weapons = _normalize_numbers(next_weapons)
	learned_skills = next_skills.duplicate(true)
	progression = _normalize_numbers(next_progression)
	selected_weapon_id = selection
	next_weapon_id = int(value.get("next_weapon_id", 1))
	native_save_sha256 = str(value.get("native_save_sha256", ""))
	return true


static func _integer_in_range(value: Variant, lower: int, upper: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == float(int(value)) and int(value) >= lower and int(value) <= upper


static func _valid_inventory(inventory: Dictionary, lower: int, upper: int) -> bool:
	for item_id in inventory:
		if not str(item_id).is_valid_int() or int(item_id) < lower or int(item_id) > upper:
			return false
		if not _integer_in_range(inventory[item_id], 0, 99):
			return false
	return true


static func _normalize_inventory(inventory: Dictionary) -> Dictionary:
	var result := {}
	for key in inventory:
		result[str(int(key))] = int(inventory[key])
	return result


func ore_count(ore_id: int) -> int:
	return int(ores.get(str(ore_id), 0))


func change_ore(ore_id: int, amount: int) -> bool:
	if ore_id not in range(50, 90):
		return false
	var count := ore_count(ore_id) + amount
	if count < 0 or count > 99:
		return false
	ores[str(ore_id)] = count
	return true


func material_count(material_id: int) -> int:
	return int(materials.get(str(material_id), 0))


func change_material(material_id: int, amount: int) -> bool:
	if material_id < 100 or material_id > 147:
		return false
	var count := material_count(material_id) + amount
	if count < 0 or count > 99:
		return false
	materials[str(material_id)] = count
	return true


static func _valid_weapons(value: Dictionary) -> bool:
	if value.size() > 40:
		return false
	for key in value:
		if not key is String or key.is_empty():
			return false
		var entry: Variant = value[key]
		if not entry is Dictionary or not entry.get("instance") is Dictionary or not entry.get("source") is Dictionary:
			return false
		var instance: Dictionary = entry["instance"]
		if not _integer_in_range(instance.get("weapon_id", -1), 0, 245):
			return false
		for field in ["flags", "tec", "quality_flag", "byte_1b"]:
			if not _integer_in_range(instance.get(field, -1), 0, 255):
				return false
		for field in ["art_id", "effect_id"]:
			var upper := 56 if field == "art_id" else 39
			if not _integer_in_range(instance.get(field, -1), 0, upper) and instance.get(field) != 255:
				return false
		var slots: Variant = instance.get("slots")
		if not slots is Array or slots.size() != 3:
			return false
		for material_id in slots:
			if not _integer_in_range(material_id, 100, 147) and material_id != 255:
				return false
		for field in ["displayed", "persistent"]:
			var stats: Variant = instance.get(field)
			if not stats is Array or stats.size() != 4:
				return false
			for index in 4:
				if not _integer_in_range(stats[index], 0 if index == 3 else -32768, 65535 if index == 3 else 32767):
					return false
		if not _integer_in_range(instance.get("current_dur", -1), 0, 65535):
			return false
		var raw: Variant = entry.get("raw_sc3_payload_hex")
		if not raw is String or raw.length() != 56 or not raw.is_valid_hex_number(false):
			return false
		var bytes: PackedByteArray = raw.hex_decode()
		var header: Array = [instance["flags"], instance["weapon_id"], instance["effect_id"], instance["art_id"], slots[0], slots[1], slots[2], instance["tec"]]
		for index in 8:
			if bytes[index] != int(header[index]):
				return false
		for index in 3:
			if bytes.decode_s16(8 + index * 2) != int(instance["displayed"][index]) or bytes.decode_s16(14 + index * 2) != int(instance["persistent"][index]):
				return false
		if bytes.decode_u16(20) != int(instance["current_dur"]) or bytes.decode_u16(22) != int(instance["displayed"][3]) or bytes.decode_u16(24) != int(instance["persistent"][3]):
			return false
		if bytes[26] != int(instance["quality_flag"]) or bytes[27] != int(instance["byte_1b"]):
			return false
		var source: Dictionary = entry["source"]
		if source.get("kind", "") == "sc2_native":
			if not _integer_in_range(source.get("slot", -1), 0, 39) or not source.get("active") is bool:
				return false
			for field in ["fingerprint", "raw_hex", "original_raw_hex"]:
				var raw_native: Variant = source.get(field)
				if not raw_native is String or raw_native.length() != 48 or not raw_native.is_valid_hex_number(false):
					return false
	return true


static func _normalize_numbers(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(_normalize_numbers(item))
		return result
	if value is Dictionary:
		var result: Dictionary = {}
		for key in value:
			result[key] = _normalize_numbers(value[key])
		return result
	return value
