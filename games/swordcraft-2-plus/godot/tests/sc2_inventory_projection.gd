extends SceneTree

const BRIDGE := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
var failures: Array[String] = []


func _initialize() -> void:
	var rom := FileAccess.get_file_as_bytes("res://../.tools/sc2-original.gba")
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sc3_patch.json"))
	rom.resize(int(manifest["append_base"]))
	rom.append_array(str(manifest["append_hex"]).hex_decode())
	for change: Dictionary in manifest["writes"]:
		var bytes := str(change["after"]).hex_decode()
		for i in bytes.size():
			rom[int(change["offset"]) + i] = bytes[i]
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/sc2_inventory_projection.json"))
	check(fixture["patched_sha256"] == manifest["patched_sha256"], "Native golden cases match current patch")
	for row: Dictionary in fixture["cases"]:
		var before := str(row["before_hex"]).hex_decode()
		var record := before.slice(0xa8, 0xc0)
		var instance := {"weapon_id": row["source_id"], "displayed": row["stats"], "current_dur": row["current_dur"], "art_id": 255}
		var projected: PackedByteArray = BRIDGE.encode_projection(record, instance, rom)
		check(projected.size() == 24, "Projection succeeds")
		var next: PackedByteArray = BRIDGE.replace_weapon({"bytes": before}, 0, projected, rom)
		check(next == str(row["after_hex"]).hex_decode(), "Entire inventory+equipment root matches native functions")
		check(BRIDGE.crc16(next) == int(row["crc"]), "Root CRC matches native routine")
		for art_id in [37, 38, 42, 43]:
			var exclusive := instance.duplicate(true)
			exclusive["art_id"] = art_id
			var exclusive_record: PackedByteArray = BRIDGE.encode_projection(record, exclusive, rom)
			check(exclusive_record.size() == 24 and exclusive_record[6] == BRIDGE.native_art_id(art_id),
				"Exclusive skill %d projects into installed native dispatcher slot%d" % [art_id, BRIDGE.native_art_id(art_id)])
		var unsupported := instance.duplicate(true)
		unsupported["art_id"] = 21
		check(BRIDGE.encode_projection(record, unsupported, rom).is_empty(), "Unmapped SC3 skill rejects instead of silently becoming empty")
		var unpatched := rom.duplicate()
		unpatched[0x42742] = 0x18
		check(not BRIDGE.has_resource_skills(unpatched), "Exclusive skills require the combined dispatcher ROM")
		var exclusive := instance.duplicate(true)
		exclusive["art_id"] = 42
		check(BRIDGE.encode_projection(record, exclusive, unpatched).is_empty(), "Exclusive skill cannot be projected into a ROM without its dispatcher")
		exclusive["art_id"] = 43
		check(BRIDGE.encode_projection(record, exclusive, unpatched).is_empty(), "HP conversion cannot be projected without its dispatcher")
		exclusive["art_id"] = 37
		check(BRIDGE.encode_projection(record, exclusive, unpatched).is_empty(), "Defense buff cannot be projected without its dispatcher")
		exclusive["art_id"] = 38
		check(BRIDGE.encode_projection(record, exclusive, unpatched).is_empty(), "Attack buff cannot be projected without its dispatcher")
		var invalid := instance.duplicate(true)
		invalid["displayed"][3] = 256
		check(BRIDGE.encode_projection(record, invalid, rom).is_empty(), "Wide DUR rejects rather than silently truncating")
		invalid = instance.duplicate(true)
		invalid["weapon_id"] = 200
		check(BRIDGE.encode_projection(record, invalid, rom).is_empty(), "SC3 bow cannot become native mold")
	if failures.is_empty():
		print("SC2_INVENTORY_PROJECTION_PASS cases=%d native_recalc=true equipment_cache=true crc=true" % fixture["cases"].size())
	quit(0 if failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
		push_error(label)
