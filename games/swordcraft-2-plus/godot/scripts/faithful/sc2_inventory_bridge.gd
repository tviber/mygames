class_name Sc2InventoryBridge
extends RefCounted

## Verified by the original SC2 getters/setters. Never expose SC3 source IDs
## in the native accessory/material slots: the two games' enums differ.
const ROOT_POINTER := 0x03006764
const ROOT_CRC := 0x03006768
const ROOT_SIZE := 0x5b8
const ROOT_DEFAULT := 0x02001000
const WEAPONS_OFFSET := 0xa8
const WEAPON_STRIDE := 24
const WEAPON_COUNT := 40
const BAG_OFFSET := 0x490
const WEAPON_TABLE := 0x499d98
const ITEM_TABLE := 0x495f18
const TABLE_STRIDE := 0x50
const SC3_TO_NATIVE_ART := {15: 0, 16: 1, 17: 2, 18: 3, 19: 4, 20: 5, 25: 17, 30: 23,
	37: 26, 38: 27, 42: 28, 43: 29}

var core: RefCounted
var rows: Array = []


func _init(runtime: RefCounted = null) -> void:
	core = runtime


func snapshot() -> Dictionary:
	if core == null:
		return {}
	var pointer: PackedByteArray = core.read_memory(ROOT_POINTER, 4)
	if pointer.size() != 4:
		return {}
	var address := int(pointer.decode_u32(0))
	if address < 0x02000000 or address + ROOT_SIZE > 0x02040000:
		return {}
	var bytes: PackedByteArray = core.read_memory(address, ROOT_SIZE)
	if bytes.size() != ROOT_SIZE:
		return {}
	return {"address": address, "bytes": bytes}


func weapon_list(state: Dictionary) -> Array:
	var result: Array = []
	if state.is_empty():
		return result
	var bytes: PackedByteArray = state["bytes"]
	for index in WEAPON_COUNT:
		var start := WEAPONS_OFFSET + index * WEAPON_STRIDE
		var record := bytes.slice(start, start + WEAPON_STRIDE)
		if record[1] == 255:
			continue
		result.append({
			"slot": index, "native_id": int(record[1]), "flags": int(record[0]),
			"current_dur": int(record[2]), "max_dur": int(record[3]), "base_dur": int(record[4]),
			"native_tec": int(record[5]), "native_art": int(record[6]), "native_affix": int(record[7]),
			"native_materials": [int(record[8]), int(record[9]), int(record[10])],
			"displayed": [int(record.decode_s16(12)), int(record.decode_s16(14)), int(record.decode_s16(16)), int(record[3])],
			"persistent": [int(record.decode_s16(18)), int(record.decode_s16(20)), int(record.decode_s16(22)), int(record[4])],
			"raw_hex": record.hex_encode(), "record": record,
		})
	return result


func material_count(state: Dictionary, native_item_id: int) -> int:
	if state.is_empty() or native_item_id < 0 or native_item_id >= 200:
		return 0
	return int(state["bytes"][BAG_OFFSET + native_item_id])


func native_gold(state: Dictionary) -> int:
	return int(state["bytes"].decode_u32(0x58c)) if not state.is_empty() else 0


func encode_weapon(original_record: PackedByteArray, native_id: int, displayed: Array, persistent: Array,
		current_dur: int, flags: int = -1) -> PackedByteArray:
	if original_record.size() != WEAPON_STRIDE or displayed.size() != 4 or persistent.size() != 4:
		return PackedByteArray()
	if native_id < 0 or native_id >= 200:
		return PackedByteArray()
	var result := original_record.duplicate()
	result[1] = native_id
	if flags >= 0:
		result[0] = flags
	# SC2's persistent instance DUR is an unsigned byte; SC3's u16 extension is
	# retained in companion state, with native storage saturated to255.
	result[2] = clampi(current_dur, 0, 255)
	result[3] = clampi(int(displayed[3]), 1, 255)
	result[4] = clampi(int(persistent[3]), 0, 255)
	# +7 is the SC2 affix ID. SC3 TEC has no verified corresponding byte here.
	for j in range(3):
		result.encode_s16(12 + j * 2, clampi(int(displayed[j]), -32768, 32767))
		result.encode_s16(18 + j * 2, clampi(int(persistent[j]), -32768, 32767))
	return result


## A lossless projection of representable SC3 stats into the native instance.
## The authoritative SC3 slots/TEC/art/effect remain in companion state. Never
## silently saturate DUR here: a larger source value needs a battle extension.
static func encode_projection(original_record: PackedByteArray, instance: Dictionary, rom: PackedByteArray) -> PackedByteArray:
	if original_record.size() != WEAPON_STRIDE:
		return PackedByteArray()
	var source_id := int(instance.get("weapon_id", -1))
	var native_id := source_id if source_id in range(200) else source_id - 40 if source_id in range(240, 245) else -1
	if native_id < 0 or rom.size() < WEAPON_TABLE + (native_id + 1) * TABLE_STRIDE:
		return PackedByteArray()
	var stats: Variant = instance.get("displayed")
	if not stats is Array or stats.size() != 4:
		return PackedByteArray()
	for index in 4:
		if not _whole(stats[index]) or int(stats[index]) < (-128 if index == 2 else 1 if index == 3 else 0) or int(stats[index]) > (255 if index == 3 else 999):
			return PackedByteArray()
	var dur: Variant = instance.get("current_dur")
	if not _whole(dur) or int(dur) < 0 or int(dur) > int(stats[3]):
		return PackedByteArray()
	var result := original_record.duplicate()
	result[0] = 1 if source_id >= 240 else 0
	result[1] = native_id
	result[2] = int(dur)
	result[3] = int(stats[3])
	result[4] = int(stats[3])
	# Native getter7255C/setter71CF8 and battle load/commit prove+5 is TEC.
	# Retain the SC2 hit-based growth cadence in this fusion adaptation.
	var tec: Variant = instance.get("tec", 0)
	if not _whole(tec) or int(tec) not in range(256):
		return PackedByteArray()
	result[5] = int(tec)
	var art_id := int(instance.get("art_id", 255))
	if art_id in [37, 38, 42, 43] and not has_resource_skills(rom):
		return PackedByteArray()
	var native_art := native_art_id(art_id)
	if native_art < 0:
		return PackedByteArray()
	result[6] = native_art
	result[7] = 255 # SC3 effect IDs cannot be interpreted as SC2 affix IDs.
	for index in 3:
		result[8 + index] = 255
		result.encode_s16(12 + index * 2, int(stats[index]))
		result.encode_s16(18 + index * 2, int(stats[index]))
	return result


static func native_art_id(art_id: int) -> int:
	if art_id == 255:
		return 255
	return int(SC3_TO_NATIVE_ART.get(art_id, -1))


static func supports_art_projection(art_id: int) -> bool:
	return native_art_id(art_id) >= 0


static func _whole(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floor(value))


static func has_resource_skills(rom: PackedByteArray) -> bool:
	# The host also checks the entire patched-ROM SHA before booting.
	# The final 3,584-byte SC3 buff blob starts at 0x1126390 and ends at
	# 0x1127190. Earlier art42/43-only snapshots must not expose 26..29 as valid.
	if rom.size() < 0x1127190:
		return false
	return rom.decode_u16(0x42742) == 0x2b1d and rom.decode_u16(0x42924) == 0x2a1d \
		and rom.decode_u32(0x42754) == 0x09126390 and rom.decode_u32(0x42934) == 0x09126410 \
		and rom.decode_u32(0x37C84 + 8) == 0x09126790 and rom.decode_u32(0x3C784 + 8) == 0x09126C90 \
		and rom[0x49f038 + 0x12] == 8 and rom[0x49f038 + 0x17] == 0 \
		and rom[0x49f078 + 0x12] == 8 and rom[0x49f078 + 0x17] == 20 \
		and rom[0x49EFB8 + 0x12] == 8 and rom[0x49EFB8 + 0x17] == 15 \
		and rom[0x49EFF8 + 0x12] == 8 and rom[0x49EFF8 + 0x17] == 15 \
		and rom.decode_u32(0x49EFB8) == 0x7E946896 and rom.decode_u32(0x49EFF8) == 0x5E93558D \
		and rom.decode_u32(0x49f038) == 0x74826382 and rom.decode_u32(0x49f078) == 0x6f826782


## Returns a detached candidate root; callers must validate their gameplay
## gate and commit it with the companion transaction. Native08070354 rebuilds
## cached equipment stats; reproduce those fields so battle reads new stats.
static func replace_weapon(state: Dictionary, slot: int, record: PackedByteArray, rom: PackedByteArray) -> PackedByteArray:
	if state.is_empty() or slot not in range(WEAPON_COUNT) or record.size() != WEAPON_STRIDE:
		return PackedByteArray()
	var original: Variant = state.get("bytes")
	if not original is PackedByteArray or original.size() != ROOT_SIZE:
		return PackedByteArray()
	var next: PackedByteArray = original.duplicate()
	for index in WEAPON_STRIDE:
		next[WEAPONS_OFFSET + slot * WEAPON_STRIDE + index] = record[index]
	if record[0] & 1 or record[1] == 255:
		for index in 3:
			if next[0x34 + index] == slot:
				next[0x34 + index] = 255
	return rebuild_equipment_stats(next, rom)


static func rebuild_equipment_stats(root: PackedByteArray, rom: PackedByteArray) -> PackedByteArray:
	if root.size() != ROOT_SIZE:
		return PackedByteArray()
	var result := root.duplicate()
	var accessory_id := int(result[0x37])
	if accessory_id != 255 and (accessory_id not in range(100, 150) or rom.size() < ITEM_TABLE + (accessory_id + 1) * TABLE_STRIDE):
		return PackedByteArray()
	for stat in 3:
		var base := 0x16 + stat * 10
		var value := int(result.decode_u16(base + 8))
		if accessory_id != 255:
			value = clampi(value + int(rom.decode_s16(ITEM_TABLE + accessory_id * TABLE_STRIDE + 0x24 + stat * 2)), 0, 999)
		result.encode_u16(base + 6, value)
		for equip_slot in 3:
			var weapon_slot := int(result[0x34 + equip_slot])
			var total := value
			if weapon_slot != 255:
				if weapon_slot not in range(WEAPON_COUNT):
					return PackedByteArray()
				total = clampi(value + int(result.decode_s16(WEAPONS_OFFSET + weapon_slot * WEAPON_STRIDE + 12 + stat * 2)), 0, 999)
			result.encode_u16(base + equip_slot * 2, total)
	return result


func commit(state: Dictionary, next_bytes: PackedByteArray, guards: Array = []) -> bool:
	if state.is_empty() or next_bytes.size() != ROOT_SIZE:
		return false
	var before: PackedByteArray = state["bytes"]
	var crc_before: PackedByteArray = core.read_memory(ROOT_CRC, 2)
	if crc_before.size() != 2:
		return false
	var crc_after := PackedByteArray()
	crc_after.resize(2)
	crc_after.encode_u16(0, crc16(next_bytes))
	var writes: Array = [
		{"address": int(state["address"]), "before": before, "after": next_bytes},
		{"address": ROOT_CRC, "before": crc_before, "after": crc_after},
	]
	for guard: Dictionary in guards:
		if not guard.get("address") is int or not guard.get("before") is PackedByteArray or not guard.get("after") is PackedByteArray:
			return false
		writes.append(guard)
	return core.apply_memory_transaction(writes)


static func crc16(bytes: PackedByteArray) -> int:
	var crc := 0xffff
	for byte in bytes:
		crc ^= int(byte)
		for bit in range(8):
			crc = (crc >> 1) ^ (0x8408 if crc & 1 else 0)
	return crc & 0xffff
