extends Node

const UILayout = preload("res://scripts/core/ui_layout.gd")

const CREAM := Color("fff8e8")
const PARCHMENT := Color("f7ecd4")
const INK := Color("3a271d")
const WINE := Color("9f3048")
const GOLD := Color("c9953d")
const SKY := Color("4f8fb8")
const LEAF := Color("5d9568")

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
		background.modulate = Color("f7e4c4")
	base.add_child(background)
	var wash := ColorRect.new()
	wash.color = Color(1.0, 0.97, 0.89, 0.3)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.add_child(wash)

	var panel := PanelContainer.new()
	panel.name = "TitleCard"
	if compact:
		panel.position = Vector2(14.0, 6.0)
		panel.size = Vector2(minf(620.0, design.x - 28.0), design.y - 12.0)
	else:
		panel.position = Vector2(64.0, 92.0)
		panel.size = Vector2(560.0, 536.0)
	panel.add_theme_stylebox_override("panel", _panel_style(Color(1, 0.985, 0.94, 0.94), GOLD, 22))
	base.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22 if compact else 34)
	margin.add_theme_constant_override("margin_right", 22 if compact else 34)
	margin.add_theme_constant_override("margin_top", 10 if compact else 28)
	margin.add_theme_constant_override("margin_bottom", 8 if compact else 28)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4 if compact else 8)
	margin.add_child(column)

	column.add_child(_label("A BRIGHT JRPG TRIBUTE · 2026", 13 if compact else 15, GOLD))
	var title := _label("恶 魔 城", 38 if compact else 68, WINE)
	title.add_theme_color_override("font_shadow_color", Color(1, 1, 1, 0.45))
	title.add_theme_constant_override("shadow_offset_x", 2)
	title.add_theme_constant_override("shadow_offset_y", 3)
	column.add_child(title)
	column.add_child(_label("血 之 召 唤", 24 if compact else 40, INK))
	column.add_child(_label("BLOOD SUMMON · 高清日式 RPG 重制", 15 if compact else 18, Color("765744")))
	var divider := HSeparator.new()
	divider.custom_minimum_size = Vector2(0, 8 if compact else 12)
	column.add_child(divider)
	var blurb := _label(
		"从原始地图与角色出发，恢复明亮的日式奇幻氛围。\n"
		+ "在恶魔城中自由行走，听脚步声引出暗雷遭遇，\n"
		+ "让六名伙伴在会呼吸的回合战斗中并肩作战。",
		16 if compact else 18,
		Color("5b473b")
	)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(blurb)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 4 if compact else 10)
	column.add_child(spacer)

	var has_save := GameState.has_save()
	var continue_button := _make_button("继续旅途", Callable(self, "_continue_game"), 22)
	continue_button.custom_minimum_size = Vector2(0, 44 if compact else 52)
	continue_button.disabled = not has_save
	if not has_save:
		continue_button.text = "继续旅途  ·  暂无记录"
	var new_button := _make_button("开始新的血契", Callable(self, "_request_new_game"), 22)
	new_button.custom_minimum_size = Vector2(0, 44 if compact else 52)
	var guide_button := _make_button("操作与旅途指南", Callable(self, "_show_guide"), 18)
	guide_button.custom_minimum_size = Vector2(0, 44)
	if compact:
		continue_button.add_theme_font_size_override("font_size", 22)
		new_button.add_theme_font_size_override("font_size", 22)
	if compact:
		var button_row := HBoxContainer.new()
		button_row.add_theme_constant_override("separation", 6)
		for button in [continue_button, new_button, guide_button]:
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button_row.add_child(button)
		column.add_child(button_row)
	else:
		column.add_child(continue_button)
		column.add_child(new_button)
		column.add_child(guide_button)
	if not compact:
		column.add_child(_label("暗雷探索 · 动画战斗 · 自动攻击 · 六名伙伴", 18, Color("8d735f")))

	var badge := PanelContainer.new()
	badge.position = Vector2(704.0, 94.0) if not compact else Vector2(panel.position.x + panel.size.x + 12.0, 14.0)
	badge.size = Vector2(426.0, 76.0) if not compact else Vector2(maxf(0.0, design.x - badge.position.x - 14.0), 54.0)
	badge.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.94, 0.82, 0.94), WINE, 18))
	if not compact and badge.size.x >= 150.0:
		base.add_child(badge)
		var badge_label := _label("NEW  ·  行走暗雷  /  动画战斗", 20, WINE)
		badge_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_child(badge_label)
	var note := _label(
		"原作：恶魔城RPG · 血之召唤加强版\n"
		+ "本作为非商业同人重制，原作版权归原权利人所有。",
		12 if compact else 14,
		Color(1, 1, 1, 0.9)
	)
	note.position = Vector2(716.0, 626.0) if not compact else Vector2(panel.position.x + panel.size.x + 12.0, design.y - 48.0)
	note.size = Vector2(450.0, 54.0) if not compact else Vector2(maxf(120.0, design.x - note.position.x - 12.0), 40.0)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	note.add_theme_color_override("font_shadow_color", Color(0.18, 0.1, 0.08, 0.85))
	note.add_theme_constant_override("shadow_offset_x", 1)
	note.add_theme_constant_override("shadow_offset_y", 2)
	if not compact:
		base.add_child(note)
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
		art_path = "res://assets/backgrounds/gate.png"
	if ResourceLoader.exists(art_path):
		background.texture = load(art_path)
	else:
		background.modulate = Color("f3dfbe")
	screen.add_child(background)
	var wash := ColorRect.new()
	wash.color = Color(0.12, 0.09, 0.1, 0.3)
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
	panel.add_theme_stylebox_override("panel", _panel_style(Color(1, 0.985, 0.94, 0.96), GOLD, 24))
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
	var counter := _label("%d / %d" % [intro_index + 1, slides.size()], 14 if compact else 15, Color("8a6c56"))
	if compact:
		var counter_panel := PanelContainer.new()
		counter_panel.position = Vector2(design.x - 106.0, 16.0)
		counter_panel.size = Vector2(92.0, 36.0)
		var counter_style := StyleBoxFlat.new()
		counter_style.bg_color = Color(0.22, 0.11, 0.09, 0.58)
		counter_style.border_color = Color(1.0, 0.9, 0.68, 0.5)
		counter_style.set_border_width_all(1)
		counter_style.set_corner_radius_all(14)
		counter_panel.add_theme_stylebox_override("panel", counter_style)
		counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		counter.add_theme_color_override("font_color", Color("fff4d8"))
		counter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		counter_panel.add_child(counter)
		screen.add_child(counter_panel)
	else:
		counter.position = Vector2(886.0, 620.0)
		counter.add_theme_color_override("font_shadow_color", Color(1, 1, 1, 0.7))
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
	var packed: PackedScene = load("res://scenes/exploration.tscn")
	world = packed.instantiate()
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
	_show_toast("欢迎回到恶魔城。WASD / 方向键行走，E 互动。", 3.0)


func _reload_world() -> void:
	if world != null:
		world.queue_free()
		world = null
	await get_tree().process_frame
	_instantiate_world()


func _clear_world() -> void:
	if world != null:
		world.queue_free()
		world = null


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
	var bg := ColorRect.new()
	bg.color = Color(0.97, 0.92, 0.82, 0.98)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(bg)
	var panel := PanelContainer.new()
	if compact:
		panel.position = Vector2(20.0, 18.0)
		panel.size = Vector2(design.x - 40.0, design.y - 36.0)
	else:
		panel.position = Vector2(308.0, 176.0)
		panel.size = Vector2(664.0, 368.0)
	panel.add_theme_stylebox_override("panel", _panel_style(CREAM, WINE, 28))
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
	buttons.add_child(retry)
	var title_button := _make_button("回到标题", Callable(self, "_return_to_title"), 18)
	title_button.custom_minimum_size = Vector2(160, 44 if compact else 52)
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
		art = "res://assets/backgrounds/gate.png"
	if ResourceLoader.exists(art):
		bg.texture = load(art)
	else:
		bg.modulate = Color("f6e4c5")
	screen.add_child(bg)
	var dim := ColorRect.new()
	dim.color = Color(0.12, 0.08, 0.08, 0.22)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(dim)
	var box := PanelContainer.new()
	if compact:
		var box_height := minf(190.0, design.y * 0.49)
		box.position = Vector2(12.0, design.y - box_height - 12.0)
		box.size = Vector2(design.x - 24.0, box_height)
	else:
		box.position = Vector2(66.0, 472.0)
		box.size = Vector2(1148.0, 198.0)
	box.add_theme_stylebox_override("panel", _panel_style(Color(1, 0.985, 0.95, 0.97), GOLD, 24))
	screen.add_child(box)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16 if compact else 30)
	margin.add_theme_constant_override("margin_right", 16 if compact else 30)
	margin.add_theme_constant_override("margin_top", 10 if compact else 18)
	margin.add_theme_constant_override("margin_bottom", 10 if compact else 18)
	box.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14 if compact else 24)
	margin.add_child(row)
	var portrait_frame := PanelContainer.new()
	portrait_frame.custom_minimum_size = Vector2(96 if compact else 128, 96 if compact else 128)
	portrait_frame.add_theme_stylebox_override("panel", _panel_style(Color("f2dfbd"), GOLD, 16))
	row.add_child(portrait_frame)
	var portrait := TextureRect.new()
	portrait.name = "Portrait"
	portrait.custom_minimum_size = Vector2(96 if compact else 128, 96 if compact else 128)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait_frame.add_child(portrait)
	var text_column := VBoxContainer.new()
	text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_column)
	var speaker := _label("", 22, WINE)
	speaker.name = "Speaker"
	text_column.add_child(speaker)
	var body := _label("", 21, INK)
	body.name = "Body"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_column.add_child(body)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	text_column.add_child(footer)
	var hint := _label("点击 / Space 继续", 14, Color("8c715c"))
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
	var body := active_overlay.find_child("Body", true, false) as Label
	var portrait := active_overlay.find_child("Portrait", true, false) as TextureRect
	if speaker_label != null:
		speaker_label.text = str(line.get("speaker", ""))
	if body != null:
		body.text = str(line.get("text", ""))
	if portrait != null:
		portrait.texture = _portrait_for(line)
		portrait.modulate = Color(1, 1, 1, 0.95)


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
	bg.color = Color("f8eed9")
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
		panel.position = Vector2(14.0, 12.0)
		panel.size = Vector2(design.x - 28.0, design.y - 24.0)
	else:
		panel.position = Vector2(252.0, 112.0)
		panel.size = Vector2(776.0, 500.0)
	panel.add_theme_stylebox_override("panel", _panel_style(Color(1, 0.985, 0.94, 0.97), GOLD, 30))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20 if compact else 46)
	margin.add_theme_constant_override("margin_right", 20 if compact else 46)
	margin.add_theme_constant_override("margin_top", 14 if compact else 36)
	margin.add_theme_constant_override("margin_bottom", 14 if compact else 34)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8 if compact else 14)
	margin.add_child(column)
	column.add_child(_label("终 章", 16, GOLD))
	column.add_child(_label("血月落尽", 52, WINE))
	var lines: Array = DataDB.story.get("endingLines", [])
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.custom_minimum_size = Vector2(design.x - 68.0, 0.0) if compact else Vector2(680.0, 250.0)
	body.fit_content = false
	body.scroll_active = true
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
	column.add_child(_label(stats_text, 18, Color("6a5140")))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var title_button := _make_button("回到标题", Callable(self, "_return_to_title"), 20)
	title_button.custom_minimum_size = Vector2(170, 44 if compact else 48)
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
	var bg := ColorRect.new()
	bg.color = Color("f8efdc")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(bg)
	var panel := PanelContainer.new()
	if compact:
		panel.position = Vector2(12.0, 12.0)
		panel.size = Vector2(design.x - 24.0, design.y - 24.0)
	else:
		panel.position = Vector2(160.0, 74.0)
		panel.size = Vector2(960.0, 576.0)
	panel.add_theme_stylebox_override("panel", _panel_style(CREAM, GOLD, 26))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18 if compact else 38)
	margin.add_theme_constant_override("margin_right", 18 if compact else 38)
	margin.add_theme_constant_override("margin_top", 12 if compact else 28)
	margin.add_theme_constant_override("margin_bottom", 12 if compact else 24)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7 if compact else 10)
	margin.add_child(column)
	column.add_child(_label("旅途指南", 38, WINE))
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.custom_minimum_size = Vector2(design.x - 60.0, 0.0) if compact else Vector2(880.0, 420.0)
	text.fit_content = false
	text.scroll_active = true
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("normal_font_size", 20)
	text.add_theme_color_override("default_color", INK)
	var room_total := DataDB.rooms.size()
	var hero_total := DataDB.character_order.size()
	text.text = (
		"[b][color=#9f3048]探索[/color][/b]\n"
		+ "WASD / 方向键：在房间内逐格行走；踩进发光门阶即可切换房间。\n"
		+ "E / Space：调查宝箱、商店、祈祷点与 Boss；M：队伍与行囊。\n"
		+ "触屏：左下方向键行走，右下互动按钮，右上菜单。\n"
		+ "房间内每一步都会累积暗雷危险度，安全屋与祈祷点不会触发随机战。\n\n"
		+ "[b][color=#9f3048]战斗[/color][/b]\n"
		+ "回合制，最多 3 名出战成员。1 攻击，2 技能，3 道具，4 防御，5 逃跑。\n"
		+ "A：自动攻击开关。自动模式只会普通攻击，不会消耗技能或道具。\n"
		+ "鼠标和触屏可直接点击指令与目标。\n\n"
		+ "[b][color=#9f3048]成长[/color][/b]\n"
		+ "%d 名圣血源伙伴、%d 个房间、5 位区域首领与德古拉终战。\n" % [
			hero_total,
			room_total
		]
		+ "自动存档保存在 Godot 的 user:// 目录；祈祷点可以休息、保存与传送。\n\n"
		+ "[b][color=#9f3048]制作说明[/color][/b]\n"
		+ "本作为非商业同人重制。原作《恶魔城RPG · 血之召唤加强版》版权归原权利人所有。\n"
		+ "地图来自原作地图数据重制，角色以原创高清日式 RPG 画风重新绘制。"
	)
	column.add_child(text)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var close := _make_button("返回", Callable(self, "_close_overlay"), 18)
	close.custom_minimum_size = Vector2(130, 44)
	buttons.add_child(close)
	_fade_in(screen)


func _show_confirm(title_text: String, message: String, confirm_text: String, on_confirm: Callable) -> void:
	_clear_overlay()
	var screen := _new_screen()
	var compact := UILayout.is_compact(self)
	var design := screen.size
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.08, 0.08, 0.45)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(bg)
	var panel := PanelContainer.new()
	if compact:
		var panel_width := minf(700.0, design.x - 32.0)
		var panel_height := minf(300.0, design.y - 32.0)
		panel.position = Vector2((design.x - panel_width) * 0.5, (design.y - panel_height) * 0.5)
		panel.size = Vector2(panel_width, panel_height)
	else:
		panel.position = Vector2(322.0, 216.0)
		panel.size = Vector2(636.0, 290.0)
	panel.add_theme_stylebox_override("panel", _panel_style(CREAM, GOLD, 24))
	screen.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22 if compact else 34)
	margin.add_theme_constant_override("margin_right", 22 if compact else 34)
	margin.add_theme_constant_override("margin_top", 18 if compact else 28)
	margin.add_theme_constant_override("margin_bottom", 16 if compact else 26)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9 if compact else 14)
	margin.add_child(column)
	column.add_child(_label(title_text, 32, WINE))
	var body := _label(message, 19, INK)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(body)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	var cancel := _make_button("取消", Callable(self, "_close_overlay"), 17)
	cancel.custom_minimum_size = Vector2(110, 44)
	buttons.add_child(cancel)
	var confirm := _make_button(confirm_text, Callable(self, "_confirm_and_close").bind(on_confirm), 18)
	confirm.custom_minimum_size = Vector2(180, 44)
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
	var toast_width := minf(600.0 if not compact else 560.0, design.x - 24.0)
	var canvas := Control.new()
	canvas.name = "ToastCanvas"
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UILayout.apply_design_canvas(canvas, self)
	ui_layer.add_child(canvas)
	var toast := PanelContainer.new()
	toast.position = Vector2((design.x - toast_width) * 0.5, design.y - 76.0)
	toast.size = Vector2(toast_width, 54.0)
	toast.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.95, 0.87, 0.96), GOLD, 18))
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
	return label


func _make_button(text: String, callback: Callable, font_size: int = 18) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", maxi(UILayout.MIN_TITLE_FONT, font_size))
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", WINE)
	button.add_theme_color_override("font_pressed_color", Color("6f1d32"))
	button.add_theme_color_override("font_disabled_color", Color("8b7864"))
	button.add_theme_stylebox_override("normal", _button_style(CREAM, Color("e2c483")))
	button.add_theme_stylebox_override("hover", _button_style(Color("fffdf5"), GOLD))
	button.add_theme_stylebox_override("pressed", _button_style(Color("f4e4c0"), WINE))
	button.add_theme_stylebox_override("disabled", _button_style(Color("ece1d1"), Color("bfae96")))
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(func() -> void: AudioManager.play_sfx("confirm"))
	button.pressed.connect(callback)
	return button


func _panel_style(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0.18, 0.11, 0.08, 0.26)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 5)
	return style


func _button_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style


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
