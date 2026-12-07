extends Node

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")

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
var cutscene_lines: Array = []
var cutscene_index := 0
var cutscene_effects: Array = []
var cutscene_flag := ""
var cutscene_done: Callable
var intro_index := 0
var pending_boss_event: Dictionary = {}
var cutscene_title := ""
var cutscene_subtitle := ""
var ending_index := 0


func _ready() -> void:
	set_process_unhandled_input(true)
	_show_title()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if active_overlay != null:
			_close_overlay()


func _show_title() -> void:
	_clear_world()
	_clear_overlay()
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

	var has_save := GameState.has_save()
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
	column.add_child(new_button)
	column.add_child(continue_button)
	column.add_child(guide_button)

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
	if not GameState.load_game():
		_show_toast("没有找到可继续的旅途记录。")
		return
	_start_world()


func _show_intro_slide() -> void:
	_clear_overlay()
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
	footer.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(footer)
	var next_text := "进入恶魔城" if intro_index >= slides.size() - 1 else "继续"
	var next_button := _make_button(next_text, Callable(self, "_next_intro_slide"), 18)
	next_button.custom_minimum_size = Vector2(150, 44)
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
	_fade_in(screen)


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
	if world.has_method("setup"):
		world.setup(GameState.current_room, GameState.player_tile, GameState.player_direction)


func _reload_world() -> void:
	if world != null and is_instance_valid(world) and world.has_method("refresh_room"):
		world.refresh_room()
		if world.has_method("set_world_paused"):
			world.set_world_paused(false)
		var room: Dictionary = DataDB.rooms.get(GameState.current_room, {})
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
	GameState.save_game()
	var room_id := str(room_data.get("id", GameState.current_room))
	var room: Dictionary = DataDB.rooms.get(room_id, {})
	var area: String = str(room.get("area", "gate"))
	GameState.chapter = max(GameState.chapter, _chapter_for_area(area))
	GameState.state_changed.emit()
	AudioManager.play_room(room)


func _chapter_for_area(area_id: String) -> int:
	var order := {
		"gate": 1,
		"catacomb": 2,
		"clocktower": 3,
		"gallery": 4,
		"library": 5,
		"throne": 6,
		"castle": 2,
		"tower": 3,
		"sanctuary": 3,
		"courtyard": 4,
		"graveyard": 4,
		"arcane": 5,
		"memory": 5,
		"maze": 7,
		"timegate": 8,
	}
	return int(order.get(area_id, GameState.chapter))


func _on_encounter_requested(encounter_id: String) -> void:
	if not DataDB.encounters.has(encounter_id):
		return
	_start_battle(encounter_id, {"boss": false})


func _on_boss_requested(event_data: Dictionary) -> void:
	if event_data.is_empty():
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
	var encounter_id := str(pending_boss_event.get("encounter", ""))
	if encounter_id.is_empty():
		pending_boss_event = {}
		return
	_start_battle(encounter_id, {"boss": true, "event": pending_boss_event})


func _start_battle(encounter_id: String, options: Dictionary = {}) -> void:
	AudioManager.play_sfx("encounter")
	AudioManager.play_theme("boss" if bool(options.get("boss", false)) else "battle")
	if not ResourceLoader.exists("res://scenes/battle.tscn"):
		_show_missing_scene("战斗场景尚未就绪")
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
		GameState.save_game()
		var post_id := str(event.get("post", ""))
		if not post_id.is_empty() and DataDB.story.get("cutscenes", {}).has(post_id):
			_play_cutscene(post_id, Callable(self, "_after_boss_cutscene").bind(str(event.get("id", ""))))
		else:
			_after_boss_cutscene(str(event.get("id", "")))
		return
	pending_boss_event = {}
	if fled:
		_show_toast("成功脱离战斗。")
	GameState.save_game()
	_reload_world()


func _after_boss_cutscene(_event_id: String) -> void:
	GameState.save_game()
	if GameState.flags.get("draculaDefeated", false):
		_show_ending()
	else:
		_reload_world()


func _show_game_over() -> void:
	_clear_overlay()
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
	GameState.encounter_meter = 0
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
	cutscene_done = on_done
	GameState.event_seen[cutscene_id] = true
	_build_cutscene_overlay(scene)
	_render_cutscene_line()


func _build_cutscene_overlay(scene: Dictionary) -> void:
	_clear_overlay()
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size
	var bg := TextureRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var art := "res://assets/ui/key-art.png"
	if not ResourceLoader.exists(art):
		art = DataDB.battle_background("gate")
	if ResourceLoader.exists(art):
		bg.texture = load(art)
	else:
		bg.modulate = Color(0.12, 0.09, 0.14, 1.0)
	screen.add_child(bg)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.012, 0.03, 0.58)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(dim)
	var box := PanelContainer.new()
	box.name = "StoryCard"
	if compact:
		var box_height := minf(196.0, design.y - 24.0)
		box.position = Vector2(12.0, design.y - box_height - 12.0)
		box.size = Vector2(design.x - 24.0, box_height)
	else:
		box.position = Vector2((design.x - 1120.0) * 0.5, design.y - 218.0)
		box.size = Vector2(1120.0, 202.0)
	box.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	screen.add_child(box)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16 if compact else 28)
	margin.add_theme_constant_override("margin_right", 16 if compact else 28)
	margin.add_theme_constant_override("margin_top", 12 if compact else 18)
	margin.add_theme_constant_override("margin_bottom", 12 if compact else 18)
	box.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14 if compact else 24)
	margin.add_child(row)
	var portrait_frame := PanelContainer.new()
	portrait_frame.name = "PortraitFrame"
	portrait_frame.custom_minimum_size = Vector2(92 if compact else 116, 92 if compact else 116)
	portrait_frame.add_theme_stylebox_override("panel", UIStyle.row_style(
		false,
		UIStyle.ROW_PRIMARY,
		18
	))
	row.add_child(portrait_frame)
	var portrait := TextureRect.new()
	portrait.name = "Portrait"
	portrait.custom_minimum_size = Vector2(92 if compact else 116, 92 if compact else 116)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait_frame.add_child(portrait)
	var text_column := VBoxContainer.new()
	text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_column)
	var speaker := _label("", 22, WINE)
	speaker.name = "Speaker"
	text_column.add_child(speaker)
	var body := RichTextLabel.new()
	body.name = "Body"
	body.bbcode_enabled = true
	body.fit_content = false
	body.scroll_active = true
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size = Vector2(0.0, 44.0)
	body.add_theme_font_size_override("normal_font_size", 21)
	body.add_theme_font_size_override("bold_font_size", 21)
	body.add_theme_color_override("default_color", INK)
	text_column.add_child(body)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	text_column.add_child(footer)
	var hint := _label(
		"点按继续" if compact else "点击 / Space 继续",
		18,
		UIStyle.TEXT_MUTED
	)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)
	var next := _make_button("继续", Callable(self, "_advance_cutscene"), 18)
	next.custom_minimum_size = Vector2(110, 44)
	footer.add_child(next)
	screen.gui_input.connect(_on_cutscene_gui_input)
	_fade_in(screen)


func _render_cutscene_line() -> void:
	if active_overlay == null:
		return
	if cutscene_index >= cutscene_lines.size():
		_finish_cutscene()
		return
	var line: Dictionary = cutscene_lines[int(cutscene_index)]
	var speaker_label := active_overlay.find_child("Speaker", true, false) as Label
	var body := active_overlay.find_child("Body", true, false) as RichTextLabel
	var portrait := active_overlay.find_child("Portrait", true, false) as TextureRect
	var portrait_frame := active_overlay.find_child("PortraitFrame", true, false) as PanelContainer
	if speaker_label != null:
		speaker_label.text = str(line.get("speaker", ""))
	if body != null:
		body.text = str(line.get("text", ""))
	if portrait != null:
		portrait.texture = _portrait_for(line)
		portrait.modulate = Color(1, 1, 1, 0.95)
	if portrait_frame != null:
		portrait_frame.visible = portrait != null and portrait.texture != null


func _portrait_for(line: Dictionary) -> Texture2D:
	var portrait_id := str(line.get("portrait", ""))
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
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_advance_cutscene()
		active_overlay.accept_event()


func _advance_cutscene() -> void:
	cutscene_index += 1
	_render_cutscene_line()


func _finish_cutscene() -> void:
	if not cutscene_effects.is_empty():
		GameState.apply_story_effects(cutscene_effects)
	if not cutscene_flag.is_empty():
		GameState.flags[cutscene_flag] = true
	GameState.save_game()
	var callback := cutscene_done
	_clear_overlay()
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
		DataDB.rooms.size(),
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
	_clear_overlay()
	var screen := _new_screen()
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
			"触屏：方向键移动，互动键调查，菜单键打开队伍。\n\n"
			if compact
			else "WASD / 方向键移动。E / Space 调查或互动。M 打开队伍。\n\n"
		)
		+ "[b][color=#dfbd82]战斗[/color][/b]\n"
		+ "回合制，最多 3 名出战成员。选择攻击、技能、道具、防御或撤退。\n"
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
	var close := _make_button("返回", Callable(self, "_close_overlay"), 18)
	close.custom_minimum_size = Vector2(130, 44)
	UIStyle.apply_button_icon(close, "back", 18)
	buttons.add_child(close)
	_fade_in(screen)


func _show_confirm(title_text: String, message: String, confirm_text: String, on_confirm: Callable) -> void:
	_clear_overlay()
	var screen := _new_screen()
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
	var cancel := _make_button("取消", Callable(self, "_close_overlay"), 17)
	cancel.custom_minimum_size = Vector2(110, 44)
	UIStyle.apply_button_icon(cancel, "close", 18)
	buttons.add_child(cancel)
	var confirm := _make_button(confirm_text, Callable(self, "_confirm_and_close").bind(on_confirm), 18)
	confirm.custom_minimum_size = Vector2(180, 44)
	UIStyle.apply_button_icon(confirm, "check", 18)
	buttons.add_child(confirm)
	_fade_in(screen)


func _confirm_and_close(callback: Callable) -> void:
	_close_overlay()
	if callback.is_valid():
		callback.call()


func _show_missing_scene(message: String) -> void:
	_show_toast(message + "。请稍后重试。", 4.0)


func _clear_overlay() -> void:
	if active_overlay != null:
		active_overlay.queue_free()
		active_overlay = null
	if ui_layer != null:
		for child in ui_layer.get_children():
			child.queue_free()


func _close_overlay() -> void:
	if active_overlay != null:
		active_overlay.queue_free()
		active_overlay = null
	if world != null and world.has_method("set_world_paused"):
		world.set_world_paused(false)


func _new_screen() -> Control:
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
	active_overlay = screen
	var canvas := Control.new()
	canvas.name = "DesignCanvas"
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	UILayout.apply_design_canvas(canvas, self)
	screen.add_child(canvas)
	screen.resized.connect(_resize_design_canvas.bind(canvas))
	return canvas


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
	var label := Label.new()
	label.text = text
	font_size = maxi(UILayout.MIN_BODY_FONT, font_size)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_override(
		"font",
		UIStyle.get_heading_font() if font_size >= 28 else UIStyle.get_body_font()
	)
	return label


func _make_button(text: String, callback: Callable, font_size: int = 18) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", maxi(UILayout.MIN_TITLE_FONT, font_size))
	button.add_theme_color_override("font_color", UIStyle.TEXT)
	button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", UIStyle.GOLD)
	button.add_theme_color_override("font_disabled_color", UIStyle.TEXT_DIM)
	button.add_theme_stylebox_override("normal", UIStyle.button_style(
		UIStyle.ROW_PRIMARY,
		Color.TRANSPARENT,
		14
	))
	button.add_theme_stylebox_override("hover", UIStyle.button_style(
		Color(1, 1, 1, 0.09),
		Color.TRANSPARENT,
		14
	))
	button.add_theme_stylebox_override("pressed", UIStyle.button_style(
		Color(0.874, 0.741, 0.510, 0.18),
		Color.TRANSPARENT,
		14
	))
	button.add_theme_stylebox_override("disabled", UIStyle.button_style(
		Color(1, 1, 1, 0.025),
		Color.TRANSPARENT,
		14
	))
	button.add_theme_stylebox_override("focus", UIStyle.focus_style())
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(func() -> void: AudioManager.play_sfx("confirm"))
	button.pressed.connect(callback)
	return button


func _panel_style(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	return UIStyle.panel_style(fill, border, radius, true)


func _button_style(fill: Color, border: Color) -> StyleBoxFlat:
	return UIStyle.button_style(fill, border, 14)


func _fade_in(control: Control) -> void:
	control.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(control, "modulate:a", 1.0, 0.28)


func _unhandled_input(event: InputEvent) -> void:
	if active_overlay == null:
		return
	if event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
		if cutscene_lines.size() > 0 and cutscene_index < cutscene_lines.size():
			_advance_cutscene()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cancel"):
		get_viewport().set_input_as_handled()
