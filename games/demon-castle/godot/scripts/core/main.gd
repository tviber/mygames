extends Node

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const SaveSlots = preload("res://scripts/exploration/save_slots_overlay.gd")

const INK := UIStyle.TEXT
const WINE := UIStyle.BLOOD_SOFT
const GOLD := UIStyle.GOLD
const SKY := UIStyle.STEEL
const LEAF := UIStyle.SAGE

var ui_layer: CanvasLayer
var battle_layer: CanvasLayer
var world: Node
var battle_scene: Node
var active_overlay: Control
var _modal_overlay: Control
var _slots_ui: Control
var _slots_prior_pause := false
var overlay_kind := ""
var _modal_kind := ""
var _modal_confirm_callback: Callable
var cutscene_lines: Array = []
var cutscene_index := 0
var cutscene_effects: Array = []
var cutscene_flag := ""
var cutscene_done: Callable
var intro_index := 0
var pending_boss_event: Dictionary = {}
var pending_scripted_battle: Dictionary = {}
var cutscene_title := ""
var cutscene_subtitle := ""
var cutscene_stage_default: Dictionary = {}
var cutscene_next_battle: Dictionary = {}
var _cutscene_dracula_split := false
var _cutscene_split_tiles: Array = []
var _cutscene_stage_tile_size := 64
var _cutscene_stage_signature := ""
var _cutscene_stage_map: Sprite2D
var _cutscene_stage_actors: Node2D
var _cutscene_stage_world: Node2D
var _cutscene_stage_label: Label
var _cutscene_stage_panel: PanelContainer
var _cutscene_portrait: TextureRect
var _cutscene_speaker_badge: PanelContainer
var _cutscene_box_rect: Rect2 = Rect2()
var _cutscene_actor_holders: Dictionary = {}
var _cutscene_actor_room := ""
var _last_cutscene_portrait_id := ""
var ending_index := 0


func _ready() -> void:
	set_process_unhandled_input(true)
	_show_title()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_back_request()


func _handle_back_request() -> void:
	if _modal_overlay != null:
		_close_modal()
		return
	if is_instance_valid(_slots_ui):
		_slots_ui.handle_back()
		return
	if active_overlay != null:
		return
	if battle_scene != null:
		return
	if world != null and is_instance_valid(world) and world.has_method("handle_back_request"):
		world.handle_back_request()


func _quit_game() -> void:
	get_tree().quit()


func _show_title() -> void:
	_clear_world()
	_clear_overlay()
	overlay_kind = "title"
	AudioManager.play_theme("title")
	var base := _new_screen()
	var compact := UILayout.is_compact(self)
	var design := base.size
	var background := TextureRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists("res://assets/ui/key-art.png"):
		background.texture = load("res://assets/ui/key-art.png")
	else:
		background.modulate = Color(0.18, 0.14, 0.22, 1.0)
	base.add_child(background)
	var wash := ColorRect.new()
	wash.color = Color(0.025, 0.018, 0.04, 0.46)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.add_child(wash)
	var vignette := TextureRect.new()
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([
		Color(0.03, 0.02, 0.05, 0.72),
		Color(0.03, 0.02, 0.05, 0.0),
	])
	gradient.offsets = PackedFloat32Array([0.0, 0.72])
	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.width = 512
	gradient_texture.height = 512
	gradient_texture.fill = GradientTexture2D.FILL_LINEAR
	gradient_texture.fill_from = Vector2(0.0, 0.5)
	gradient_texture.fill_to = Vector2(1.0, 0.5)
	vignette.texture = gradient_texture
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.add_child(vignette)

	var panel := PanelContainer.new()
	panel.name = "TitleCard"
	if compact:
		panel.position = Vector2(10.0, 8.0)
		panel.size = Vector2(minf(422.0, design.x - 20.0), design.y - 16.0)
	else:
		panel.position = Vector2(64.0, 44.0)
		panel.size = Vector2(560.0, 610.0)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		Color(UIStyle.GLASS_ELEVATED, 0.84),
		true
	))
	base.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22 if compact else 36)
	margin.add_theme_constant_override("margin_right", 22 if compact else 36)
	margin.add_theme_constant_override("margin_top", 14 if compact else 44)
	margin.add_theme_constant_override("margin_bottom", 10 if compact else 28)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4 if compact else 10)
	margin.add_child(column)

	var title := UIStyle.make_heading("恶魔城", 38 if compact else 72, UIStyle.TEXT)
	title.add_theme_constant_override("outline_size", 0)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 4)
	column.add_child(title)
	column.add_child(UIStyle.make_heading("血之召唤", 22 if compact else 38, UIStyle.BLOOD_SOFT))
	column.add_child(UIStyle.make_body_label(
		"公元1779年，恶魔城复活。",
		17 if compact else 20,
		UIStyle.TEXT_MUTED
	))
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 4 if compact else 26)
	column.add_child(spacer)

	var has_save := GameState.any_slot_saved()
	var continue_button := _make_button("继续游戏", Callable(self, "_continue_game"), 20)
	continue_button.custom_minimum_size = Vector2(0, 44 if compact else 52)
	continue_button.disabled = not has_save
	UIStyle.apply_button_icon(continue_button, "rotate-ccw", 20)
	continue_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if not has_save:
		continue_button.text = "继续游戏"
	var new_button := _make_button("开始游戏", Callable(self, "_request_new_game"), 20)
	new_button.custom_minimum_size = Vector2(0, 44 if compact else 52)
	UIStyle.apply_button_icon(new_button, "play", 20)
	new_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var guide_button := _make_button("操作说明", Callable(self, "_show_guide"), 18)
	guide_button.custom_minimum_size = Vector2(0, 44)
	UIStyle.apply_button_icon(guide_button, "book-open", 20)
	guide_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var quit_button := _make_button("退出游戏", Callable(self, "_quit_game"), 18)
	quit_button.custom_minimum_size = Vector2(0, 44)
	UIStyle.apply_button_icon(quit_button, "close", 20)
	quit_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var slots_button := _make_button("换档", Callable(self, "_open_slots"), 18)
	slots_button.custom_minimum_size = Vector2(0, 44)
	slots_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UIStyle.apply_button_icon(slots_button, "save", 18)
	column.add_child(new_button)
	column.add_child(continue_button)
	column.add_child(slots_button)
	column.add_child(guide_button)
	column.add_child(quit_button)

	var note_spacer := Control.new()
	note_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(note_spacer)
	var note := _label(
		"原作版权归原权利人所有 · 非商业同人作品",
		10 if compact else 12,
		Color(UIStyle.TEXT_DIM, 0.86)
	)
	note.add_theme_font_size_override("font_size", 15)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	if has_save:
		continue_button.grab_focus()
	else:
		new_button.grab_focus()
	_fade_in(base)


func _request_new_game() -> void:
	if not GameState.has_save():
		_begin_new_game()
		return
	_show_confirm(
		"覆盖现有旅途？",
		"开始新的血契会覆盖当前自动存档。\n已有的队伍、装备与探索进度将不会保留。",
		"开始新旅途",
		Callable(self, "_begin_new_game")
	)


func _begin_new_game() -> void:
	GameState.new_game()
	intro_index = 0
	_show_intro_slide()


func _continue_game() -> void:
	if GameState.load_game():
		_start_world()
		return
	if GameState.any_slot_saved():
		_open_slots()
		return
	_show_toast("没有找到可继续的旅途记录。")


func _open_slots() -> void:
	var from_world := is_instance_valid(world)
	_slots_prior_pause = from_world and bool(world.get("_paused"))
	_clear_overlay()
	var canvas := _new_screen()
	overlay_kind = "save_slots"
	var slots := SaveSlots.new()
	_slots_ui = slots
	slots.in_world = from_world
	slots.closed.connect(_close_slots)
	slots.slot_loaded.connect(_start_world)
	slots.active_slot_deleted.connect(_show_title)
	slots.new_game_requested.connect(func(slot: int) -> void:
		if GameState.select_new_game_slot(slot):
			_begin_new_game()
	)
	slots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(slots)


func _close_slots() -> void:
	_clear_overlay()
	if is_instance_valid(world):
		world.set_world_paused(_slots_prior_pause)
	else:
		_show_title()


func _show_intro_slide() -> void:
	_clear_overlay()
	overlay_kind = "intro"
	AudioManager.play_theme("intro")
	var slides: Array = DataDB.story.get("introSlides", [])
	if intro_index >= slides.size():
		_start_world()
		return
	var slide: Dictionary = slides[intro_index]
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size
	var background := TextureRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var art_path := "res://assets/ui/key-art.png"
	if intro_index == 2:
		art_path = DataDB.battle_background("gate")
	if ResourceLoader.exists(art_path):
		background.texture = load(art_path)
	else:
		background.modulate = Color(0.12, 0.09, 0.14, 1.0)
	screen.add_child(background)
	var wash := ColorRect.new()
	wash.color = Color(0.03, 0.02, 0.05, 0.52)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(wash)
	var panel := PanelContainer.new()
	panel.name = "IntroCard"
	if compact:
		var panel_height := minf(218.0, design.y * 0.56)
		panel.position = Vector2(12.0, design.y - panel_height - 12.0)
		panel.size = Vector2(design.x - 24.0, panel_height)
	else:
		panel.position = Vector2(82.0, 386.0)
		panel.size = Vector2(780.0, 256.0)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20 if compact else 34)
	margin.add_theme_constant_override("margin_right", 20 if compact else 34)
	margin.add_theme_constant_override("margin_top", 14 if compact else 22)
	margin.add_theme_constant_override("margin_bottom", 12 if compact else 22)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5 if compact else 8)
	margin.add_child(column)
	column.add_child(_label(str(slide.get("kicker", "")), 14 if compact else 16, GOLD))
	column.add_child(_label(str(slide.get("title", "")), 30 if compact else 42, WINE))
	var text := _label(str(slide.get("text", "")), 16 if compact else 21, INK)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(text)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	column.add_child(footer)
	var spacer_intro := Control.new()
	spacer_intro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer_intro)
	if intro_index < slides.size() - 1:
		var skip_button := _make_button("跳过", Callable(self, "_skip_intro"), 17)
		skip_button.custom_minimum_size = Vector2(96, 44)
		skip_button.focus_mode = Control.FOCUS_NONE
		footer.add_child(skip_button)
	var next_text := "进入恶魔城" if intro_index >= slides.size() - 1 else "继续"
	var next_button := _make_button(next_text, Callable(self, "_next_intro_slide"), 18)
	next_button.custom_minimum_size = Vector2(150, 44)
	next_button.focus_mode = Control.FOCUS_NONE
	footer.add_child(next_button)
	var counter := _label("%d / %d" % [intro_index + 1, slides.size()], 16 if compact else 17, UIStyle.TEXT_MUTED)
	if compact:
		var counter_panel := PanelContainer.new()
		counter_panel.position = Vector2(design.x - 106.0, 16.0)
		counter_panel.size = Vector2(92.0, 36.0)
		var counter_style := StyleBoxFlat.new()
		counter_style.bg_color = UIStyle.BG
		counter_style.set_border_width_all(0)
		counter_style.set_corner_radius_all(14)
		counter_panel.add_theme_stylebox_override("panel", counter_style)
		counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		counter.add_theme_color_override("font_color", UIStyle.TEXT)
		counter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		counter_panel.add_child(counter)
		screen.add_child(counter_panel)
	else:
		counter.position = Vector2(886.0, 620.0)
		counter.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		screen.add_child(counter)
	screen.gui_input.connect(_on_intro_gui_input)
	_fade_in(screen)


func _on_intro_gui_input(event: InputEvent) -> void:
	var advance := false
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		advance = mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT
	elif event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		advance = touch_event.pressed and touch_event.index == 0
	if advance:
		var overlay := active_overlay
		if overlay != null:
			overlay.accept_event()
		_next_intro_slide()


func _skip_intro() -> void:
	_start_world()


func _next_intro_slide() -> void:
	intro_index += 1
	_show_intro_slide()


func _start_world() -> void:
	_clear_overlay()
	_clear_world()
	if ui_layer == null:
		ui_layer = CanvasLayer.new()
		ui_layer.layer = 50
		add_child(ui_layer)
	_instantiate_world()


func _instantiate_world() -> void:
	if not ResourceLoader.exists("res://scenes/exploration.tscn"):
		_show_missing_scene("探索场景尚未就绪")
		return
	for node in get_tree().get_nodes_in_group("exploration_world"):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()
	var packed: PackedScene = load("res://scenes/exploration.tscn")
	world = packed.instantiate()
	world.add_to_group("exploration_world")
	add_child(world)
	if world.has_signal("encounter_requested"):
		world.connect("encounter_requested", Callable(self, "_on_encounter_requested"))
	if world.has_signal("boss_requested"):
		world.connect("boss_requested", Callable(self, "_on_boss_requested"))
	if world.has_signal("room_entered"):
		world.connect("room_entered", Callable(self, "_on_room_entered"))
	if world.has_signal("cutscene_requested"):
		world.connect("cutscene_requested", Callable(self, "_on_cutscene_requested"))
	if world.has_signal("title_requested"):
		world.connect("title_requested", Callable(self, "_on_title_requested"))
	if world.has_signal("slots_requested"):
		world.connect("slots_requested", Callable(self, "_open_slots"))
	if world.has_method("setup"):
		world.setup(GameState.current_room, GameState.player_tile, GameState.player_direction)


func _on_title_requested() -> void:
	# Save first so the title screen's "Continue" resumes at the current room,
	# then tear the world down and show the title.
	GameState.save_game()
	_show_title()


func _reload_world() -> void:
	if world != null and is_instance_valid(world) and world.has_method("refresh_room"):
		world.refresh_room()
		if world.has_method("set_world_paused"):
			world.set_world_paused(false)
		var room: Dictionary = DataDB.room(GameState.current_room)
		AudioManager.play_room(room)
		return
	if world != null:
		world.queue_free()
		world = null
	await get_tree().process_frame
	_instantiate_world()


func _clear_world() -> void:
	if world != null and is_instance_valid(world):
		world.queue_free()
	world = null
	for node in get_tree().get_nodes_in_group("exploration_world"):
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()


func _on_room_entered(room_data: Dictionary) -> void:
	# 单一存档职责：换房自动存档统一由探索层 exploration._announce_room_entry
	# 内的 _gameState_autosave_if_needed 负责，这里只做章节同步/音频/横幅，
	# 不再重复 save_game()，保证每次换房只写一次盘。
	var room_id := str(room_data.get("id", GameState.current_room))
	var room: Dictionary = DataDB.room(room_id)
	GameState.sync_chapter_to_progress()
	GameState.state_changed.emit()
	AudioManager.play_room(room)


func _on_encounter_requested(encounter_id: String) -> void:
	if not DataDB.encounters.has(encounter_id):
		_reload_world()
		return
	_start_battle(encounter_id, {"boss": false})


func _on_boss_requested(event_data: Dictionary) -> void:
	if event_data.is_empty():
		_reload_world()
		return
	var flag := str(event_data.get("flag", ""))
	if not flag.is_empty() and GameState.flags.get(flag, false):
		_reload_world()
		return
	pending_boss_event = event_data.duplicate(true)
	var pre_id := str(event_data.get("pre", ""))
	if not pre_id.is_empty() and DataDB.story.get("cutscenes", {}).has(pre_id):
		_play_cutscene(pre_id, Callable(self, "_start_pending_boss_battle"))
	else:
		_start_pending_boss_battle()


func _start_pending_boss_battle() -> void:
	var encounter_id := _resolve_boss_encounter(pending_boss_event)
	if encounter_id.is_empty() or not DataDB.encounters.has(encounter_id):
		pending_boss_event = {}
		_reload_world()
		return
	_start_battle(encounter_id, {"boss": true, "event": pending_boss_event})


func _resolve_boss_encounter(event_data: Dictionary) -> String:
	# GDScript's `or` always returns a bool, so `x.get("key", []) or []` makes
	# the loop iterate over `false`.  Keep the value as a Variant and type-check
	# it explicitly before iterating.
	var variants_value: Variant = event_data.get("encounter_variants", [])
	if variants_value is Array:
		for raw_variant in variants_value:
			if not (raw_variant is Dictionary):
				continue
			var variant: Dictionary = raw_variant
			var requirement_value: Variant = variant.get("requires", {})
			var requirement: Dictionary = requirement_value if requirement_value is Dictionary else {}
			if bool(GameState.meets_requirement(requirement).get("ok", false)):
				return str(variant.get("encounter", ""))
	return str(event_data.get("encounter", ""))


func _start_battle(encounter_id: String, options: Dictionary = {}) -> void:
	if battle_scene != null and is_instance_valid(battle_scene):
		return
	AudioManager.play_sfx("encounter")
	AudioManager.play_theme("boss" if bool(options.get("boss", false)) else "battle")
	if not ResourceLoader.exists("res://scenes/battle.tscn"):
		_show_missing_scene("战斗场景尚未就绪")
		_reload_world()
		return
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(true)
	var packed: PackedScene = load("res://scenes/battle.tscn")
	battle_scene = packed.instantiate()
	if battle_layer == null:
		battle_layer = CanvasLayer.new()
		battle_layer.layer = 60
		add_child(battle_layer)
	battle_layer.add_child(battle_scene)
	if battle_scene.has_signal("battle_finished"):
		battle_scene.connect("battle_finished", Callable(self, "_on_battle_finished"))
	if battle_scene.has_method("setup"):
		battle_scene.setup(encounter_id, options)


func _on_battle_finished(result: Dictionary) -> void:
	var victory := bool(result.get("victory", false))
	var defeat := bool(result.get("defeat", false))
	var fled := bool(result.get("fled", false))
	if battle_scene != null:
		battle_scene.queue_free()
		battle_scene = null
	if not pending_scripted_battle.is_empty():
		var after_id := str(pending_scripted_battle.get("after_cutscene", ""))
		pending_scripted_battle = {}
		if not after_id.is_empty() and DataDB.story.get("cutscenes", {}).has(after_id):
			_play_cutscene(after_id, Callable(self, "_reload_world"))
		else:
			_reload_world()
		return
	if defeat:
		pending_boss_event = {}
		AudioManager.play_sfx("defeat")
		_show_game_over()
		return
	if victory and not pending_boss_event.is_empty():
		var event := pending_boss_event.duplicate(true)
		pending_boss_event = {}
		var flag := str(event.get("flag", ""))
		if not flag.is_empty():
			GameState.flags[flag] = true
		var reward: Dictionary = event.get("reward", {})
		if not reward.is_empty():
			GameState.apply_loot(reward)
		var original_result: Dictionary = MissionDirector.resolve_victory(GameState.current_room, event)
		GameState.save_game()
		var post_id := str(event.get("post", ""))
		if not post_id.is_empty() and DataDB.story.get("cutscenes", {}).has(post_id):
			_play_cutscene(post_id, Callable(self, "_after_boss_cutscene").bind(str(event.get("id", "")), original_result))
		else:
			_after_boss_cutscene(str(event.get("id", "")), original_result)
		return
	pending_boss_event = {}
	if fled:
		_show_toast("成功脱离战斗。")
	GameState.save_game()
	_reload_world()


func _after_boss_cutscene(_event_id: String, original_result: Dictionary = {}) -> void:
	GameState.save_game()
	if GameState.flags.get("draculaDefeated", false):
		_show_ending()
	elif is_instance_valid(world) and original_result.get("ok", false) and original_result.has("destination_room"):
		world.set_world_paused(false)
		world._teleport_original_service(original_result)
	else:
		_reload_world()


func _show_game_over() -> void:
	_clear_overlay()
	overlay_kind = "game_over"
	AudioManager.play_theme("sorrow")
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size
	screen.add_child(UIStyle.make_scrim(0.62))
	var panel := PanelContainer.new()
	if compact:
		panel.position = Vector2(16.0, 14.0)
		panel.size = Vector2(design.x - 32.0, design.y - 28.0)
	else:
		panel.position = Vector2((design.x - 640.0) * 0.5, (design.y - 350.0) * 0.5)
		panel.size = Vector2(640.0, 350.0)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(26))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24 if compact else 40)
	margin.add_theme_constant_override("margin_right", 24 if compact else 40)
	margin.add_theme_constant_override("margin_top", 18 if compact else 30)
	margin.add_theme_constant_override("margin_bottom", 18 if compact else 30)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8 if compact else 12)
	margin.add_child(column)
	column.add_child(_label("旅途尚未结束", 44, WINE))
	var text := _label(
		"伙伴们在祈祷的烛光中重新站起。\n"
		+ "没有存档会消失，也不会失去任何同伴。\n"
		+ "回到最近的祈祷点，再试一次吧。",
		20,
		INK
	)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(text)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 14)
	column.add_child(buttons)
	var retry := _make_button("回到祈祷点", Callable(self, "_retry_from_sanctuary"), 20)
	retry.custom_minimum_size = Vector2(210, 44 if compact else 52)
	UIStyle.apply_button_icon(retry, "rotate-ccw", 18)
	buttons.add_child(retry)
	var title_button := _make_button("回到标题", Callable(self, "_return_to_title"), 18)
	title_button.custom_minimum_size = Vector2(160, 44 if compact else 52)
	UIStyle.apply_button_icon(title_button, "back", 18)
	buttons.add_child(title_button)
	_fade_in(screen)


func _retry_from_sanctuary() -> void:
	_clear_overlay()
	GameState.rest_party()
	GameState.enter_room(GameState.last_sanctuary, Vector2i(-1, -1))
	GameState.save_game()
	_reload_world()


func _on_cutscene_requested(cutscene_id: String) -> void:
	if cutscene_id.is_empty():
		return
	_play_cutscene(cutscene_id, Callable(self, "_resume_world"))


func _play_cutscene(cutscene_id: String, on_done: Callable = Callable()) -> void:
	var cutscenes: Dictionary = DataDB.story.get("cutscenes", {})
	if not cutscenes.has(cutscene_id):
		if on_done.is_valid():
			on_done.call()
		return
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(true)
	var scene: Dictionary = cutscenes[cutscene_id]
	cutscene_lines = scene.get("lines", [])
	cutscene_index = 0
	cutscene_effects = scene.get("effects", [])
	cutscene_flag = str(scene.get("flag", ""))
	cutscene_title = str(scene.get("title", ""))
	cutscene_subtitle = str(scene.get("subtitle", ""))
	cutscene_stage_default = scene.get("stage", {}).duplicate(true) if scene.get("stage") is Dictionary else {}
	cutscene_next_battle = scene.get("next_battle", {}) if scene.get("next_battle") is Dictionary else {}
	_cutscene_dracula_split = false
	_cutscene_split_tiles = []
	_cutscene_stage_signature = ""
	_cutscene_actor_holders.clear()
	_cutscene_actor_room = ""
	cutscene_done = on_done
	GameState.event_seen[cutscene_id] = true
	_build_cutscene_overlay(scene)
	_render_cutscene_line()


func _build_cutscene_overlay(scene: Dictionary) -> void:
	_clear_overlay()
	overlay_kind = "cutscene"
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size

	var backdrop_fill := ColorRect.new()
	backdrop_fill.color = Color(0.04, 0.03, 0.06, 1.0)
	backdrop_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(backdrop_fill)

	var stage_clip := Control.new()
	stage_clip.name = "CutsceneStageClip"
	stage_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage_clip.clip_contents = true
	stage_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(stage_clip)

	_cutscene_stage_world = Node2D.new()
	_cutscene_stage_world.name = "CutsceneWorld"
	stage_clip.add_child(_cutscene_stage_world)

	_cutscene_stage_map = Sprite2D.new()
	_cutscene_stage_map.name = "StageMap"
	_cutscene_stage_map.centered = false
	_cutscene_stage_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_cutscene_stage_world.add_child(_cutscene_stage_map)

	_cutscene_stage_actors = Node2D.new()
	_cutscene_stage_actors.name = "StageActors"
	_cutscene_stage_actors.z_index = 4
	_cutscene_stage_world.add_child(_cutscene_stage_actors)

	var bottom_grad := Gradient.new()
	bottom_grad.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	bottom_grad.colors = PackedColorArray([
		Color(0.03, 0.02, 0.05, 0.0),
		Color(0.03, 0.02, 0.05, 0.14),
		Color(0.03, 0.02, 0.05, 0.72),
	])
	var bottom_tex := GradientTexture2D.new()
	bottom_tex.gradient = bottom_grad
	bottom_tex.width = 64
	bottom_tex.height = 256
	bottom_tex.fill = GradientTexture2D.FILL_LINEAR
	bottom_tex.fill_from = Vector2(0.5, 0.0)
	bottom_tex.fill_to = Vector2(0.5, 1.0)
	var vignette := TextureRect.new()
	vignette.texture = bottom_tex
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(vignette)

	_cutscene_stage_panel = PanelContainer.new()
	_cutscene_stage_panel.name = "StageLabelPanel"
	_cutscene_stage_panel.position = Vector2(12.0 if compact else 18.0, 12.0 if compact else 16.0)
	_cutscene_stage_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color(0.06, 0.05, 0.09, 0.80)
	badge_style.border_color = Color(UIStyle.GOLD, 0.38)
	badge_style.border_width_left = 3
	badge_style.border_width_top = 1
	badge_style.border_width_right = 1
	badge_style.border_width_bottom = 1
	badge_style.corner_radius_top_left = 4
	badge_style.corner_radius_bottom_left = 4
	badge_style.corner_radius_top_right = 12
	badge_style.corner_radius_bottom_right = 12
	badge_style.content_margin_left = 10.0
	badge_style.content_margin_top = 5.0
	badge_style.content_margin_right = 14.0
	badge_style.content_margin_bottom = 5.0
	_cutscene_stage_panel.add_theme_stylebox_override("panel", badge_style)
	screen.add_child(_cutscene_stage_panel)
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", 7)
	_cutscene_stage_panel.add_child(badge_row)
	badge_row.add_child(UIStyle.make_icon("sparkles", 14, UIStyle.GOLD))
	_cutscene_stage_label = UIStyle.make_heading(str(scene.get("title", "剧情")), 16 if compact else 17, UIStyle.TEXT)
	badge_row.add_child(_cutscene_stage_label)

	var box_pos: Vector2
	var box_size: Vector2
	if compact:
		var box_height := minf(164.0, design.y - 24.0)
		box_pos = Vector2(12.0, design.y - box_height - 10.0)
		box_size = Vector2(design.x - 24.0, box_height)
	else:
		box_pos = Vector2((design.x - 1120.0) * 0.5, design.y - 202.0)
		box_size = Vector2(1120.0, 188.0)
	_cutscene_box_rect = Rect2(box_pos, box_size)
	_last_cutscene_portrait_id = ""

	# Floating character bust portrait directly above the dialogue box (no enclosing black frame)
	var portrait_dim := 184.0 if compact else 286.0
	_cutscene_portrait = TextureRect.new()
	_cutscene_portrait.name = "Portrait"
	_cutscene_portrait.size = Vector2(portrait_dim, portrait_dim)
	_cutscene_portrait.position = Vector2(box_pos.x + (14.0 if compact else 28.0), box_pos.y - portrait_dim + (14.0 if compact else 22.0))
	_cutscene_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cutscene_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_cutscene_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cutscene_portrait.visible = false
	screen.add_child(_cutscene_portrait)

	var box := PanelContainer.new()
	box.name = "StoryCard"
	box.position = box_pos
	box.size = box_size
	var box_style := UIStyle.glass_panel_style(
		18,
		Color(UIStyle.GLASS_ELEVATED, 0.92),
		true
	)
	box_style.content_margin_left = 18.0 if compact else 28.0
	box_style.content_margin_right = 18.0 if compact else 28.0
	box_style.content_margin_top = 16.0 if compact else 22.0
	box_style.content_margin_bottom = 10.0 if compact else 14.0
	box.add_theme_stylebox_override("panel", box_style)
	screen.add_child(box)

	var text_column := VBoxContainer.new()
	text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_column.add_theme_constant_override("separation", 4 if compact else 6)
	box.add_child(text_column)
	var body_scroll := ScrollContainer.new()
	body_scroll.name = "BodyScroll"
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.custom_minimum_size = Vector2(0.0, 68.0)
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(body_scroll)
	UIStyle.enable_touch_scroll(body_scroll)
	text_column.add_child(body_scroll)
	var body := RichTextLabel.new()
	body.name = "Body"
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", 19 if compact else 21)
	body.add_theme_font_size_override("bold_font_size", 19 if compact else 21)
	body.add_theme_constant_override("line_separation", 3 if compact else 4)
	body.add_theme_color_override("default_color", INK)
	body_scroll.add_child(body)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	text_column.add_child(footer)
	var hint := _label(
		"",
		15,
		UIStyle.TEXT_MUTED
	)
	hint.name = "Hint"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer.add_child(hint)
	var skip := _make_button("跳过", Callable(self, "_finish_cutscene").bind(true), 16)
	skip.name = "SkipButton"
	skip.custom_minimum_size = Vector2(84, 36)
	skip.focus_mode = Control.FOCUS_NONE
	footer.add_child(skip)
	var next := _make_button("继续", Callable(self, "_advance_cutscene"), 17)
	next.name = "NextButton"
	next.custom_minimum_size = Vector2(104, 36)
	next.focus_mode = Control.FOCUS_NONE
	footer.add_child(next)

	# Floating speaker nameplate anchored along the top edge of StoryCard
	_cutscene_speaker_badge = PanelContainer.new()
	_cutscene_speaker_badge.name = "SpeakerBadge"
	_cutscene_speaker_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nameplate_style := StyleBoxFlat.new()
	nameplate_style.bg_color = Color(0.08, 0.06, 0.12, 0.96)
	nameplate_style.border_color = Color(UIStyle.GOLD, 0.65)
	nameplate_style.set_border_width_all(1)
	nameplate_style.border_width_left = 3
	nameplate_style.set_corner_radius_all(10)
	nameplate_style.anti_aliasing = true
	nameplate_style.content_margin_left = 14.0 if compact else 18.0
	nameplate_style.content_margin_right = 14.0 if compact else 18.0
	nameplate_style.content_margin_top = 4.0 if compact else 5.0
	nameplate_style.content_margin_bottom = 4.0 if compact else 5.0
	_cutscene_speaker_badge.add_theme_stylebox_override("panel", nameplate_style)
	screen.add_child(_cutscene_speaker_badge)
	var speaker := _label("", 19 if compact else 21, GOLD)
	speaker.name = "Speaker"
	_cutscene_speaker_badge.add_child(speaker)

	screen.gui_input.connect(_on_cutscene_gui_input)
	_fade_in(screen)


func _render_cutscene_line() -> void:
	if active_overlay == null:
		return
	if cutscene_index >= cutscene_lines.size():
		_finish_cutscene(false)
		return
	var line: Dictionary = cutscene_lines[int(cutscene_index)]
	_render_cutscene_stage(line)
	if str(line.get("fx", "")) == "dracula_split":
		_play_dracula_split_fx(line)
	# ---- Text-less "beat" line: pure stage motion, auto-advances ----
	# No narration box is shown; the stage (walk tween above) speaks for itself.
	var is_beat := bool(line.get("beat", false)) or (
		str(line.get("text", "")).strip_edges().is_empty()
		and str(line.get("speaker", "")).is_empty()
		and line.has("stage")
	)
	var story_card := active_overlay.find_child("StoryCard", true, false) as PanelContainer
	if story_card != null:
		story_card.visible = not is_beat
	if is_beat:
		if _cutscene_portrait != null:
			_cutscene_portrait.visible = false
		if _cutscene_speaker_badge != null:
			_cutscene_speaker_badge.visible = false
		var beat_time := float(line.get("beat", 0.6))
		var my_index := cutscene_index
		await get_tree().create_timer(maxf(0.15, beat_time)).timeout
		if active_overlay != null and overlay_kind == "cutscene" and cutscene_index == my_index:
			_advance_cutscene()
		return
	var compact := UILayout.is_compact(self)
	var speaker_label := active_overlay.find_child("Speaker", true, false) as Label
	var body := active_overlay.find_child("Body", true, false) as RichTextLabel
	var hint_label := active_overlay.find_child("Hint", true, false) as Label
	var skip_button := active_overlay.find_child("SkipButton", true, false) as Button
	var next_button := active_overlay.find_child("NextButton", true, false) as Button
	var speaker_text := str(line.get("speaker", ""))
	if speaker_label != null:
		speaker_label.text = speaker_text
	if body != null:
		body.text = str(line.get("text", ""))
	var body_scroll := active_overlay.find_child("BodyScroll", true, false) as ScrollContainer
	if body_scroll != null:
		body_scroll.scroll_vertical = 0
	var portrait_id := _speaker_actor_id(line)
	var portrait_tex := _portrait_for(line)
	var is_right_side := not portrait_id.is_empty() and not (portrait_id in ["kong", "helen", "william", "simpe", "barbara", "asura"])
	if _cutscene_portrait != null:
		_cutscene_portrait.texture = portrait_tex
		_cutscene_portrait.visible = portrait_tex != null
		if portrait_tex != null:
			var p_size := _cutscene_portrait.size
			var inset_x := 14.0 if compact else 28.0
			var target_x := (_cutscene_box_rect.position.x + _cutscene_box_rect.size.x - p_size.x - inset_x) if is_right_side else (_cutscene_box_rect.position.x + inset_x)
			var target_y := _cutscene_box_rect.position.y - p_size.y + (14.0 if compact else 22.0)
			if portrait_id != _last_cutscene_portrait_id:
				var slide_dx := 18.0 if is_right_side else -18.0
				_cutscene_portrait.position = Vector2(target_x + slide_dx, target_y)
				_cutscene_portrait.modulate = Color(1, 1, 1, 0.0)
				var tw := create_tween().set_parallel(true)
				tw.tween_property(_cutscene_portrait, "position:x", target_x, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				tw.tween_property(_cutscene_portrait, "modulate:a", 1.0, 0.18)
			else:
				_cutscene_portrait.position = Vector2(target_x, target_y)
				_cutscene_portrait.modulate = Color(1, 1, 1, 1.0)
	_last_cutscene_portrait_id = portrait_id if portrait_tex != null else ""
	if _cutscene_speaker_badge != null:
		_cutscene_speaker_badge.visible = not speaker_text.is_empty()
		if _cutscene_speaker_badge.visible:
			_cutscene_speaker_badge.reset_size()
			var badge_size := _cutscene_speaker_badge.get_combined_minimum_size()
			var badge_y := _cutscene_box_rect.position.y - badge_size.y * 0.58
			var badge_x := (_cutscene_box_rect.position.x + _cutscene_box_rect.size.x - badge_size.x - 24.0) if (is_right_side and portrait_tex != null) else (_cutscene_box_rect.position.x + 24.0)
			_cutscene_speaker_badge.position = Vector2(badge_x, badge_y)
			if speaker_label != null:
				speaker_label.add_theme_color_override("font_color", WINE if is_right_side else GOLD)
	var is_last := cutscene_index >= cutscene_lines.size() - 1
	if hint_label != null:
		hint_label.text = "%d / %d" % [
			cutscene_index + 1,
			maxi(cutscene_lines.size(), 1),
		]
	if skip_button != null:
		skip_button.visible = not is_last
	if next_button != null:
		next_button.text = "迎战" if (is_last and not cutscene_next_battle.is_empty()) else ("结束" if is_last else "继续")


func _render_cutscene_stage(line: Dictionary) -> void:
	if _cutscene_stage_world == null or _cutscene_stage_map == null or _cutscene_stage_actors == null:
		return
	var stage_val: Variant = line.get("stage", cutscene_stage_default)
	var stage: Dictionary = stage_val if (stage_val is Dictionary and not (stage_val as Dictionary).is_empty()) else cutscene_stage_default
	var room_id := str(stage.get("room", GameState.current_room))
	var room_data: Dictionary = DataDB.room(room_id)
	if room_data.is_empty():
		room_id = "gate-bailey"
		room_data = DataDB.room(room_id)
	var stage_label := str(stage.get("label", DataDB.room_display_name(str(room_data.get("id", GameState.current_room)))))
	if _cutscene_stage_label != null:
		_cutscene_stage_label.text = stage_label
		if _cutscene_stage_panel != null:
			_cutscene_stage_panel.reset_size()
	var bg_path := str(room_data.get("background", ""))
	if not bg_path.is_empty() and ResourceLoader.exists(bg_path):
		_cutscene_stage_map.texture = load(bg_path)
	var tile_size := maxi(int(room_data.get("tile_size", 64)), 1)
	var map_w := float(maxi(int(room_data.get("width", 1)), 1) * tile_size)
	var map_h := float(maxi(int(room_data.get("height", 1)), 1) * tile_size)
	var design := UILayout.design_size(self)
	var focus_arr: Variant = stage.get("focus", room_data.get("spawn_tile", [10, 10]))
	var fx := 10.0
	var fy := 10.0
	if focus_arr is Array and (focus_arr as Array).size() >= 2:
		fx = float((focus_arr as Array)[0])
		fy = float((focus_arr as Array)[1])
	var focus_px := Vector2((fx + 0.5) * float(tile_size), (fy + 0.5) * float(tile_size))
	var zoom := maxf(design.x / maxf(map_w, 1.0), design.y / maxf(map_h, 1.0))
	zoom = clampf(maxf(zoom, 1.08), 1.08, 1.45)
	_cutscene_stage_world.scale = Vector2(zoom, zoom)
	var target_screen := Vector2(design.x * 0.5, design.y * 0.40)
	var desired_pos := target_screen - focus_px * zoom
	desired_pos.x = clampf(desired_pos.x, minf(0.0, design.x - map_w * zoom), 0.0)
	desired_pos.y = clampf(desired_pos.y, minf(0.0, design.y - map_h * zoom), 0.0)
	_cutscene_stage_world.position = desired_pos

	var sig := room_id + "|" + str(stage.get("actors", []))
	var stage_changed := sig != _cutscene_stage_signature
	var room_changed := room_id != _cutscene_actor_room
	_cutscene_stage_signature = sig
	var speaker_id := _speaker_actor_id(line)
	_cutscene_stage_tile_size = tile_size
	# ---- Reusable "stage walk" primitive ----
	# Every line in the same room now glides the existing cast to their new
	# tiles instead of rebuilding them at the destination.  Cast members who
	# arrive walk in from off-stage and departing ones fade out, so no stage
	# cutscene teleports its actors.  "walk"/"walk_time" only tune the pacing.
	var walk_actors_v: Variant = stage.get("actors", [])
	if (
		room_id == _cutscene_actor_room
		and not _cutscene_dracula_split
		and walk_actors_v is Array
		and not (walk_actors_v as Array).is_empty()
	):
		_animate_stage_walk(walk_actors_v, tile_size, float(line.get("walk_time", 0.55)), speaker_id)
		return
	for child in _cutscene_stage_actors.get_children():
		_cutscene_stage_actors.remove_child(child)
		child.queue_free()
	_cutscene_actor_holders.clear()
	_cutscene_actor_room = room_id
	var actors_val: Variant = stage.get("actors", []).duplicate(true)
	if not (actors_val is Array):
		return
	var actors: Array = actors_val
	if _cutscene_dracula_split:
		for raw_actor in actors.duplicate():
			if not (raw_actor is Dictionary):
				continue
			var base_actor: Dictionary = raw_actor
			if str(base_actor.get("id", "")) != "boss-dracula" or bool(base_actor.get("split_clone", false)):
				continue
			var clone_index := 0
			for raw_clone_tile in _cutscene_split_tiles:
				if not (raw_clone_tile is Array) or (raw_clone_tile as Array).size() < 2:
					continue
				clone_index += 1
				actors.append({
					"id": "boss-dracula",
					"kind": "enemy",
					"tile": [float((raw_clone_tile as Array)[0]), float((raw_clone_tile as Array)[1])],
					"dir": str(base_actor.get("dir", "down")),
					"split_clone": true,
					"clone_index": clone_index,
				})
			break
		var kept_actors: Array = []
		for raw_actor in actors:
			if raw_actor is Dictionary and str((raw_actor as Dictionary).get("id", "")) == "boss-dracula" and not bool((raw_actor as Dictionary).get("split_clone", false)):
				continue
			kept_actors.append(raw_actor)
		actors = kept_actors
	for raw_actor in actors:
		if not (raw_actor is Dictionary):
			continue
		var actor: Dictionary = raw_actor
		var holder := _create_stage_actor(actor, tile_size, fx, fy, speaker_id)
		# A room change is a scene cut: walk the cast in from just off-stage
		# instead of snapping them onto their new tiles.
		if room_changed and not bool(actor.get("split_clone", false)):
			var target := holder.position
			holder.position = target + Vector2(0.0, float(tile_size) * 1.5)
			holder.modulate = Color(1.0, 1.0, 1.0, 0.0)
			var entry_tw := holder.create_tween().set_parallel(true)
			entry_tw.tween_property(holder, "position", target, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			entry_tw.tween_property(holder, "modulate:a", 1.0, 0.3)
	if stage_changed:
		_cutscene_stage_world.modulate.a = 0.2
		var tw := create_tween()
		tw.tween_property(_cutscene_stage_world, "modulate:a", 1.0, 0.24)


func _stage_actor_position(actor: Dictionary, tile_size: int, fallback_x: float, fallback_y: float) -> Vector2:
	var tile_arr: Variant = actor.get("tile", [fallback_x, fallback_y])
	var tx := fallback_x
	var ty := fallback_y
	if tile_arr is Array and (tile_arr as Array).size() >= 2:
		tx = float((tile_arr as Array)[0])
		ty = float((tile_arr as Array)[1])
	return Vector2((tx + 0.5) * float(tile_size), (ty + 0.5) * float(tile_size))


func _create_stage_actor(actor: Dictionary, tile_size: int, fallback_x: float, fallback_y: float, speaker_id: String) -> Node2D:
	var actor_id := str(actor.get("id", ""))
	var kind := str(actor.get("kind", "hero"))
	var is_clone := bool(actor.get("split_clone", false))
	var is_speaking := not speaker_id.is_empty() and actor_id == speaker_id and not is_clone
	var holder := Node2D.new()
	holder.name = "%s-split%d" % [actor_id, int(actor.get("clone_index", 1))] if is_clone else actor_id
	holder.position = _stage_actor_position(actor, tile_size, fallback_x, fallback_y)
	_cutscene_stage_actors.add_child(holder)
	if not is_clone:
		_cutscene_actor_holders[actor_id] = holder
	_set_stage_speaker_ring(holder, is_speaking, kind)
	var shadow := _make_stage_ellipse(24.0 if kind == "enemy" else 20.0, 8.0, Color(0.0, 0.0, 0.0, 0.44))
	shadow.position = Vector2(0.0, 18.0)
	holder.add_child(shadow)
	if kind == "enemy":
		var aura := _make_stage_ellipse(30.0, 11.0, Color(0.75, 0.14, 0.22, 0.36))
		aura.position = Vector2(0.0, 18.0)
		holder.add_child(aura)
		var art_path := DataDB.enemy_art(actor_id)
		if ResourceLoader.exists(art_path):
			var sp := Sprite2D.new()
			var tex: Texture2D = load(art_path)
			sp.texture = tex
			var h := float(maxi(tex.get_height(), 1))
			var sf := clampf(96.0 / h, 0.14, 1.4)
			sp.scale = Vector2(sf, sf)
			sp.position = Vector2(0.0, -28.0 + (-4.0 if is_speaking else 0.0))
			holder.add_child(sp)
	elif kind == "prop":
		_make_stage_mirror_gate(holder)
	else:
		var walk_path := "res://assets/characters/walk/%s.png" % actor_id
		if ResourceLoader.exists(walk_path):
			var sp := Sprite2D.new()
			sp.texture = load(walk_path)
			sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sp.hframes = 3
			sp.vframes = 4
			var row_idx := _walk_row_index(str(actor.get("dir", "down")))
			sp.frame = row_idx * 3 + 1
			sp.offset = Vector2(0.0, -60.0 + float(tile_size) * 0.5 + (-4.0 if is_speaking else 0.0))
			holder.add_child(sp)
	return holder


func _set_stage_speaker_ring(holder: Node2D, is_speaking: bool, kind: String) -> void:
	var ring := holder.get_node_or_null("SpeakerRing") as Polygon2D
	if is_speaking:
		if ring == null:
			ring = _make_stage_ellipse(28.0 if kind == "enemy" else 24.0, 10.0, Color(0.95, 0.80, 0.45, 0.45))
			ring.name = "SpeakerRing"
			ring.position = Vector2(0.0, 18.0)
			holder.add_child(ring)
			holder.move_child(ring, 0)
	elif ring != null:
		holder.remove_child(ring)
		ring.queue_free()


func _animate_stage_walk(actors: Array, tile_size: int, duration: float, speaker_id: String) -> void:
	_cutscene_stage_tile_size = tile_size
	var wanted: Dictionary = {}
	var step_time := maxf(0.05, duration)
	for raw in actors:
		if not (raw is Dictionary):
			continue
		var actor: Dictionary = raw
		var aid := str(actor.get("id", ""))
		if aid.is_empty():
			continue
		wanted[aid] = true
		var target := _stage_actor_position(actor, tile_size, 0.0, 0.0)
		var holder: Node2D = _cutscene_actor_holders.get(aid)
		if holder == null or not is_instance_valid(holder):
			# New cast member: walk in from just off-stage instead of popping in.
			holder = _create_stage_actor(actor, tile_size, 0.0, 0.0, speaker_id)
			holder.position = target + Vector2(0.0, float(tile_size) * 2.0)
			holder.modulate = Color(1.0, 1.0, 1.0, 0.0)
			var enter_tw := holder.create_tween().set_parallel(true)
			enter_tw.tween_property(holder, "position", target, step_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			enter_tw.tween_property(holder, "modulate:a", 1.0, maxf(0.05, step_time * 0.6))
		else:
			if holder.position.distance_to(target) > 0.5:
				var tw := create_tween()
				tw.tween_property(holder, "position", target, step_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			_set_stage_speaker_ring(holder, not speaker_id.is_empty() and aid == speaker_id, str(actor.get("kind", "hero")))
		_set_stage_actor_dir(holder, str(actor.get("dir", "down")))
	# Departing cast members fade away instead of vanishing between lines.
	for raw_id in _cutscene_actor_holders.keys():
		var aid := str(raw_id)
		if wanted.has(aid):
			continue
		var holder: Node2D = _cutscene_actor_holders.get(aid)
		_cutscene_actor_holders.erase(aid)
		if holder == null or not is_instance_valid(holder):
			continue
		var tw := holder.create_tween()
		tw.tween_property(holder, "modulate:a", 0.0, 0.22)
		tw.tween_callback(holder.queue_free)


func _set_stage_actor_dir(holder: Node2D, direction: String) -> void:
	for child in holder.get_children():
		if child is Sprite2D and (child as Sprite2D).hframes == 3:
			(child as Sprite2D).frame = _walk_row_index(direction) * 3 + 1
			return


func _play_dracula_split_fx(line: Dictionary) -> void:
	if active_overlay == null or _cutscene_stage_actors == null or _cutscene_stage_world == null:
		return
	var dracula_holder: Node2D = null
	for child in _cutscene_stage_actors.get_children():
		if child is Node2D and child.name == "boss-dracula":
			dracula_holder = child as Node2D
			break
	if dracula_holder == null:
		return
	var origin_pos := dracula_holder.position
	AudioManager.play_sfx("encounter")
	# Crimson-violet flash across the stage
	var flash := ColorRect.new()
	flash.color = Color(0.86, 0.10, 0.24, 0.0)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	active_overlay.add_child(flash)
	var flash_tw := create_tween()
	flash_tw.tween_property(flash, "color:a", 0.58, 0.14)
	flash_tw.tween_property(flash, "color:a", 0.0, 0.42)
	flash_tw.tween_callback(flash.queue_free)

	# Subtle camera shake on the stage world
	var base_pos := _cutscene_stage_world.position
	var shake_tw := create_tween()
	for offset in [Vector2(-10, 5), Vector2(10, -5), Vector2(-7, -4), Vector2(7, 4), Vector2.ZERO]:
		shake_tw.tween_property(_cutscene_stage_world, "position", base_pos + offset, 0.055)

	var tiles_val: Variant = line.get("fxTiles", [])
	if tiles_val is Array and not (tiles_val as Array).is_empty():
		_cutscene_split_tiles = (tiles_val as Array).duplicate(true)
	elif _cutscene_split_tiles.is_empty():
		var tile_px := float(maxi(_cutscene_stage_tile_size, 1))
		var base_tx := origin_pos.x / tile_px - 0.5
		var base_ty := origin_pos.y / tile_px - 0.5
		_cutscene_split_tiles = [[base_tx - 1.0, base_ty], [base_tx + 1.0, base_ty]]
	_cutscene_dracula_split = true
	_render_cutscene_stage(line)
	var has_clone := false
	for child in _cutscene_stage_actors.get_children():
		if not (child is Node2D) or not str(child.name).begins_with("boss-dracula-split"):
			continue
		var clone := child as Node2D
		has_clone = true
		var target := clone.position
		clone.position = origin_pos
		clone.modulate = Color(1.4, 0.55, 0.72, 0.75)
		var split_tw := clone.create_tween().set_parallel(true)
		split_tw.tween_property(clone, "position", target, 0.52).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		split_tw.tween_property(clone, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.56)
	if not has_clone:
		_cutscene_dracula_split = false


func _make_stage_ellipse(rx: float, ry: float, fill: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = fill
	var pts := PackedVector2Array()
	for i in range(24):
		var a := TAU * float(i) / 24.0
		pts.append(Vector2(cos(a) * rx, sin(a) * ry))
	poly.polygon = pts
	return poly


func _make_stage_mirror_gate(holder: Node2D) -> void:
	var glow := _make_stage_ellipse(30.0, 52.0, Color(0.36, 0.72, 0.92, 0.20))
	glow.position = Vector2(0.0, -38.0)
	holder.add_child(glow)
	var surface := _make_stage_ellipse(20.0, 42.0, Color(0.66, 0.90, 1.0, 0.52))
	surface.position = Vector2(0.0, -40.0)
	holder.add_child(surface)
	var core := _make_stage_ellipse(13.0, 33.0, Color(0.08, 0.12, 0.26, 0.88))
	core.position = Vector2(0.0, -40.0)
	holder.add_child(core)
	for index in range(3):
		var ring := Line2D.new()
		var points := PackedVector2Array()
		for step in range(25):
			var angle := TAU * float(step) / 24.0
			points.append(Vector2(cos(angle) * (17.0 + float(index) * 4.0), sin(angle) * (39.0 + float(index) * 5.0)))
		ring.points = points
		ring.width = 1.6 if index == 0 else 1.0
		ring.default_color = Color(0.80, 0.94, 1.0, 0.72 - float(index) * 0.18)
		ring.position = Vector2(0.0, -40.0)
		holder.add_child(ring)
	var shimmer := _make_stage_ellipse(4.0, 26.0, Color(1.0, 1.0, 1.0, 0.42))
	shimmer.position = Vector2(-7.0, -42.0)
	holder.add_child(shimmer)


func _walk_row_index(dir: String) -> int:
	match dir.to_lower():
		"up":
			return 0
		"left":
			return 1
		"right":
			return 3
		_:
			return 2


func _speaker_actor_id(line: Dictionary) -> String:
	var pid := str(line.get("portrait", ""))
	if not pid.is_empty():
		return pid
	match str(line.get("speaker", "")):
		"箜": return "kong"
		"海伦": return "helen"
		"威廉": return "william"
		"辛普": return "simpe"
		"芭芭拉": return "barbara"
		"阿修罗": return "asura"
		"幽灵使徒": return "boss-bone-sentinel"
		"冰魔使徒": return "boss-ice-apostle"
		"炎魔使徒": return "boss-fire-apostle"
		"魔王德古拉": return "boss-dracula"
		_: return ""


func _portrait_for(line: Dictionary) -> Texture2D:
	var portrait_id := _speaker_actor_id(line)
	if portrait_id.is_empty():
		return null
	var path := "res://assets/characters/%s/portrait.png" % portrait_id
	if ResourceLoader.exists(path):
		return load(path)
	var enemy_path := "res://assets/enemies/%s.png" % portrait_id
	if ResourceLoader.exists(enemy_path):
		return load(enemy_path)
	return null


func _on_cutscene_gui_input(event: InputEvent) -> void:
	var advance := false
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		advance = mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT
	elif event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		advance = touch_event.pressed and touch_event.index == 0
	if advance:
		var overlay := active_overlay
		if overlay != null:
			overlay.accept_event()
		_advance_cutscene()


func _advance_cutscene() -> void:
	cutscene_index += 1
	_render_cutscene_line()


func _finish_cutscene(skipped: bool = true) -> void:
	var effects := cutscene_effects.duplicate(true)
	var flag := cutscene_flag
	var callback := cutscene_done
	var next_battle := cutscene_next_battle.duplicate(true)
	cutscene_lines = []
	cutscene_index = 0
	cutscene_effects = []
	cutscene_flag = ""
	cutscene_stage_default = {}
	cutscene_next_battle = {}
	_cutscene_dracula_split = false
	_cutscene_split_tiles = []
	_cutscene_stage_signature = ""
	_cutscene_actor_holders.clear()
	_cutscene_actor_room = ""
	_cutscene_stage_map = null
	_cutscene_stage_actors = null
	_cutscene_stage_world = null
	_cutscene_stage_label = null
	_cutscene_stage_panel = null
	_cutscene_portrait = null
	_cutscene_speaker_badge = null
	_last_cutscene_portrait_id = ""
	cutscene_done = Callable()
	if not effects.is_empty():
		GameState.apply_story_effects(effects)
	if not flag.is_empty():
		GameState.flags[flag] = true
	GameState.save_game()
	_clear_overlay()
	if not skipped and not next_battle.is_empty():
		var enc_id := str(next_battle.get("encounter", ""))
		if not enc_id.is_empty() and DataDB.encounters.has(enc_id):
			pending_scripted_battle = next_battle
			_start_battle(enc_id, next_battle)
			return
	if callback.is_valid():
		callback.call()
	else:
		_resume_world()


func _resume_world() -> void:
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(false)


func _show_ending() -> void:
	_clear_overlay()
	_clear_world()
	AudioManager.play_theme("ending")
	ending_index = 0
	_build_ending_screen()


func _build_ending_screen() -> void:
	_clear_overlay()
	overlay_kind = "ending"
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.024, 0.05, 0.86)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(bg)
	var art := TextureRect.new()
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists("res://assets/ui/key-art.png"):
		art.texture = load("res://assets/ui/key-art.png")
		art.modulate = Color(1, 1, 1, 0.32)
	screen.add_child(art)
	var panel := PanelContainer.new()
	if compact:
		panel.position = Vector2(12.0, 8.0)
		panel.size = Vector2(design.x - 24.0, design.y - 16.0)
	else:
		panel.position = Vector2((design.x - 760.0) * 0.5, (design.y - 520.0) * 0.5)
		panel.size = Vector2(760.0, 520.0)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20 if compact else 46)
	margin.add_theme_constant_override("margin_right", 20 if compact else 46)
	margin.add_theme_constant_override("margin_top", 12 if compact else 36)
	margin.add_theme_constant_override("margin_bottom", 12 if compact else 34)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8 if compact else 14)
	margin.add_child(column)
	column.add_child(_label("终 章", 16, GOLD))
	column.add_child(_label("血月落尽", 46 if compact else 52, WINE))
	var lines: Array = DataDB.story.get("endingLines", [])
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.custom_minimum_size = Vector2(0.0, 0.0)
	body.fit_content = false
	body.scroll_active = true
	body.add_theme_constant_override("line_separation", 4 if compact else 6)
	body.add_theme_font_size_override("normal_font_size", 21)
	body.add_theme_color_override("default_color", INK)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var ending_text := ""
	for line in lines:
		var speaker := str(line.get("speaker", ""))
		var text := str(line.get("text", ""))
		if speaker == "旁白":
			ending_text += text + "\n\n"
		else:
			ending_text += "[b]%s[/b]　%s\n\n" % [speaker, text]
	body.text = ending_text
	column.add_child(body)
	var stats_text := "队伍 %d / %d　·　探索 %d / %d　·　金币 %d G" % [
		GameState.party_heroes().size(),
		DataDB.character_order.size(),
		GameState.visited.size(),
		DataDB.rooms_walk.size(),
		GameState.gold
	]
	column.add_child(_label(stats_text, 18, UIStyle.TEXT_MUTED))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var title_button := _make_button("回到标题", Callable(self, "_return_to_title"), 20)
	title_button.custom_minimum_size = Vector2(170, 44 if compact else 48)
	UIStyle.apply_button_icon(title_button, "back", 18)
	buttons.add_child(title_button)
	_fade_in(screen)


func _return_to_title() -> void:
	_clear_overlay()
	_clear_world()
	AudioManager.play_theme("title")
	_show_title()


func _show_guide() -> void:
	_close_modal()
	_modal_kind = "guide"
	var screen := _new_modal_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size
	screen.add_child(UIStyle.make_scrim(0.62))
	var panel_width := minf(design.x - 24.0, 820.0) if compact else minf(940.0, design.x - 64.0)
	var panel_height := minf(design.y - 24.0, 366.0) if compact else minf(620.0, design.y - 56.0)
	var panel := PanelContainer.new()
	panel.position = Vector2((design.x - panel_width) * 0.5, (design.y - panel_height) * 0.5)
	panel.size = Vector2(panel_width, panel_height)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20 if compact else 36)
	margin.add_theme_constant_override("margin_right", 20 if compact else 36)
	margin.add_theme_constant_override("margin_top", 16 if compact else 28)
	margin.add_theme_constant_override("margin_bottom", 16 if compact else 24)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8 if compact else 12)
	margin.add_child(column)
	column.add_child(UIStyle.make_heading("操作说明", 30 if compact else 36, UIStyle.TEXT))
	var scroll_wrap := Control.new()
	scroll_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll_wrap)
	var scroll := ScrollContainer.new()
	scroll.name = "GuideScroll"
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	scroll_wrap.add_child(scroll)
	scroll_wrap.add_child(UIStyle.make_scroll_fade())
	var scroll_content := VBoxContainer.new()
	scroll_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(scroll_content)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.scroll_active = false
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("normal_font_size", 18 if compact else 20)
	text.add_theme_font_size_override("bold_font_size", 18 if compact else 20)
	text.add_theme_color_override("default_color", INK)
	text.add_theme_constant_override("line_separation", 5 if compact else 7)
	text.text = (
		"[b][color=#dfbd82]探索[/color][/b]\n"
		+ (
			"触屏：滑动摇杆或轻点移动，朝人物或物件再走一步即可交谈或调查。菜单键打开队伍。\n\n"
			if compact
			else "按住 WASD / 方向键连续移动，或按住鼠标拖动摇杆。朝人物或物件再走一步即可交谈或调查。M 打开/关闭队伍菜单。\n\n"
		)
		+ "[b][color=#dfbd82]战斗[/color][/b]\n"
		+ "回合制，全队成员一同出战。选择攻击、技能、道具或撤退。\n"
		+ "AUTO 只执行普通攻击。鼠标和触屏可直接选择指令与目标。\n\n"
		+ "[b][color=#dfbd82]成长[/color][/b]\n"
		+ "战斗获得经验并升级；在队伍菜单更换武器、防具与饰品。\n"
		+ "祈祷点可休息、保存与传送。"
	)
	scroll_content.add_child(text)
	var scroll_safe := Control.new()
	scroll_safe.custom_minimum_size = Vector2(0.0, 10.0)
	scroll_content.add_child(scroll_safe)
	var footer_rule := HSeparator.new()
	column.add_child(footer_rule)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var close := _make_button("返回", Callable(self, "_close_modal"), 18)
	close.custom_minimum_size = Vector2(130, 44)
	UIStyle.apply_button_icon(close, "back", 18)
	buttons.add_child(close)
	close.grab_focus()
	_fade_in(screen)


func _show_confirm(title_text: String, message: String, confirm_text: String, on_confirm: Callable) -> void:
	_close_modal()
	_modal_kind = "confirm"
	_modal_confirm_callback = on_confirm
	var screen := _new_modal_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size
	screen.add_child(UIStyle.make_scrim(0.62))
	var panel := PanelContainer.new()
	if compact:
		var panel_width := minf(700.0, design.x - 32.0)
		var panel_height := minf(284.0, design.y - 32.0)
		panel.position = Vector2((design.x - panel_width) * 0.5, (design.y - panel_height) * 0.5)
		panel.size = Vector2(panel_width, panel_height)
	else:
		panel.position = Vector2((design.x - 600.0) * 0.5, (design.y - 286.0) * 0.5)
		panel.size = Vector2(600.0, 286.0)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22 if compact else 32)
	margin.add_theme_constant_override("margin_right", 22 if compact else 32)
	margin.add_theme_constant_override("margin_top", 18 if compact else 26)
	margin.add_theme_constant_override("margin_bottom", 16 if compact else 24)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9 if compact else 14)
	margin.add_child(column)
	column.add_child(_label(title_text, 30, WINE))
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(body_scroll)
	UIStyle.enable_touch_scroll(body_scroll)
	column.add_child(body_scroll)
	var body := RichTextLabel.new()
	body.fit_content = true
	body.scroll_active = false
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", 20)
	body.add_theme_color_override("default_color", INK)
	body.text = message
	body_scroll.add_child(body)
	var rule := HSeparator.new()
	column.add_child(rule)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	var cancel := _make_button("取消", Callable(self, "_close_modal"), 17)
	cancel.custom_minimum_size = Vector2(110, 44)
	UIStyle.apply_button_icon(cancel, "close", 18)
	buttons.add_child(cancel)
	var confirm := _make_button(confirm_text, Callable(self, "_confirm_and_close").bind(on_confirm), 18)
	confirm.custom_minimum_size = Vector2(180, 44)
	UIStyle.apply_button_icon(confirm, "check", 18)
	buttons.add_child(confirm)
	cancel.grab_focus()
	_fade_in(screen)


func _confirm_and_close(callback: Callable) -> void:
	_close_modal()
	if callback.is_valid():
		callback.call()


func _show_missing_scene(message: String) -> void:
	_show_toast(message + "。请稍后重试。", 4.0)


func _close_modal() -> void:
	if _modal_overlay != null and is_instance_valid(_modal_overlay):
		_modal_overlay.queue_free()
	_modal_overlay = null
	_modal_kind = ""
	_modal_confirm_callback = Callable()
	if active_overlay == null and world != null and world.has_method("set_world_paused"):
		world.set_world_paused(false)
	elif active_overlay == null and world == null and battle_scene == null:
		_show_title()


func _clear_overlay() -> void:
	_slots_ui = null
	if _modal_overlay != null and is_instance_valid(_modal_overlay):
		_modal_overlay.queue_free()
	_modal_overlay = null
	_modal_kind = ""
	_modal_confirm_callback = Callable()
	if active_overlay != null and is_instance_valid(active_overlay):
		active_overlay.queue_free()
	active_overlay = null
	overlay_kind = ""
	if ui_layer != null:
		for child in ui_layer.get_children():
			child.queue_free()


func _close_overlay() -> void:
	if _modal_overlay != null:
		_close_modal()
		return
	if active_overlay != null and is_instance_valid(active_overlay):
		active_overlay.queue_free()
	active_overlay = null
	overlay_kind = ""
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(false)
	elif world == null and battle_scene == null:
		_show_title()


func _make_design_screen(canvas_name: String, as_modal: bool) -> Control:
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(true)
	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_STOP
	if ui_layer == null:
		ui_layer = CanvasLayer.new()
		ui_layer.layer = 50
		add_child(ui_layer)
	else:
		ui_layer.layer = 50
	ui_layer.add_child(screen)
	if as_modal:
		_modal_overlay = screen
	else:
		active_overlay = screen
	var canvas := Control.new()
	canvas.name = canvas_name
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	UILayout.apply_design_canvas(canvas, self)
	screen.add_child(canvas)
	screen.resized.connect(_resize_design_canvas.bind(canvas))
	return canvas


func _new_modal_screen() -> Control:
	return _make_design_screen("ModalCanvas", true)


func _new_screen() -> Control:
	return _make_design_screen("DesignCanvas", false)


func _resize_design_canvas(canvas: Control) -> void:
	if not is_instance_valid(canvas):
		return
	UILayout.apply_design_canvas(canvas, self)


func _show_toast(message: String, duration: float = 2.4) -> void:
	if ui_layer == null:
		ui_layer = CanvasLayer.new()
		ui_layer.layer = 50
		add_child(ui_layer)
	var compact := UILayout.is_compact(self)
	var design := UILayout.design_size(self)
	var toast_width := minf(600.0 if not compact else 560.0, design.x - 32.0)
	var canvas := Control.new()
	canvas.name = "ToastCanvas"
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UILayout.apply_design_canvas(canvas, self)
	ui_layer.add_child(canvas)
	var toast := PanelContainer.new()
	toast.position = Vector2((design.x - toast_width) * 0.5, design.y - 82.0)
	toast.size = Vector2(toast_width, 58.0)
	toast.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		16,
		UIStyle.GLASS_ELEVATED,
		true
	))
	var label := _label(message, 16 if compact else 17, INK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast.add_child(label)
	canvas.add_child(toast)
	var tween := create_tween()
	tween.tween_interval(duration)
	tween.tween_property(toast, "modulate:a", 0.0, 0.35)
	tween.tween_callback(canvas.queue_free)


func _label(text: String, font_size: int, color: Color) -> Label:
	return UIStyle.make_label(text, font_size, color)


func _make_button(text: String, callback: Callable, font_size: int = 18) -> Button:
	return UIStyle.make_button(text, callback, font_size)


func _fade_in(control: Control) -> void:
	control.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(control, "modulate:a", 1.0, 0.28)


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_slots_ui):
		if event.is_action_pressed("cancel") or event.is_action_pressed("menu"):
			_slots_ui.handle_back()
			get_viewport().set_input_as_handled()
		return
	if _modal_overlay != null:
		if event.is_action_pressed("cancel"):
			_close_modal()
			get_viewport().set_input_as_handled()
		elif _modal_kind == "guide" and (event.is_action_pressed("confirm") or event.is_action_pressed("interact")):
			_close_modal()
			get_viewport().set_input_as_handled()
		return
	if active_overlay == null:
		return
	if event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
		if overlay_kind == "cutscene" and cutscene_lines.size() > 0 and cutscene_index < cutscene_lines.size():
			_advance_cutscene()
			get_viewport().set_input_as_handled()
		elif overlay_kind == "intro":
			_next_intro_slide()
			get_viewport().set_input_as_handled()
		elif overlay_kind == "ending":
			_return_to_title()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cancel"):
		if overlay_kind == "ending":
			_return_to_title()
		get_viewport().set_input_as_handled()
