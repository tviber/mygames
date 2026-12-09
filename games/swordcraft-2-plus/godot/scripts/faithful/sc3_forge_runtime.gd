class_name Sc3ForgeRuntime
extends RefCounted

## Workshop mutations validate a detached copy before committing. Native-linked
## instances additionally require one guarded root+CRC transaction to succeed.
signal changed

const STATE := preload("res://scripts/faithful/sc3_companion_state.gd")
const RULES := preload("res://scripts/faithful/sc3_forge_rules.gd")
const PROJECTION := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
const DATA_PATH := "res://data/sc3_forging/rules.json"
const SC3_SHA := "faacf52d72af812774b7db0ef21b108b1a57b4f09ae74a0d0c8c1000ceb614b0"
const MAX_WEAPONS := 40
var state: RefCounted
var rules: RefCounted
var trial := false
var native_link: RefCounted


func _init(companion: RefCounted = null, source: Dictionary = {}) -> void:
	state = companion if companion != null else STATE.new()
	if source.is_empty() and FileAccess.file_exists(DATA_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if parsed is Dictionary and parsed.get("source_sc3_sha256", "") == SC3_SHA:
			source = parsed
	rules = RULES.new(source)


func selected_instance() -> Dictionary:
	return get_instance(state.selected_weapon_id)


func get_instance(key: String) -> Dictionary:
	var row: Variant = state.weapons.get(key, {})
	return row.get("instance", {}).duplicate(true) if row is Dictionary else {}


func progress(class_code: int) -> Dictionary:
	return state.progression.get(str(class_code), {"level": 0, "xp": 0}).duplicate(true)


func select_weapon(key: String) -> Dictionary:
	if not state.weapons.has(key):
		return _failure("请选择已有武器")
	var copy: Dictionary = state.to_dict()
	copy["selected_weapon_id"] = key
	return _commit(copy, {"weapon_key": key})


func perform(operation: String, key: String, arguments: Dictionary = {}) -> Dictionary:
	var original := get_instance(key)
	if original.is_empty():
		return _failure("请选择已有武器")
	var problem: String = rules.instance_error(original)
	if not problem.is_empty():
		return _failure(problem)
	if pack_instance(original).is_empty():
		return _failure("耐久超过当前战斗上限。")
	for field in ["slots", "allocation"]:
		if arguments.has(field):
			if not arguments[field] is Array:
				return _failure("无法完成该操作。")
			for value in arguments[field]:
				if not STATE._integer_in_range(value, 0, 255):
					return _failure("无法完成该操作。")
	for field in ["weapon_id", "art_id", "effect_id"]:
		if arguments.has(field) and not STATE._integer_in_range(arguments[field], -1, 255):
			return _failure("无法完成该操作。")
	var copy: Dictionary = state.to_dict()
	var class_code: int = rules.weapon_class(original)
	var before_progress := progress(class_code)
	var level := int(before_progress["level"])
	var result: Dictionary
	var new_materials := 0
	var award_weapon := int(original["weapon_id"])
	match operation:
		"enhance":
			var slots: Array = arguments.get("slots", original["slots"])
			if slots.size() == 3:
				for index in 3:
					if int(original["slots"][index]) == RULES.EMPTY and int(slots[index]) != RULES.EMPTY:
						new_materials += 1
			if new_materials == 0:
				return _failure("请选择尚未使用的强化槽与素材")
			result = rules.try_enhance(original, slots, level, copy["materials"],
				int(arguments.get("art_id", original["art_id"])), int(arguments.get("effect_id", original["effect_id"])))
		"remove":
			result = rules.try_remove(original, level, copy["materials"])
		"dismantle":
			result = rules.try_dismantle(original, level, copy["materials"])
		"sharpen":
			result = rules.try_sharpen(original, level, arguments.get("allocation", []), copy["materials"])
		"reforge":
			award_weapon = int(arguments.get("weapon_id", -1))
			# Alternate quality and guardian selection require their own verified
			# acquisition/minigame path. The host supplies the ordinary recipe.
			result = rules.try_reforge(original, award_weapon, copy["ores"], false, true,
				int(arguments.get("art_id", -1)), int(arguments.get("effect_id", -1)))
		_:
			return _failure("未知工坊操作")
	if not result.get("ok", false):
		return result
	if operation in ["enhance", "reforge"]:
		var selected_art := int(result["instance"].get("art_id", RULES.EMPTY))
		if selected_art != RULES.EMPTY and not PROJECTION.supports_art_projection(selected_art):
			return _failure("该技能在当前版本中无法使用")
	if operation == "reforge":
		copy["ores"] = result["inventory"]
	else:
		copy["materials"] = result["inventory"]
	# Retain provenance and unknown metadata, replacing all original instance
	# fields together. Dismantle/reforge replaces this inventory entry in place.
	var entry: Dictionary = copy["weapons"][key].duplicate(true)
	var updated: Dictionary = original.duplicate(true)
	updated.merge(result["instance"], true)
	entry["instance"] = updated
	entry["raw_sc3_payload_hex"] = pack_instance(updated).hex_encode()
	copy["weapons"][key] = entry
	copy["selected_weapon_id"] = key
	var xp: int = rules.xp_award(operation, award_weapon, level, new_materials)
	var advanced: Dictionary = rules.advance_xp(int(before_progress["xp"]), level, xp)
	if not advanced.get("ok", false):
		return advanced
	copy["progression"][str(class_code)] = {"level": int(advanced["level"]), "xp": int(advanced["xp"])}
	return _commit(copy, {"operation": operation, "weapon_key": key, "instance": updated.duplicate(true),
		"xp_awarded": xp, "progression": advanced, "gold_delta": 0})


func exchange_material(material_id: int, count: int = 1) -> Dictionary:
	# Explicit fusion adaptation, not a claim about original shops or drops.
	# One native gold is exchanged per source-ROM sell-price unit; no free grant.
	if native_link == null or trial:
		return _failure("暂时无法读取金币。")
	var material: Dictionary = rules.material(material_id)
	if material.is_empty() or count < 1 or count > 99:
		return _failure("兑换素材或数量无效")
	var price := int(material.get("sell_price", 0))
	if price <= 0:
		return _failure("该素材不能购买。")
	var copy: Dictionary = state.to_dict()
	var amount := int(copy["materials"].get(str(material_id), 0)) + count
	if amount > 99:
		return _failure("该素材最多持有 99 个。")
	copy["materials"][str(material_id)] = amount
	return _commit(copy, {"operation": "exchange", "material_id": material_id,
		"quantity": count, "unit_price": price, "gold_delta": -price * count,
		"policy": "fusion_exchange_source_sell_price_v1"})


func import_payload(payload: PackedByteArray, source: Dictionary) -> Dictionary:
	var instance := unpack_instance(payload)
	if instance.is_empty() or not rules.instance_error(instance).is_empty():
		return _failure("无法读取这件武器。")
	if source.is_empty():
		return _failure("需要记录武器来源")
	if state.weapons.size() >= MAX_WEAPONS:
		return _failure("武器已满（40件）")
	var copy: Dictionary = state.to_dict()
	var number := int(copy["next_weapon_id"])
	var key := "sc3-%d" % number
	while copy["weapons"].has(key):
		number += 1
		key = "sc3-%d" % number
	copy["next_weapon_id"] = number + 1
	copy["weapons"][key] = {"instance": instance, "raw_sc3_payload_hex": payload.hex_encode(),
		"source_payload_hex": payload.hex_encode(), "source": source.duplicate(true)}
	copy["selected_weapon_id"] = key
	return _commit(copy, {"weapon_key": key})


func import_companion(value: Dictionary) -> Dictionary:
	var candidate: RefCounted = STATE.new()
	if not candidate.from_dict(value) or candidate.weapons.size() > MAX_WEAPONS:
		return _failure("工坊存档已损坏，原存档已保留")
	for key in candidate.weapons:
		var row: Variant = candidate.weapons[key]
		if not row is Dictionary or not row.get("instance") is Dictionary:
			return _failure("这件武器的记录不完整")
		var instance: Dictionary = row["instance"]
		if not rules.instance_error(instance).is_empty() or pack_instance(instance).is_empty():
			return _failure("无法读取这件武器")
		if str(row.get("raw_sc3_payload_hex", "")) != pack_instance(instance).hex_encode():
			return _failure("这件武器的记录与实际属性不一致")
	return _commit(candidate.to_dict(), {"operation": "import"})


func make_trial() -> RefCounted:
	var sandbox: RefCounted = get_script().new(STATE.new(), rules.data)
	sandbox.trial = true
	for row in rules.data.get("materials", []):
		sandbox.state.change_material(int(row["id"]), 9)
	for ore_id in range(50, 90):
		sandbox.state.change_ore(ore_id, 9)
	for class_code in range(2, 8):
		sandbox.state.progression[str(class_code)] = {"level": 6, "xp": 130}
		var instance: Dictionary = rules.construct((class_code - 2) * 40 + 15)
		instance["tec"] = 255
		sandbox.import_payload(pack_instance(instance), {"kind": "host_trial_grant", "note": "融合版临时试做物资；不写入正式库存"})
	sandbox.select_weapon("sc3-1")
	return sandbox


func _commit(value: Dictionary, details: Dictionary) -> Dictionary:
	var prepared: Dictionary = {}
	if native_link != null and details.get("operation", "") in ["enhance", "remove", "dismantle", "sharpen", "reforge", "exchange"]:
		prepared = native_link.prepare(value, details, state.to_dict())
		if not prepared.get("ok", false):
			return prepared
		value = prepared["companion"]
	var validated: RefCounted = STATE.new()
	if not validated.from_dict(value):
		return _failure("操作未完成，材料与武器没有改变。")
	for key in validated.weapons:
		var entry: Variant = validated.weapons[key]
		if not entry is Dictionary or not entry.get("instance") is Dictionary:
			return _failure("操作未完成，材料与武器没有改变。")
		var payload: PackedByteArray = pack_instance(entry["instance"])
		if payload.is_empty() or payload.hex_encode() != str(entry.get("raw_sc3_payload_hex", "")):
			return _failure("操作未完成，材料与武器没有改变。")
	if not prepared.is_empty() and not native_link.commit(prepared):
		return _failure("操作未完成，材料与武器没有改变。")
	# This exact detached value has already passed validation. No await/frame or
	# fallible work occurs between the native commit and companion replacement.
	state.from_dict(value)
	changed.emit()
	var result := {"ok": true, "error": ""}
	result.merge(details)
	return result


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}


static func pack_instance(instance: Dictionary) -> PackedByteArray:
	for field in ["persistent", "displayed"]:
		if not instance.get(field) is Array or instance[field].size() != 4:
			return PackedByteArray()
	if not instance.get("slots") is Array or instance["slots"].size() != 3:
		return PackedByteArray()
	var bytes := PackedByteArray()
	bytes.resize(28)
	var header: Array = [instance.get("flags", 0), instance.get("weapon_id", 255), instance.get("effect_id", 255),
		instance.get("art_id", 255), instance["slots"][0], instance["slots"][1], instance["slots"][2], instance.get("tec", 0)]
	for index in 8:
		if not STATE._integer_in_range(header[index], 0, 255):
			return PackedByteArray()
		bytes[index] = int(header[index])
	for index in 3:
		for field in ["displayed", "persistent"]:
			if not STATE._integer_in_range(instance[field][index], -32768, 32767):
				return PackedByteArray()
		bytes.encode_s16(8 + index * 2, int(instance["displayed"][index]))
		bytes.encode_s16(14 + index * 2, int(instance["persistent"][index]))
	var durability: Array = [instance.get("current_dur", 0), instance["displayed"][3], instance["persistent"][3]]
	for index in 3:
		if not STATE._integer_in_range(durability[index], 0, 65535):
			return PackedByteArray()
		bytes.encode_u16(20 + index * 2, int(durability[index]))
	for field in ["quality_flag", "byte_1b"]:
		if not STATE._integer_in_range(instance.get(field, 0), 0, 255):
			return PackedByteArray()
	bytes[26] = int(instance.get("quality_flag", 0))
	bytes[27] = int(instance.get("byte_1b", 0))
	return bytes


static func unpack_instance(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() != 28:
		return {}
	return {"flags": int(bytes[0]), "weapon_id": int(bytes[1]), "effect_id": int(bytes[2]), "art_id": int(bytes[3]),
		"slots": [int(bytes[4]), int(bytes[5]), int(bytes[6])], "tec": int(bytes[7]),
		"displayed": [bytes.decode_s16(8), bytes.decode_s16(10), bytes.decode_s16(12), bytes.decode_u16(22)],
		"persistent": [bytes.decode_s16(14), bytes.decode_s16(16), bytes.decode_s16(18), bytes.decode_u16(24)],
		"current_dur": bytes.decode_u16(20), "quality_flag": int(bytes[26]), "byte_1b": int(bytes[27])}
