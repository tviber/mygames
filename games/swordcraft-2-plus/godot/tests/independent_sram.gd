extends SceneTree

## Independent savedata regression; no user save directories are touched.
## Run from repository root:
## games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot --script res://tests/independent_sram.gd

const BASE_SHA := "eddcaaf0709ffe0228bbf9b74547fca83dac39bea8b68799ff3335912ca6746b"
const CORE_PATH := "res://native/bin/mgba_libretro.dylib"
var failures: Array[String] = []
var results: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> bool:
	if not condition:
		failures.append(message)
		push_error("INDEPENDENT_SRAM_FAIL: " + message)
	return condition


func _hash(bytes: PackedByteArray) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	return hashing.finish().hex_encode()


func _run() -> void:
	var rom := FileAccess.get_file_as_bytes("res://../.tools/sc2-original.gba")
	if not _check(_hash(rom) == BASE_SHA, "Read the exact supplied local original ROM"):
		quit(1)
		return
	var source_path := ""
	var directory := ProjectSettings.globalize_path("res://../original")
	for name in DirAccess.get_files_at(directory):
		if name.to_lower().ends_with(".sav"):
			source_path = directory.path_join(name)
			break
	if not _check(not source_path.is_empty(), "An original .sav is available for the read-only import test"):
		quit(1)
		return
	var supplied := FileAccess.get_file_as_bytes(source_path)
	if not _check(supplied.size() == 8192, "Supplied original save has the actual 8KiB EEPROM size"):
		quit(1)
		return
	var source_hash := _hash(supplied)
	var source_blank := supplied.count(255) == supplied.size() or supplied.count(0) == supplied.size()
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sc3_patch.json"))
	var patched := rom.duplicate()
	if int(manifest.get("append_bytes", 0)) > 0:
		patched.resize(int(manifest["append_base"]))
		patched.append_array(str(manifest["append_hex"]).hex_decode())
	for change in manifest["writes"]:
		var offset := int(change["offset"])
		var before: PackedByteArray = str(change["before"]).hex_decode()
		var after: PackedByteArray = str(change["after"]).hex_decode()
		if not _check(offset >= 0 and offset + before.size() <= rom.size()
				and before.size() == after.size()
				and rom.slice(offset, offset + before.size()) == before,
				"Patch before bytes and bounds match original"):
			quit(1)
			return
		for index in after.size():
			patched[offset + index] = after[index]
	if not _check(_hash(patched) == manifest["patched_sha256"], "SRAM test uses exact reviewed merged patch"):
		quit(1)
		return
	for mode in ["original", "sc3"]:
		var core: RefCounted = ClassDB.instantiate("GbaCore")
		var isolated := "/tmp/sc2-sram-audit-%d-%s" % [OS.get_process_id(), mode]
		DirAccess.make_dir_recursive_absolute(isolated)
		var error: String = core.open(ProjectSettings.globalize_path(CORE_PATH), rom if mode == "original" else patched,
			"independent-review.gba", isolated)
		if not _check(error.is_empty(), "Core opens " + mode + " in isolated temporary directory: " + error):
			core.close()
			continue
		var initial: PackedByteArray = core.get_save_ram()
		_check(initial.size() in [8192, 131072], "Initial savedata capacity is valid")
		_check(core.restore_save_ram(supplied), "8KiB import succeeds before first frame")
		var early: PackedByteArray = core.get_save_ram()
		_check(early.slice(0, 8192) == supplied, "Imported bytes match in autodetection buffer")
		var detected_at := -1
		for batch in range(50):
			# Start advances past logos/title so EEPROM reads occur. No A press or
			# in-game save operation is issued, preserving the provided source data.
			core.run_frames((1 << 3) if batch % 2 == 0 else 0, 120)
			if detected_at < 0 and core.get_save_ram().size() == 8192:
				detected_at = (batch + 1) * 120
			core.take_audio()
		var after_boot: PackedByteArray = core.get_save_ram()
		_check(detected_at > 0, "Actual EEPROM is detected after Start")
		_check(after_boot.size() == 8192 and after_boot == supplied, "6000-frame boot preserves imported EEPROM bytes")
		_check(not core.restore_save_ram(PackedByteArray([0, 1, 2])), "Malformed save is rejected")
		_check(core.get_save_ram() == after_boot, "Rejected save does not modify current savedata")
		var state: PackedByteArray = core.save_state()
		_check(not state.is_empty(), "State serializer produces a nonempty file")
		core.run_frames(0, 30)
		var frame_after: String = _hash(core.get_frame())
		_check(core.load_state(state), "State can be restored")
		core.run_frames(0, 30)
		_check(_hash(core.get_frame()) == frame_after, "State replay is deterministic after save import")
		_check(core.get_save_ram() == supplied, "State replay preserves original save bytes")
		results.append({"mode": mode, "initial_capacity": initial.size(), "detected_capacity": after_boot.size(),
			"detected_by_frame": detected_at, "frames_run": 6060, "imported_save_sha256": source_hash,
			"serialize_size": state.size(), "bad_save_rejected": true, "deterministic_state_replay": true,
			"isolated_save_directory": isolated})
		core.close()
		core = null
	_check(_hash(FileAccess.get_file_as_bytes(source_path)) == source_hash, "Original supplied .sav file remained byte-identical on disk")
	var report := {"status": "PASS" if failures.is_empty() else "FAIL", "base_rom_sha256": BASE_SHA,
		"merged_patch_sha256": manifest["patched_sha256"], "source_save_bytes": supplied.size(),
		"source_save_is_blank": source_blank,
		"scope": "EEPROM buffer import, byte preservation, malformed-size rejection and savestate replay. A blank supplied EEPROM does not verify Continue Game or loaded inventory.",
		"source_save_sha256": source_hash, "source_file_unmodified": _hash(FileAccess.get_file_as_bytes(source_path)) == source_hash,
		"modes": results, "failures": failures,
		"reproduction_command": "games/demon-castle/.tools/godot/godot --headless --path games/swordcraft-2-plus/godot --script res://tests/independent_sram.gd"}
	var output := FileAccess.open("res://../analysis/independent_sram_runtime.json", FileAccess.WRITE)
	if output == null:
		push_error("Unable to write independent SRAM result report")
		quit(1)
		return
	output.store_string(JSON.stringify(report, "  ") + "\n")
	output.close()
	print("INDEPENDENT_SRAM_%s modes=%d source_save_unmodified=%s" % [report["status"], results.size(), report["source_file_unmodified"]])
	quit(0 if failures.is_empty() else 1)
