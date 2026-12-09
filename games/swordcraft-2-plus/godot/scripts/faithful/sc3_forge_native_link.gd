class_name Sc3ForgeNativeLink
extends RefCounted

## Read-only claiming is separate from writes. A host-provided, verified scene
## gate is mandatory for every native transaction. Native weapon+5 is verified
## TEC; SC3 art/effect IDs still cannot be copied into native art/affix bytes.
const BRIDGE := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
const FORGE := preload("res://scripts/faithful/sc3_forge_runtime.gd")
const GAME_GATE := preload("res://scripts/faithful/sc2_gameplay_gate.gd")
var bridge: RefCounted
var rom: PackedByteArray
var write_gate: Callable


func _init(inventory: RefCounted, original_rom: PackedByteArray, gate: Callable = Callable()) -> void:
	bridge = inventory
	rom = original_rom
	write_gate = gate


static func fingerprint(record: PackedByteArray) -> String:
	var stable := record.duplicate()
	if stable.size() != BRIDGE.WEAPON_STRIDE:
		return ""
	# Native battle commit changes current DUR and TEC. All other bytes must
	# still identify the exact claimed instance before it may be written.
	stable[2] = 0
	stable[5] = 0
	return stable.hex_encode()


func sync(workshop: RefCounted) -> Dictionary:
	var snapshot: Dictionary = bridge.snapshot()
	if snapshot.is_empty():
		return {"ok": false, "error": "暂时无法读取武器，请返回地图后重试。"}
	var rows: Array = bridge.weapon_list(snapshot)
	var copy: Dictionary = workshop.state.to_dict()
	var claimed: Dictionary = {}
	var added := 0
	var skipped := 0
	for key in copy["weapons"]:
		var entry: Dictionary = copy["weapons"][key]
		var source: Dictionary = entry.get("source", {})
		if source.get("kind", "") != "sc2_native":
			continue
		var match_index := -1
		var matches: Array = []
		for index in rows.size():
			# Normalize earlier save fingerprints which excluded DUR but not TEC.
			if claimed.has(index) or fingerprint(rows[index]["record"]) != fingerprint(str(source.get("fingerprint", "")).hex_decode()):
				continue
			matches.append(index)
			if int(rows[index]["slot"]) == int(source.get("slot", -1)):
				match_index = index
		if match_index < 0 and matches.size() == 1:
			match_index = int(matches[0])
		source["active"] = match_index >= 0
		if match_index >= 0:
			claimed[match_index] = true
			var row: Dictionary = rows[match_index]
			source["slot"] = int(row["slot"])
			source["raw_hex"] = row["raw_hex"]
			source["fingerprint"] = fingerprint(row["record"])
			source["tec_growth_policy"] = "sc2_native_action_callback_v1"
			entry["instance"]["current_dur"] = int(row["current_dur"])
			entry["instance"]["tec"] = int(row["record"][5])
			entry["raw_sc3_payload_hex"] = FORGE.pack_instance(entry["instance"]).hex_encode()
		entry["source"] = source
		copy["weapons"][key] = entry
	for index in rows.size():
		if claimed.has(index):
			continue
		var row: Dictionary = rows[index]
		var native_id := int(row["native_id"])
		if native_id not in range(205) or row["native_materials"] != [255, 255, 255]:
			skipped += 1
			continue
		# An unmatched prior claim at the same slot is a conflict, not a free
		# second weapon. Preserve it for recovery and require explicit rebind.
		var conflict := false
		for key in copy["weapons"]:
			var source: Dictionary = copy["weapons"][key].get("source", {})
			if source.get("kind", "") == "sc2_native" and int(source.get("slot", -1)) == int(row["slot"]) and not source.get("active", false):
				conflict = true
		if conflict or copy["weapons"].size() >= FORGE.MAX_WEAPONS:
			skipped += 1
			continue
		var sc3_id := native_id if native_id < 200 else native_id + 40
		var instance: Dictionary = workshop.rules.construct(sc3_id)
		if instance.is_empty():
			continue
		instance["displayed"] = row["displayed"].duplicate()
		instance["persistent"] = row["persistent"].duplicate()
		instance["current_dur"] = int(row["current_dur"])
		instance["tec"] = int(row["record"][5])
		instance["flags"] = int(row["flags"])
		var key := "sc3-%d" % int(copy["next_weapon_id"])
		copy["next_weapon_id"] = int(copy["next_weapon_id"]) + 1
		var payload := FORGE.pack_instance(instance).hex_encode()
		copy["weapons"][key] = {"instance": instance, "raw_sc3_payload_hex": payload, "source_payload_hex": payload,
			"source": {"kind": "sc2_native", "slot": int(row["slot"]), "active": true,
				"fingerprint": fingerprint(row["record"]), "raw_hex": row["raw_hex"], "original_raw_hex": row["raw_hex"],
				"tec_growth_policy": "sc2_native_action_callback_v1"}}
		added += 1
		if str(copy["selected_weapon_id"]).is_empty():
			copy["selected_weapon_id"] = key
	for ore_id in range(50, 90):
		copy["ores"][str(ore_id)] = bridge.material_count(snapshot, ore_id)
	var result: Dictionary = workshop.import_companion(copy)
	if result.get("ok", false):
		result.merge({"claimed": added, "skipped": skipped, "native_count": rows.size()})
	return result


func prepare(candidate: Dictionary, details: Dictionary, previous: Dictionary) -> Dictionary:
	if not write_gate.is_valid() or not bool(write_gate.call()):
		return {"ok": false, "error": "现在无法锻造，请返回地图后重试。"}
	var gate: Dictionary = GAME_GATE.inspect(bridge.core, true)
	if not gate.get("ok", false):
		return {"ok": false, "error": str(gate.get("reason", "现在无法锻造，请返回地图后重试。"))}
	var result: Dictionary
	if details.get("operation", "") == "exchange":
		result = _prepare_exchange(candidate, details, previous)
		if result.get("ok", false):
			result["scene_guards"] = gate["guards"]
		return result
	var key := str(details.get("weapon_key", ""))
	var entry: Dictionary = candidate["weapons"].get(key, {})
	var source: Dictionary = entry.get("source", {})
	if source.get("kind", "") != "sc2_native" or not source.get("active", false):
		return {"ok": false, "error": "该武器已不在背包中。"}
	var snapshot: Dictionary = bridge.snapshot()
	if snapshot.is_empty():
		return {"ok": false, "error": "暂时无法读取背包，请返回地图后重试。"}
	var original := PackedByteArray()
	for row in bridge.weapon_list(snapshot):
		if int(row["slot"]) == int(source.get("slot", -1)):
			original = row["record"]
	if fingerprint(original) != fingerprint(str(source.get("fingerprint", "")).hex_decode()) or original.is_empty():
		return {"ok": false, "error": "武器状态已变化，请重新打开工坊。"}
	var observed: PackedByteArray = str(source.get("raw_hex", "")).hex_decode()
	if observed.size() != BRIDGE.WEAPON_STRIDE or original[2] != observed[2] or original[5] != observed[5]:
		return {"ok": false, "error": "武器耐久或 TEC 已变化，请重新打开工坊。"}
	if not bridge.supports_art_projection(int(entry["instance"].get("art_id", 255))):
		return {"ok": false, "error": "该武器的技能在当前版本中无法使用"}
	var projected: PackedByteArray = bridge.encode_projection(original, entry["instance"], rom)
	if projected.is_empty():
		return {"ok": false, "error": "当前战斗暂不支持这类武器或耐久数值。"}
	var next_bytes: PackedByteArray = bridge.replace_weapon(snapshot, int(source["slot"]), projected, rom)
	if next_bytes.size() != BRIDGE.ROOT_SIZE:
		return {"ok": false, "error": "武器记录不一致，背包未改变。"}
	for ore_id in range(50, 90):
		var desired := int(candidate["ores"].get(str(ore_id), 0))
		var before: int = bridge.material_count(snapshot, ore_id)
		if before != int(previous["ores"].get(str(ore_id), 0)) or desired < 0 or desired > before:
				return {"ok": false, "error": "矿石数量已变化，请重新打开工坊。"}
		# Only a reforge consumes one validated native ore. No bag grants.
		next_bytes[BRIDGE.BAG_OFFSET + ore_id] = desired
	source["raw_hex"] = projected.hex_encode()
	source["fingerprint"] = fingerprint(projected)
	entry["source"] = source
	candidate["weapons"][key] = entry
	return {"ok": true, "companion": candidate, "snapshot": snapshot, "next_bytes": next_bytes,
		"scene_guards": gate["guards"]}


func commit(prepared: Dictionary) -> bool:
	if not write_gate.is_valid() or not bool(write_gate.call()):
		return false
	var gate: Dictionary = GAME_GATE.inspect(bridge.core, true)
	if not gate.get("ok", false) or gate.get("guards", []) != prepared.get("scene_guards", []):
		return false
	return bridge.commit(prepared["snapshot"], prepared["next_bytes"], gate["guards"])


func _prepare_exchange(candidate: Dictionary, details: Dictionary, previous: Dictionary) -> Dictionary:
	var material_id := int(details.get("material_id", -1))
	var quantity := int(details.get("quantity", 0))
	var unit_price := int(details.get("unit_price", 0))
	var cost := -int(details.get("gold_delta", 0))
	if material_id not in range(100, 148) or quantity not in range(1, 100) or unit_price <= 0 or cost != quantity * unit_price:
		return {"ok": false, "error": "无法购买该素材。"}
	# Exchange must alter exactly one companion material quantity, with no XP,
	# skills, weapon or ore grants smuggled into the native payment transaction.
	var expected := previous.duplicate(true)
	var amount := int(expected["materials"].get(str(material_id), 0)) + quantity
	if amount > 99:
		return {"ok": false, "error": "该素材最多持有 99 个。"}
	expected["materials"][str(material_id)] = amount
	if expected != candidate:
		return {"ok": false, "error": "购买素材失败。"}
	var snapshot: Dictionary = bridge.snapshot()
	if snapshot.is_empty() or bridge.weapon_list(snapshot).is_empty():
		return {"ok": false, "error": "暂时无法读取背包，请返回地图后重试。"}
	var gold: int = bridge.native_gold(snapshot)
	if cost > gold:
		return {"ok": false, "error": "金币不足：需要 %d，持有 %d。" % [cost, gold]}
	var next_bytes: PackedByteArray = snapshot["bytes"].duplicate()
	next_bytes.encode_u32(0x58c, gold - cost)
	return {"ok": true, "companion": candidate, "snapshot": snapshot, "next_bytes": next_bytes}
