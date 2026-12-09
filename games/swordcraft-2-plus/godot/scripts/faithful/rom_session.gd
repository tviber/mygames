class_name RomSession
extends Control

## The original game's own interpreter owns every event, map, actor and battle.
## The Godot layer owns presentation, input, audio, and separate local saves.

const ROM_SHA256 := "eddcaaf0709ffe0228bbf9b74547fca83dac39bea8b68799ff3335912ca6746b"
const CORE_PATH := "res://native/bin/mgba_libretro.dylib"
const PATCH_PATH := "res://data/sc3_patch.json"
const COMPANION_STATE_SCRIPT := preload("res://scripts/faithful/sc3_companion_state.gd")
const FORGE_SCRIPT := preload("res://scripts/faithful/sc3_forge_runtime.gd")
const FORGE_PANEL_SCRIPT := preload("res://scripts/faithful/sc3_forge_panel.gd")
const COLLECTION_PANEL_SCRIPT := preload("res://scripts/faithful/sc3_collection_panel.gd")
const INVENTORY_SCRIPT := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
const NATIVE_LINK_SCRIPT := preload("res://scripts/faithful/sc3_forge_native_link.gd")
const GAME_GATE := preload("res://scripts/faithful/sc2_gameplay_gate.gd")
const UI_STYLE := preload("res://scripts/faithful/sc3_ui_style.gd")
const STATE_BUNDLE_MAGIC := "SC3STATE1"
const HELP_FULL := "方向键 / WASD 移动　J / Z 确认　K / X 返回　Enter 开始　Q / E 肩键　F2 锻冶　F3 道具与饰品　F1 隐藏"
const HELP_COMPACT := "方向键移动　J / Z 确认　K / X 返回　Esc 菜单　F1 隐藏"
const BUTTON_KEYS := {
	0: [KEY_K, KEY_X], 2: [KEY_SHIFT], 3: [KEY_ENTER],
	4: [KEY_UP, KEY_W], 5: [KEY_DOWN, KEY_S],
	6: [KEY_LEFT, KEY_A], 7: [KEY_RIGHT, KEY_D],
	8: [KEY_J, KEY_Z, KEY_SPACE], 10: [KEY_Q], 11: [KEY_E],
}

var core: RefCounted
var original_rom: PackedByteArray
var rom_filename := ""
var mode := "sc3"
var patch: Dictionary = {}
var paused := false
var ready_to_play := false
var frame_count := 0
var accumulator := 0.0
var save_elapsed := 0.0
var held_touch := 0
var _last_save: PackedByteArray
var _screen: TextureRect
var _texture: ImageTexture
var _audio_player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _menu: PanelContainer
var _menu_column: VBoxContainer
var _notice: Label
var _notice_time := 0.0
var _help: Label
var _pause_button: Button
var _mode_option: OptionButton
var _forge_menu_button: Button
var _collection_menu_button: Button
var _restore_menu_button: Button
var _import_dialog: FileDialog
var _error_label: Label
var companion: RefCounted = COMPANION_STATE_SCRIPT.new()
var _forge_panel: Control
var _collection_panel: Control
var _forge_runtime: RefCounted
var _native_link: RefCounted
var _active_rom: PackedByteArray


func _ready() -> void:
	_build_ui()
	_load_rom()
	if not original_rom.is_empty():
		_boot()
	get_tree().auto_accept_quit = false
	get_viewport().size_changed.connect(_layout)
	_layout()


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("101421")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_screen = TextureRect.new()
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_screen.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_screen)

	_pause_button = Button.new()
	_pause_button.text = "菜单  Esc"
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.add_theme_font_size_override("font_size", 15)
	_pause_button.add_theme_stylebox_override("normal", UI_STYLE.box(Color(0.06, 0.09, 0.14, 0.86), UI_STYLE.GOLD, 1, UI_STYLE.RADIUS_CONTROL, 5))
	_pause_button.add_theme_stylebox_override("hover", UI_STYLE.box(UI_STYLE.TEAL_DARK, UI_STYLE.GOLD, 1, UI_STYLE.RADIUS_CONTROL, 5))
	_pause_button.add_theme_stylebox_override("pressed", UI_STYLE.box(UI_STYLE.TEAL, UI_STYLE.GOLD, 1, UI_STYLE.RADIUS_CONTROL, 5))
	_pause_button.add_theme_color_override("font_color", UI_STYLE.WHITE)
	_pause_button.add_theme_color_override("font_hover_color", UI_STYLE.WHITE)
	_pause_button.pressed.connect(func() -> void: set_paused(not paused))
	add_child(_pause_button)
	_help = Label.new()
	_help.text = HELP_FULL
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.add_theme_font_size_override("font_size", 15)
	_help.modulate = Color("c6c8ce")
	_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_help)

	_notice = Label.new()
	_notice.theme = UI_STYLE.make_theme(18)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_notice.add_theme_font_size_override("font_size", 18)
	_notice.add_theme_color_override("font_color", UI_STYLE.WHITE)
	_notice.add_theme_stylebox_override("normal", UI_STYLE.box(Color(0.05, 0.08, 0.13, 0.96), UI_STYLE.GOLD, 2, UI_STYLE.RADIUS_CARD, 10))
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.visible = false
	add_child(_notice)

	_menu = PanelContainer.new()
	_menu.visible = false
	_menu.theme = UI_STYLE.make_theme()
	_menu.add_theme_stylebox_override("panel", UI_STYLE.window_frame())
	_menu.add_child(UI_STYLE.FrameArt.new(UI_STYLE.PAD_WINDOW))
	add_child(_menu)
	_menu.resized.connect(_center_menu)
	var menu_scroll := ScrollContainer.new()
	menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	menu_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu.add_child(menu_scroll)
	var v := VBoxContainer.new()
	_menu_column = v
	v.add_theme_constant_override("separation", UI_STYLE.GAP_S)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_scroll.add_child(v)
	var heading := UI_STYLE.title_label("铸剑物语2")
	v.add_child(heading)
	var divider := HSeparator.new()
	v.add_child(divider)
	v.add_child(UI_STYLE.caption_label("版本"))
	_mode_option = OptionButton.new()
	_mode_option.focus_mode = Control.FOCUS_NONE
	_mode_option.custom_minimum_size.y = 38
	_mode_option.add_item("原版")
	_mode_option.add_item("强化版")
	_mode_option.select(1)
	_mode_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_option.item_selected.connect(_on_mode_selected)
	v.add_child(_mode_option)
	v.add_child(UI_STYLE.caption_label("游戏"))
	_add_menu_button(v, "返回游戏", func() -> void: set_paused(false), "Esc")
	_forge_menu_button = _add_menu_button(v, "锻冶工坊", open_workshop, "F2")
	_collection_menu_button = _add_menu_button(v, "道具与饰品", open_collection, "F3")
	_restore_menu_button = _add_menu_button(v, "撤销上次工坊操作", restore_workshop_checkpoint)
	v.add_child(UI_STYLE.caption_label("存档"))
	_add_menu_button(v, "即时保存", quick_save, "F5")
	_add_menu_button(v, "读取即时存档", quick_load, "F8")
	_add_menu_button(v, "导入 GBA 存档", func() -> void: _import_dialog.popup_centered_ratio(0.7))
	v.add_child(UI_STYLE.caption_label("其他"))
	_add_menu_button(v, "按键说明", func() -> void:
		show_notice("J/Z/空格=A，K/X=B，Enter=Start，Shift=Select，Q/E=L/R，Tab=快进", 8.0))
	_error_label = Label.new()
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.add_theme_font_size_override("font_size", 14)
	_error_label.add_theme_color_override("font_color", UI_STYLE.CORAL)
	v.add_child(_error_label)

	_import_dialog = FileDialog.new()
	_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_import_dialog.filters = PackedStringArray(["*.sav ; GBA save"])
	_import_dialog.title = "导入 GBA 存档"
	_import_dialog.file_selected.connect(_import_save)
	add_child(_import_dialog)
	_audio_player = AudioStreamPlayer.new()
	add_child(_audio_player)


func _add_menu_button(parent: Control, label_text: String, action: Callable, shortcut_text: String = "") -> Button:
	var button := Button.new()
	button.text = label_text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 38
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	if not shortcut_text.is_empty():
		var hint := Label.new()
		hint.text = shortcut_text
		hint.add_theme_font_size_override("font_size", 14)
		hint.add_theme_color_override("font_color", UI_STYLE.INK_FAINT)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hint.offset_right = -12
		button.add_child(hint)
	return button


func _layout() -> void:
	var vp := get_viewport_rect().size
	# The actual framebuffer is always 240x160. Letterboxing preserves all pixels.
	var scale_factor := maxf(1.0, floorf(minf(vp.x / 240.0, vp.y / 160.0)))
	if vp.x < 240.0 or vp.y < 160.0:
		scale_factor = minf(vp.x / 240.0, vp.y / 160.0)
	_screen.size = Vector2(240, 160) * scale_factor
	_screen.position = (vp - _screen.size) * 0.5
	_help.position = Vector2(0, vp.y - 28)
	_help.size = Vector2(vp.x, 24)
	_help.text = HELP_FULL if vp.x >= 1000.0 else HELP_COMPACT
	_pause_button.position = Vector2(vp.x - 110, 6)
	_pause_button.size = Vector2(104, 30)
	var menu_min := _menu_column.get_combined_minimum_size() + UI_STYLE.PAD_WINDOW * 2.0
	_menu.size = Vector2(
		minf(maxf(menu_min.x, 460.0), vp.x - 20.0),
		minf(menu_min.y, vp.y - 24.0)
	)
	_center_menu()
	if is_instance_valid(_collection_panel):
		_collection_panel.size = vp
	_place_notice()


func _place_notice() -> void:
	if _notice == null or not _notice.visible:
		return
	var vp := get_viewport_rect().size
	var size := _notice.get_minimum_size()
	size.x = minf(size.x, vp.x - 32.0)
	_notice.size = size
	_notice.position = Vector2((vp.x - size.x) * 0.5, vp.y - 72.0)


func _center_menu() -> void:
	if _menu != null:
		_menu.position = (get_viewport_rect().size - _menu.size) * 0.5


func _load_rom() -> void:
	var cache := ProjectSettings.globalize_path("res://../.tools/sc2-original.gba")
	if FileAccess.file_exists(cache):
		original_rom = FileAccess.get_file_as_bytes(cache)
		rom_filename = "sc2-original.gba"
	var folder := ProjectSettings.globalize_path("res://../original")
	var filenames := DirAccess.get_files_at(folder)
	for filename in filenames:
		if not original_rom.is_empty():
			break
		if not filename.ends_with(".zip"):
			continue
		var reader := ZIPReader.new()
		if reader.open(folder.path_join(filename)) != OK:
			continue
		for entry in reader.get_files():
			if not entry.to_lower().ends_with(".gba"):
				continue
			var bytes := reader.read_file(entry)
			if bytes.size() > 0xb0 and bytes.slice(0xac, 0xb0).get_string_from_ascii() == "BSKJ":
				original_rom = bytes
				rom_filename = entry
				break
		reader.close()
		if not original_rom.is_empty():
			break
	# Also accept a locally supplied raw ROM; no ROM is downloaded or distributed.
	if original_rom.is_empty():
		for filename in filenames:
			if filename.to_lower().ends_with(".gba"):
				var bytes := FileAccess.get_file_as_bytes(folder.path_join(filename))
				if bytes.size() > 0xb0 and bytes.slice(0xac, 0xb0).get_string_from_ascii() == "BSKJ":
					original_rom = bytes
					rom_filename = filename
					break
	if original_rom.is_empty():
		_fail("没有找到二代 BSKJ ROM。请保留 original 目录中的本地 .gba 或 .zip。")
		return
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(original_rom)
	if hashing.finish().hex_encode() != ROM_SHA256:
		_fail("当前游戏文件版本不受支持。")
		original_rom.clear()
		return
	if FileAccess.file_exists(PATCH_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATCH_PATH))
		if parsed is Dictionary:
			patch = parsed


func _boot() -> void:
	_close_workshop()
	_close_collection()
	if core != null:
		_save_ram()
		core.close()
	if _audio_player.playing:
		_audio_player.stop()
	_playback = null
	_audio_player.stream = null
	ready_to_play = false
	_update_mode_controls()
	if not ClassDB.class_exists("GbaCore"):
		_fail("游戏运行组件未加载。请重新安装运行组件后打开游戏。")
		return
	core = ClassDB.instantiate("GbaCore")
	var bytes := original_rom.duplicate()
	if mode == "sc3":
		var patch: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sc3_patch.json"))
		if patch.get("base_sha256", "") != ROM_SHA256:
			_fail("强化版内容未准备好，游戏未启动。")
			return
		var appended: PackedByteArray = str(patch.get("append_hex", "")).hex_decode()
		var append_base := int(patch.get("append_base", bytes.size()))
		if append_base < bytes.size() or append_base + appended.size() > 0x02000000:
			_fail("游戏文件容量不足，无法启动。")
			return
		bytes.resize(append_base)
		bytes.append_array(appended)
		for change in patch.get("writes", []):
			var offset := int(change["offset"])
			var before: PackedByteArray = str(change["before"]).hex_decode()
			var after: PackedByteArray = str(change["after"]).hex_decode()
			if offset < 0 or offset + before.size() > bytes.size() or before.size() != after.size() or bytes.slice(offset, offset + before.size()) != before:
				_fail("强化版内容不完整，游戏未启动。")
				return
			for i in after.size():
				bytes[offset + i] = after[i]
		if _sha256(bytes) != str(patch.get("patched_sha256", "")):
			_fail("强化版内容不完整，游戏未启动。")
			return
	_active_rom = bytes
	DirAccess.make_dir_recursive_absolute(_save_directory())
	var error: String = core.open(ProjectSettings.globalize_path(CORE_PATH), bytes, rom_filename, _save_directory())
	if not error.is_empty():
		_fail(error)
		return
	var save_path := _save_directory().path_join("game.sav")
	var disk_save := PackedByteArray()
	if FileAccess.file_exists(save_path):
		disk_save = FileAccess.get_file_as_bytes(save_path)
		if not core.restore_save_ram(disk_save):
			_fail("本地存档大小不匹配，原存档已保留。")
			return
	_last_save = core.get_save_ram()
	companion.clear()
	_restore_companion_sidecar(disk_save)
	if DisplayServer.get_name() != "headless":
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = core.get_sample_rate()
		generator.buffer_length = 0.15
		_audio_player.stream = generator
		_audio_player.play()
		_playback = _audio_player.get_stream_playback()
	accumulator = 0.0
	frame_count = 0
	ready_to_play = true
	_error_label.text = ""
	set_paused(false)
	print("FAITHFUL_RUNTIME_READY mode=%s fps=%.8f core=%s" % [mode, core.get_fps(), core.get_core_version()])


func _process(delta: float) -> void:
	if _notice_time > 0.0:
		_notice_time -= delta
		_notice.visible = _notice_time > 0.0
	if not ready_to_play or paused:
		return
	var fast := Input.is_key_pressed(KEY_TAB)
	accumulator += minf(delta, 0.1) * (3.0 if fast else 1.0)
	var step: float = 1.0 / core.get_fps()
	var frames := mini(18, int(accumulator / step))
	if frames <= 0:
		return
	accumulator -= frames * step
	core.run_frames(_buttons(), frames)
	frame_count += frames
	_update_video()
	var samples: PackedVector2Array = core.take_audio()
	if not fast and _playback != null and _playback.can_push_buffer(samples.size()):
		_playback.push_buffer(samples)
	save_elapsed += delta
	if save_elapsed >= 2.0:
		save_elapsed = 0.0
		_save_ram()


func _update_video() -> void:
	var bytes: PackedByteArray = core.get_frame()
	if bytes.size() != 240 * 160 * 4:
		return
	var image := Image.create_from_data(240, 160, false, Image.FORMAT_RGBA8, bytes)
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
		_screen.texture = _texture
	else:
		_texture.update(image)


func _buttons() -> int:
	var mask := held_touch
	for id in BUTTON_KEYS:
		for key in BUTTON_KEYS[id]:
			if Input.is_key_pressed(key):
				mask |= 1 << int(id)
	return mask


func _unhandled_input(event: InputEvent) -> void:
	if event is not InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE:
			if is_instance_valid(_forge_panel):
				_close_workshop()
				set_paused(true)
			elif is_instance_valid(_collection_panel):
				_close_collection()
				set_paused(true)
			else:
				set_paused(not paused)
		KEY_F2:
			open_workshop()
		KEY_F3:
			open_collection()
		KEY_F1:
			_help.visible = not _help.visible
			_pause_button.visible = _help.visible
		KEY_F5:
			quick_save()
		KEY_F8:
			quick_load()
		KEY_F11:
			var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN)


func set_paused(value: bool) -> void:
	if not value:
		_close_workshop()
		_close_collection()
	paused = value
	_menu.visible = value and not is_instance_valid(_forge_panel) and not is_instance_valid(_collection_panel)
	held_touch = 0
	accumulator = 0.0
	_layout()
	call_deferred("_center_menu")
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner != null:
		focus_owner.release_focus()
	if value:
		_save_ram()


func _save_directory() -> String:
	return ProjectSettings.globalize_path("user://faithful_sc2/%s/%s" % [ROM_SHA256.left(12), mode])


func _save_ram() -> void:
	if core == null or not ready_to_play:
		return
	var bytes: PackedByteArray = core.get_save_ram()
	# Initial libretro autodetection buffer is 128KiB; the game's EEPROM is
	# exactly 8192 bytes. Never autosave the temporary detection allocation.
	if bytes.size() != 8192 or bytes == _last_save:
		return
	# Publish the hash-addressed companion first, then the EEPROM. Failure at
	# either write leaves the last complete pair discoverable on next boot.
	var saved: Dictionary = companion.to_dict()
	var digest := _sha256(bytes)
	saved["native_save_sha256"] = digest
	if not _atomic_write(_save_directory().path_join("companion-%s.json" % digest), JSON.stringify(saved).to_utf8_buffer()):
		return
	if _atomic_write(_save_directory().path_join("game.sav"), bytes):
		_last_save = bytes
		companion.native_save_sha256 = digest


func _restore_companion_sidecar(native_save: PackedByteArray) -> void:
	if native_save.size() != 8192:
		return
	var digest := _sha256(native_save)
	var path := _save_directory().path_join("companion-%s.json" % digest)
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or str(parsed.get("native_save_sha256", "")) != digest:
		return
	var runtime: RefCounted = FORGE_SCRIPT.new(companion)
	runtime.import_companion(parsed)


func open_workshop(trial: bool = false) -> void:
	if not ready_to_play or mode != "sc3":
		show_notice("切换到强化版后可使用锻冶工坊。")
		return
	if not trial:
		var gate: Dictionary = GAME_GATE.inspect(core, true)
		if not gate.get("ok", false):
			show_notice("进入自由移动后可使用锻冶工坊。")
			return
	_close_workshop()
	_close_collection()
	set_paused(true)
	_forge_runtime = FORGE_SCRIPT.new(companion)
	if trial:
		_forge_runtime = _forge_runtime.make_trial()
	else:
		_native_link = NATIVE_LINK_SCRIPT.new(INVENTORY_SCRIPT.new(core), _active_rom, _native_workshop_write_allowed)
		var result: Dictionary = _native_link.sync(_forge_runtime)
		if not result.get("ok", false):
			show_notice(str(result.get("error", "暂时无法打开工坊。")), 5.0)
		_forge_runtime.native_link = _native_link
	_forge_panel = FORGE_PANEL_SCRIPT.new(_forge_runtime)
	_forge_panel.is_trial = trial
	if not trial:
		_forge_panel.operation_committed.connect(_persist_companion_now)
	_forge_panel.closed.connect(func() -> void:
		_forge_panel = null
		set_paused(true))
	add_child(_forge_panel)
	_menu.visible = false


func _native_workshop_write_allowed() -> bool:
	if not ready_to_play or mode != "sc3" or not paused:
		return false
	return bool(GAME_GATE.inspect(core, paused).get("ok", false))


func _close_workshop() -> void:
	if is_instance_valid(_forge_panel):
		_forge_panel.queue_free()
	_forge_panel = null
	_forge_runtime = null
	_native_link = null


func open_collection() -> void:
	if not ready_to_play or mode != "sc3":
		show_notice("切换到强化版后可查看道具与饰品。")
		return
	var gate: Dictionary = GAME_GATE.inspect(core, true)
	if not gate.get("ok", false):
		show_notice("进入自由移动后可查看道具与饰品。")
		return
	if is_instance_valid(_collection_panel):
		return
	_close_workshop()
	set_paused(true)
	_collection_panel = COLLECTION_PANEL_SCRIPT.new(INVENTORY_SCRIPT.new(core), patch)
	_collection_panel.closed.connect(func() -> void:
		_collection_panel = null
		set_paused(true))
	add_child(_collection_panel)
	_menu.visible = false
	_layout()


func _close_collection() -> void:
	if is_instance_valid(_collection_panel):
		_collection_panel.queue_free()
	_collection_panel = null


func _persist_companion_now() -> void:
	if not ready_to_play or core == null or companion == null:
		return
	# RAM inventory edits have not yet reached EEPROM. Save the live core and
	# companion together; never attach new materials to an older GBA save hash.
	var native_state: PackedByteArray = core.save_state()
	if not native_state.is_empty():
		if _atomic_write(_workshop_state_path(), _encode_state_bundle(native_state)):
			_restore_menu_button.visible = true


func _workshop_state_path() -> String:
	return _quick_state_path().replace("quick-sc3v1-", "workshop-sc3v1-")


func restore_workshop_checkpoint() -> void:
	if not ready_to_play or not FileAccess.file_exists(_workshop_state_path()):
		show_notice("当前版本尚无工坊操作存档。")
		return
	if _restore_state_bundle(FileAccess.get_file_as_bytes(_workshop_state_path())):
		set_paused(false)
		core.run_frames(0, 1)
		_update_video()
		show_notice("已恢复上次工坊操作。")
	else:
		show_notice("工坊操作存档与当前版本不兼容。")


func _atomic_write(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		show_notice("存档写入失败，请检查本地目录。")
		return false
	file.store_buffer(bytes)
	file.close()
	if DirAccess.rename_absolute(path + ".tmp", path) != OK:
		show_notice("存档替换失败，原存档已保留。")
		return false
	return true


func quick_save() -> void:
	if not ready_to_play:
		return
	_save_ram()
	var state: PackedByteArray = core.save_state()
	if state.is_empty():
		show_notice("即时保存失败，原即时存档已保留。")
		return
	var bundle := _encode_state_bundle(state)
	if _atomic_write(_quick_state_path(), bundle):
		show_notice("即时存档已保存。")


func quick_load() -> void:
	_close_workshop()
	_close_collection()
	var path := _quick_state_path()
	if not ready_to_play or not FileAccess.file_exists(path):
		show_notice("当前版本尚无即时存档。")
		return
	if _restore_state_bundle(FileAccess.get_file_as_bytes(path)):
		core.run_frames(0, 1)
		_update_video()
		set_paused(false)
		show_notice("即时存档已读取。")
	else:
		show_notice("即时存档与当前游戏版本不兼容。")


func _quick_state_path() -> String:
	# A quickstate contains engine RAM, including the relocated font pointer.
	# It cannot be shared across patches or emulator versions like EEPROM can.
	var rom_hash: String = str(patch.get("patched_sha256", "")) if mode == "sc3" else ROM_SHA256
	var version: String = core.get_core_version() if core != null else "unloaded"
	var version_hash := _sha256(version.to_utf8_buffer()).left(12)
	return _save_directory().path_join("quick-sc3v1-%s-%s.state" % [rom_hash.left(16), version_hash])


func _encode_state_bundle(native_state: PackedByteArray) -> PackedByteArray:
	var metadata := JSON.stringify({
		"companion": companion.to_dict(),
		"mode": mode,
		"native_sha256": _sha256(native_state),
	}).to_utf8_buffer()
	var bundle := STATE_BUNDLE_MAGIC.to_utf8_buffer()
	var length := PackedByteArray()
	length.resize(4)
	length.encode_u32(0, metadata.size())
	bundle.append_array(length)
	bundle.append_array(metadata)
	bundle.append_array(native_state)
	return bundle


func _restore_state_bundle(bundle: PackedByteArray) -> bool:
	var prefix := STATE_BUNDLE_MAGIC.to_utf8_buffer()
	if bundle.size() <= prefix.size() + 4 or bundle.slice(0, prefix.size()) != prefix:
		return false
	var length := int(bundle.decode_u32(prefix.size()))
	var data_start := prefix.size() + 4
	if length <= 0 or length > 4 * 1024 * 1024 or data_start + length >= bundle.size():
		return false
	var parsed: Variant = JSON.parse_string(bundle.slice(data_start, data_start + length).get_string_from_utf8())
	if not parsed is Dictionary or str(parsed.get("mode", "")) != mode:
		return false
	var saved_companion: Variant = parsed.get("companion", {})
	if not saved_companion is Dictionary:
		return false
	var validated: RefCounted = COMPANION_STATE_SCRIPT.new()
	if not validated.from_dict(saved_companion):
		return false
	var native_state := bundle.slice(data_start + length)
	if _sha256(native_state) != str(parsed.get("native_sha256", "")):
		return false
	if not core.load_state(native_state):
		return false
	companion.from_dict(saved_companion)
	return true


func _import_save(path: String) -> void:
	_close_workshop()
	_close_collection()
	if not ready_to_play:
		return
	var bytes := FileAccess.get_file_as_bytes(path)
	var expected: PackedByteArray = core.get_save_ram()
	if bytes.size() != 8192:
		show_notice("存档大小不匹配：需要 8192 字节，收到 %d 字节。" % bytes.size(), 6.0)
		return
	var blank_ff := bytes.count(255) == bytes.size()
	var blank_zero := bytes.count(0) == bytes.size()
	if blank_ff or blank_zero:
		show_notice("这是空白 GBA 存档，没有可继续的游戏进度。当前存档已保留。", 6.0)
		return
	var previous := expected
	var existing_path := _save_directory().path_join("game.sav")
	if previous.size() != 8192 and FileAccess.file_exists(existing_path):
		previous = FileAccess.get_file_as_bytes(existing_path)
	if previous.size() == 8192 and not _atomic_write(_save_directory().path_join("before-import.sav"), previous):
		return
	if not core.restore_save_ram(bytes):
		show_notice("无法导入该存档。")
		return
	if not _atomic_write(_save_directory().path_join("game.sav"), bytes):
		if previous.size() == 8192:
			core.restore_save_ram(previous)
		return
	_last_save = bytes
	companion.clear()
	_restore_companion_sidecar(bytes)
	core.reset()
	set_paused(false)
	show_notice("已导入存档，请在标题画面选择继续游戏。", 5.0)


func _on_mode_selected(index: int) -> void:
	if original_rom.is_empty():
		return
	# Save before changing the namespace; never write one mode's SRAM into the other.
	_save_ram()
	ready_to_play = false
	mode = "original" if index == 0 else "sc3"
	_update_mode_controls()
	_boot()


func _update_mode_controls() -> void:
	var merged := mode == "sc3"
	if is_instance_valid(_forge_menu_button):
		_forge_menu_button.disabled = not merged
	if is_instance_valid(_collection_menu_button):
		_collection_menu_button.disabled = not merged
	if is_instance_valid(_restore_menu_button):
		_restore_menu_button.disabled = not merged
		_restore_menu_button.visible = merged and FileAccess.file_exists(_workshop_state_path())


func show_notice(text: String, seconds: float = 3.0) -> void:
	_notice.text = text
	_notice.visible = true
	_notice.move_to_front()
	_notice_time = seconds
	_place_notice()


func _sha256(bytes: PackedByteArray) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	return hashing.finish().hex_encode()


func _fail(message: String) -> void:
	ready_to_play = false
	_error_label.text = message
	push_error(message)
	set_paused(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and ready_to_play:
		set_paused(true)
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_ram()
		if core != null:
			core.close()
		get_tree().quit()


func _exit_tree() -> void:
	_save_ram()
	_playback = null
	if _audio_player != null:
		_audio_player.stop()
		_audio_player.stream = null
	if core != null:
		core.close()
		core = null
