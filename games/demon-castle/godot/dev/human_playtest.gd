extends "res://scripts/core/main.gd"

const SCENE_FIXTURES := [
	{"room": "orig-50", "scene": 104, "text": "场景快照 · 忆之小屋 104 / 招募与商店"},
	{"room": "orig-50", "scene": 106, "text": "场景快照 · 忆之小屋 106 / 墓穴商店"},
	{"room": "library-seal", "scene": 31, "text": "阶段快照 · 水牢救援（预置战后旗标，不结算战斗）",
		"flags": {"original-event-36": true, "iceApostleDefeated": true}},
]
const QUICK_ROOMS := {
	"正门 · 免费回复": "gate-bailey", "一层 · 木门": "clock-gears",
	"藏书馆 · 任务": "gallery-portrait-hall", "水牢 · 救援": "library-seal",
	"忆之小屋 · 商店": "orig-50", "后庭墓地 · 十字架": "throne-hall",
	"炼金室 · 强化": "gallery-mirror-hall", "魔法试验室 · 合成": "orig-46",
}

var _capture_dir := ""
var _approved := false
var _normal_scripted := false
var _deferred_battle: Dictionary = {}
var _notes: Array[Dictionary] = []
var _banner: Label
var _selector: PanelContainer
var _search: LineEdit
var _list: ItemList
var _rows: Array[Dictionary] = []
var _restore_pause := false


func _ready() -> void:
	var expected := OS.get_environment("DEMON_CASTLE_PLAYTEST_USER_DIR").simplify_path().trim_suffix("/")
	var actual := OS.get_user_data_dir().simplify_path().trim_suffix("/")
	_capture_dir = OS.get_environment("DEMON_CASTLE_PLAYTEST_CAPTURE_DIR").simplify_path()
	if not OS.is_debug_build() or not expected.is_absolute_path() or not expected.get_file().begins_with("DCPlaytest-") \
			or actual != expected or not _capture_dir.is_absolute_path() \
			or not _capture_dir.get_file().begins_with("dc-human-captures."):
		push_error("Human playtest refused: user:// is not the launcher’s isolated profile.")
		get_tree().quit(2)
		return
	var verify := OS.get_environment("DEMON_CASTLE_PLAYTEST_VERIFY") == "1"
	if DisplayServer.get_name() == "headless" and not verify:
		push_error("Human playtest requires a graphical display.")
		get_tree().quit(2)
		return
	_approved = true
	_build_tools()
	GameState.new_game()
	GameState.enter_room("gate-bailey", Vector2i(10, 18), false, 2)
	_start_world()
	_note("launch")
	print("HUMAN_READY data=", actual)
	if verify:
		call_deferred("_verify")


func _verify() -> void:
	for step in range(60):
		await get_tree().create_timer(0.1).timeout
		if overlay_kind == "cutscene":
			_advance_cutscene()
		elif is_instance_valid(world) and world._can_accept_world_input():
			break
	_toggle_selector()
	_fill_rows("clock-gears")
	if _rows.is_empty() or not _selector.visible:
		push_error("HUMAN selector did not open or show results: %s / %d" % [_selector.visible, _rows.size()])
		print("HUMAN launch state=", overlay_kind, " pause=", world._paused, " moving=", world._moving, " transitioning=", world._transitioning, " message=", world._hud.is_message_open())
		get_tree().quit(3)
		return
	_jump(0)
	await get_tree().create_timer(2.0).timeout
	if GameState.current_room != "clock-gears" or not world.debug_suppress_wandering:
		push_error("HUMAN room jump did not take effect: %s" % GameState.current_room)
		get_tree().quit(3)
		return
	var original_gold := GameState.gold
	pending_scripted_battle = {"encounter": "verify-scripted"}
	_start_battle("verify-scripted")
	if not pending_scripted_battle.is_empty() or GameState.gold != original_gold or is_instance_valid(battle_scene):
		push_error("HUMAN scripted suppression changed battle state")
		get_tree().quit(3)
		return
	print("HUMAN_VERIFY PASS room=", GameState.current_room)
	get_tree().quit()


func _instantiate_world() -> void:
	super._instantiate_world()
	if is_instance_valid(world):
		world.debug_suppress_wandering = true
		world._spawn_roam_monsters()


func _on_boss_requested(event_data: Dictionary) -> void:
	if _normal_scripted:
		super._on_boss_requested(event_data)
	else:
		_deferred_battle = {"room": GameState.current_room, "boss_event": event_data.duplicate(true)}
		_blocked("scripted_battle", str(event_data.get("id", "")))



func _start_battle(encounter_id: String, options: Dictionary = {}) -> void:
	if _normal_scripted:
		super._start_battle(encounter_id, options)
		return
	_deferred_battle = {
		"room": GameState.current_room, "encounter": encounter_id, "options": options.duplicate(true),
		"script": pending_scripted_battle.duplicate(true),
	}
	pending_boss_event.clear()
	pending_scripted_battle.clear()
	_blocked("scripted_battle", encounter_id)


func _blocked(kind: String, id: String) -> void:
	_note(kind, id)
	_banner.text = "%s 已暂停，未结算。F9 启用普通流程。" % id
	if is_instance_valid(world):
		world.refresh_room()
		world.set_world_paused(false)


func _build_tools() -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 100
	add_child(overlay)
	_banner = Label.new()
	_banner.position = Vector2(20, 20)
	_banner.text = "开发试玩 · F7 选房 · F8 取证 · F9 启用剧情战"
	_banner.add_theme_color_override("font_shadow_color", Color.BLACK)
	_banner.add_theme_constant_override("shadow_offset_y", 2)
	overlay.add_child(_banner)
	_selector = PanelContainer.new()
	_selector.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_selector.offset_left = -265
	_selector.offset_right = 265
	_selector.offset_top = -235
	_selector.offset_bottom = 235
	overlay.add_child(_selector)
	var column := VBoxContainer.new()
	_selector.add_child(column)
	_search = LineEdit.new()
	_search.placeholder_text = "搜索房名、房间 ID、场景号，或选择检查点"
	_search.text_changed.connect(_fill_rows)
	column.add_child(_search)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_activated.connect(_jump)
	_search.text_submitted.connect(func(_query: String) -> void:
		if not _rows.is_empty():
			_jump(0)
	)
	column.add_child(_list)
	var open := Button.new()
	open.text = "进入所选房间（保留当前试玩进度）"
	open.pressed.connect(func() -> void:
		var selected := _list.get_selected_items()
		if not selected.is_empty():
			_jump(selected[0])
	)
	column.add_child(open)
	var close := Button.new()
	close.text = "返回游戏"
	close.pressed.connect(_toggle_selector)
	column.add_child(close)
	_selector.hide()


func _fill_rows(query: String) -> void:
	_rows.clear()
	_list.clear()
	var candidates: Array[Dictionary] = []
	for label in QUICK_ROOMS:
		candidates.append({"room": QUICK_ROOMS[label], "scene": -1, "text": "快速入口 · " + label})
	candidates.append_array(SCENE_FIXTURES)
	var keys := DataDB.rooms_walk.keys()
	keys.sort()
	for room_id in keys:
		var room := DataDB.room(room_id)
		for raw_scene in room.get("source_scenes", [room.get("primary_scene", -1)]):
			var scene := int(raw_scene)
			candidates.append({"room": room_id, "scene": scene,
				"text": "%s · %s · 场景 %d" % [DataDB.room_display_name(room_id), room_id, scene]})
	for entry in candidates:
		if query.strip_edges().is_empty() or str(entry["text"]).to_lower().contains(query.strip_edges().to_lower()):
			_rows.append(entry)
			_list.add_item(entry["text"])


func _toggle_selector() -> void:
	if not is_instance_valid(world) or is_instance_valid(battle_scene) or active_overlay != null:
		return
	if _selector.visible:
		_selector.hide()
		world.set_world_paused(_restore_pause)
	else:
		if not world._can_accept_world_input():
			return
		_restore_pause = world._paused
		world.set_world_paused(true)
		_fill_rows(_search.text)
		_selector.show()
		_search.grab_focus()


func _jump(index: int) -> void:
	if index < 0 or index >= _rows.size() or not _selector.visible or not is_instance_valid(world):
		return
	if world._moving or world._transitioning or world._shutter != null or world._overlay_open \
			or is_instance_valid(battle_scene) or active_overlay != null:
		return
	var entry := _rows[index]
	if DataDB.room(str(entry["room"])).is_empty():
		return
	_toggle_selector()
	_note("fixture" if entry.has("flags") else "jump", str(entry["text"]))
	for flag in entry.get("flags", {}):
		GameState.flags[flag] = entry["flags"][flag]
	world._transition_to_room(str(entry["room"]), Vector2i(-1, -1), "down", int(entry["scene"]))


func _input(event: InputEvent) -> void:
	if not _approved or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F7:
			get_viewport().set_input_as_handled()
			_toggle_selector()
		KEY_F8:
			get_viewport().set_input_as_handled()
			_capture()
		KEY_F9:
			get_viewport().set_input_as_handled()
			_normal_scripted = not _normal_scripted
			_banner.text = "剧情战：%s · F7 选房 · F8 取证" % ("正常运行" if _normal_scripted else "暂停且不结算")
			_note("scripted_enabled" if _normal_scripted else "scripted_blocked")
			if _normal_scripted and not _deferred_battle.is_empty() and not _selector.visible:
				var deferred := _deferred_battle
				_deferred_battle = {}
				if str(deferred["room"]) == GameState.current_room:
					if deferred.has("boss_event"):
						_on_boss_requested(deferred["boss_event"])
					else:
						pending_scripted_battle = deferred["script"]
						_start_battle(str(deferred["encounter"]), deferred["options"])
		KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_ENTER, KEY_SPACE, KEY_TAB:
			if not _selector.visible:
				_note("input", OS.get_keycode_string(event.keycode))


func _note(action: String, detail: String = "") -> void:
	_notes.append({"action": action, "detail": detail, "tick": Time.get_ticks_msec()})
	if _notes.size() > 24:
		_notes.pop_front()


func _capture() -> void:
	var stamp := "%d-%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_msec()]
	var name := _capture_dir.path_join("capture-" + stamp)
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty() or image.save_png(name + ".png") != OK:
		_banner.text = "截图失败：没有可用的图形画面。"
		return
	var handle := FileAccess.open(name + ".json", FileAccess.WRITE)
	if handle == null:
		_banner.text = "截图已保存，但无法写入上下文。"
		return
	handle.store_string(JSON.stringify({
		"room": GameState.current_room, "scene": DataDB.active_scene_for_room(GameState.current_room),
		"tile": [GameState.player_tile.x, GameState.player_tile.y],
		"build": OS.get_environment("DEMON_CASTLE_PLAYTEST_BUILD"),
		"scripted_enabled": _normal_scripted, "actions": _notes,
	}, "  ") + "\n")
	handle.close()
	_banner.text = "已保存取证截图和上下文：" + name.get_file()
	print("HUMAN_CAPTURE ", name)
