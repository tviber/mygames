extends Node

const ROM_PATH := "res://../.tools/sc2-original.gba"
const CORE_PATH := "res://native/bin/mgba_libretro.dylib"
var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error("FAIL: " + message)


func _ready() -> void:
	call_deferred("run_tests")


func run_tests() -> void:
	var original := FileAccess.get_file_as_bytes(ROM_PATH)
	check(not original.is_empty(), "Local original ROM cache exists")
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sc3_patch.json"))
	var patched := original.duplicate()
	patched.resize(int(manifest.get("append_base", patched.size())))
	patched.append_array(str(manifest.get("append_hex", "")).hex_decode())
	for change in manifest["writes"]:
		var offset := int(change["offset"])
		var before: PackedByteArray = str(change["before"]).hex_decode()
		var after: PackedByteArray = str(change["after"]).hex_decode()
		check(patched.slice(offset, offset + before.size()) == before, "Patch original bytes match")
		for i in after.size():
			patched[offset + i] = after[i]
	check(hash_bytes(patched) == manifest["patched_sha256"], "Patch output hash matches reviewed manifest")
	check(patched.size() <= 0x02000000, "Font extension remains within GBA ROM capacity")

	# This is a core regression test, separate from the human-input playtest.
	# Identical input must preserve title/selection/opening event rendering.
	var reference: Array[String] = []
	var screenshot_dir := "/tmp/sc2-runtime-check"
	DirAccess.make_dir_recursive_absolute(screenshot_dir)
	var changed_frames := 0
	var audio_nonzero := false
	for mode in ["original", "sc3"]:
		var core: RefCounted = ClassDB.instantiate("GbaCore")
		var error: String = core.open(ProjectSettings.globalize_path(CORE_PATH), original if mode == "original" else patched,
			"test.gba", screenshot_dir)
		check(error.is_empty(), "Core opens " + mode + ": " + error)
		if not error.is_empty():
			continue
		check(absf(core.get_fps() - 59.7275) < 0.001, "Correct GBA frame rate")
		check(core.get_sample_rate() > 30000.0, "GBA audio sample rate available")
		print("GBA_SAVE_RAM_INITIAL mode=%s bytes=%d" % [mode, core.get_save_ram().size()])
		var previous := ""
		var frame_index := 0
		for sample in range(7200):
			# Allow logos/title to render, then press Start, A, and advance dialogue.
			var keys := 0
			var input_batch := int(sample / 8)
			if input_batch in [30, 300, 600]:
				keys = 1 << 3
			elif input_batch > 35 and input_batch % 3 == 0:
				keys = 1 << 8
			core.run_frames(keys, 1)
			frame_index += 1
			var frame: PackedByteArray = core.get_frame()
			check(frame.size() == 240 * 160 * 4, "Framebuffer keeps native dimensions")
			var hash := hash_bytes(frame)
			if mode == "original":
				reference.append(hash)
				if hash != previous:
					changed_frames += 1
			else:
				check(hash == reference[sample], "Original/fused visual event parity frame %d" % frame_index)
			previous = hash
			var audio: PackedVector2Array = core.take_audio()
			for pair in audio:
				if pair.length_squared() > 0.000001:
					audio_nonzero = true
					break
			if frame_index in [168, 408, 808, 1448, 1920, 3608, 5208, 7200]:
				var image := Image.create_from_data(240, 160, false, Image.FORMAT_RGBA8, frame)
				image.resize(960, 640, Image.INTERPOLATE_NEAREST)
				image.save_png(screenshot_dir.path_join("%s-%04d.png" % [mode, frame_index]))
		var sram: PackedByteArray = core.get_save_ram()
		print("GBA_SAVE_RAM mode=%s bytes=%d" % [mode, sram.size()])
		check(sram.size() in [0x2000, 0x20000], "EEPROM storage or autodetection buffer exposed")
		check(core.restore_save_ram(sram), "SRAM exact-size import succeeds")
		check(not core.restore_save_ram(PackedByteArray([1, 2, 3])), "Malformed SRAM rejected")
		var state: PackedByteArray = core.save_state()
		check(not state.is_empty(), "Savestate serializes")
		core.run_frames(0, 30)
		var future_hash := hash_bytes(core.get_frame())
		check(core.load_state(state), "Savestate restores")
		core.run_frames(0, 30)
		check(hash_bytes(core.get_frame()) == future_hash, "Savestate replay deterministic")
		core.close()
		core = null
	check(changed_frames > 20, "Game advances through many rendered frames")
	check(audio_nonzero, "Core produces real stereo audio")
	if failures.is_empty():
		print("FAITHFUL_RUNTIME_PASS original_fused_frames=%d audio=true replay=true" % (reference.size() * 2))
		get_tree().quit(0)
	else:
		print("FAITHFUL_RUNTIME_FAIL count=%d" % failures.size())
		get_tree().quit(1)


func hash_bytes(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()
