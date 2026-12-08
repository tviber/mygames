extends Control

signal battle_finished(result: Dictionary)
signal command_submitted
signal result_dismissed

const UILayout = preload("res://scripts/core/ui_layout.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const BattleStageScript := preload("res://scripts/battle/battle_stage.gd")
const BattleFighterScript := preload("res://scripts/battle/battle_fighter.gd")
const BattlePanelScript := preload("res://scripts/battle/battle_panel.gd")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattleFxScript := preload("res://scripts/battle/battle_fx.gd")

const IVORY := UIStyle.TEXT
const PANEL_FILL := UIStyle.GLASS_ELEVATED
const PANEL_FILL_SOFT := UIStyle.GLASS_SOFT
const HONEY := UIStyle.GOLD
const HONEY_LIGHT := UIStyle.GOLD_BRIGHT
const SKY := UIStyle.STEEL
const SKY_LIGHT := UIStyle.STEEL_SOFT
const LEAF := UIStyle.SAGE
const LEAF_LIGHT := UIStyle.SAGE_SOFT
const ROSE := UIStyle.BLOOD
const ROSE_DARK := UIStyle.BLOOD_SOFT
const INK := UIStyle.TEXT
const MUTED := UIStyle.TEXT_MUTED
const CREAM := UIStyle.TEXT

const STATUS_NAMES := BattleRules.STATUS_NAMES
const ELEMENT_NAMES := BattleRules.ELEMENT_NAMES

var encounter_id := ""
var encounter: Dictionary = {}
var options: Dictionary = {}
var area_id := "gate"
var is_boss_encounter := false
var is_scripted_battle := false
var is_scripted_defeat := false
var allies: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var turn_order: Array[String] = []
var active_uid := ""
var round_number := 0
var auto_battle := false
var auto_speed_mode := 0 # 0=OFF, 1=AUTO 1x, 2=AUTO 2x
var phase := "idle"
var finished := false
var result_emitted := false
var result_data: Dictionary = {}

var _configured := false
var _started := false
var _base_pacing := 1.0
var _pacing := 1.0
var _compact := false
var _waiting_for_command := false
var _command_mode := "root"
var _pending_action: Dictionary = {}
var _buffered_command: Dictionary = {}
var _target_candidates: Array[String] = []
var _target_index := 0
var _auto_token := 0
var _result_waiting := false
var _result_timeout_token := 0
var _last_compact_state := false
var _reward_result: Dictionary = {}
var _ui_font: Font = null
var _fx = BattleFxScript.new()
var _ui_scale := 1.0

var _stage: Control
var _backdrop: Control
var _fighter_layer: Control
var _fx_layer: Control
var _flash_overlay: ColorRect
var _ui_layer: Control

var _encounter_panel: PanelContainer
var _encounter_title: Label
var _encounter_subtitle: Label
var _turn_panel: PanelContainer
var _turn_title: Label
var _turn_row: HBoxContainer
var _auto_button: Button
var _log_panel: PanelContainer
var _log_label: RichTextLabel
var _command_panel: PanelContainer
var _command_title: Label
var _command_box: VBoxContainer
var _command_notice: Label
var _party_cards: Array[Dictionary] = []
var _log_history: Array[String] = []

var _intro_overlay: Control
var _intro_panel: PanelContainer
var _intro_kicker: Label
var _intro_title: Label
var _intro_subtitle: Label
var _result_overlay: Control
var _result_panel: PanelContainer
var _result_kicker: Label
var _result_title: Label
var _result_subtitle: Label
var _result_body: RichTextLabel
var _result_continue: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	resized.connect(_on_resized)
	set_process_unhandled_input(true)
	if not _configured and get_tree().current_scene == self:
		setup("gate-patrol")
	elif _configured and not _started:
		_begin_battle()


func setup(next_encounter_id: String, setup_options: Dictionary = {}) -> void:
	if _configured:
		return
	_configured = true
	encounter_id = next_encounter_id
	options = setup_options.duplicate(true)
	_base_pacing = clampf(float(options.get("pacing", 1.0)), 0.05, 4.0)
	_pacing = _base_pacing
	if is_node_ready():
		_begin_battle()


func _begin_battle() -> void:
	if _started:
		return
	_started = true
	_load_encounter()
	_setup_theme()
	_compact = _should_use_compact_layout()
	_ui_scale = _layout_scale_for_mode()
	_build_combatants()
	_build_interface()
	_build_fighters()
	_last_compact_state = _compact
	_layout_ui()
	_refresh_ui()
	call_deferred("_start_battle_sequence")


func _load_encounter() -> void:
	encounter = DataDB.encounters.get(encounter_id, {})
	is_boss_encounter = bool(encounter.get("boss", false))
	var background_path := str(encounter.get("bg", ""))
	var background_file := background_path.get_file().get_basename()
	area_id = background_file.trim_prefix("bg-")
	if area_id.is_empty() or not DataDB.areas.has(area_id):
		area_id = "gate"
	if options.has("area"):
		area_id = str(options["area"])
	auto_battle = bool(options.get("auto_battle", false))
	auto_speed_mode = 1 if auto_battle else 0
	_pacing = _base_pacing * (0.5 if auto_speed_mode == 2 else 1.0)
	is_scripted_defeat = bool(options.get("scripted_defeat", false))
	is_scripted_battle = is_scripted_defeat or options.has("party_override")


func _setup_theme() -> void:
	_ui_font = UIStyle.get_body_font()
	theme = UIStyle.make_theme()


func _load_ui_font() -> Font:
	return UIStyle.get_body_font()


func _build_interface() -> void:
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_stage)

	_backdrop = BattleStageScript.new()
	_backdrop.name = "BrightStage"
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(_backdrop)
	var background_path := str(options.get("background", ""))
	if background_path.is_empty():
		background_path = DataDB.battle_background(area_id)
	_backdrop.setup(area_id, background_path)

	var stage_scrim := ColorRect.new()
	stage_scrim.name = "StageScrim"
	stage_scrim.color = Color(0.02, 0.014, 0.03, 0.28)
	stage_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(stage_scrim)

	_fighter_layer = Control.new()
	_fighter_layer.name = "Fighters"
	_fighter_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(_fighter_layer)

	_fx_layer = Control.new()
	_fx_layer.name = "Effects"
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(_fx_layer)

	_flash_overlay = ColorRect.new()
	_flash_overlay.name = "Flash"
	_flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_overlay.color = Color(1.0, 0.93, 0.66, 0.0)
	_flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(_flash_overlay)
	_fx.bind(self, _stage, _fx_layer, _flash_overlay)

	_ui_layer = Control.new()
	_ui_layer.name = "HUD"
	_ui_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_ui_layer)

	_build_header()
	_build_log_panel()
	_build_command_panel()
	_build_party_cards()
	_build_intro_overlay()
	_build_result_overlay()
	_update_auto_button()


func _build_header() -> void:
	_encounter_panel = _make_panel("EncounterPanel", Color.TRANSPARENT, Color.TRANSPARENT, 14, 2.0, false)
	_ui_layer.add_child(_encounter_panel)
	var encounter_box := VBoxContainer.new()
	encounter_box.add_theme_constant_override("separation", 0)
	_encounter_panel.add_child(encounter_box)
	_encounter_title = _make_label("遭遇", 26, UIStyle.TEXT)
	_encounter_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_encounter_title.add_theme_font_override("font", UIStyle.get_heading_font())
	_encounter_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_encounter_title.add_theme_constant_override("shadow_offset_y", 2)
	encounter_box.add_child(_encounter_title)
	_encounter_subtitle = _make_label("", 16, MUTED)
	_encounter_subtitle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	encounter_box.add_child(_encounter_subtitle)

	_turn_panel = _make_panel("TurnPanel", Color.TRANSPARENT, Color.TRANSPARENT, 12, 1.0, false)
	_ui_layer.add_child(_turn_panel)
	var turn_root := HBoxContainer.new()
	turn_root.add_theme_constant_override("separation", 6)
	_turn_panel.add_child(turn_root)
	_turn_title = _make_label("行动顺序", 14, MUTED)
	_turn_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	turn_root.add_child(_turn_title)
	_turn_row = HBoxContainer.new()
	_turn_row.add_theme_constant_override("separation", 5)
	_turn_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	turn_root.add_child(_turn_row)

	_auto_button = Button.new()
	_auto_button.name = "AutoBattleButton"
	_auto_button.text = "AUTO  OFF"
	_auto_button.focus_mode = Control.FOCUS_ALL
	_auto_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_auto_button.add_theme_color_override("font_color", MUTED)
	_auto_button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT)
	_auto_button.add_theme_color_override("font_pressed_color", UIStyle.GOLD)
	_auto_button.add_theme_color_override("font_disabled_color", UIStyle.TEXT_DIM)
	_auto_button.add_theme_stylebox_override("normal", UIStyle.touch_style(
		Color(1, 1, 1, 0.035), Color.TRANSPARENT, 16
	))
	_auto_button.add_theme_stylebox_override("hover", UIStyle.touch_style(
		Color(1, 1, 1, 0.075), Color.TRANSPARENT, 16
	))
	_auto_button.add_theme_stylebox_override("pressed", UIStyle.touch_style(
		Color(0.874, 0.741, 0.510, 0.15), Color.TRANSPARENT, 16
	))
	_auto_button.add_theme_stylebox_override("focus", UIStyle.focus_style())
	_auto_button.pressed.connect(_toggle_auto_battle)
	_ui_layer.add_child(_auto_button)

	_encounter_title.text = str(encounter.get("name", "遭遇战"))
	_encounter_subtitle.text = str(encounter.get("subtitle", "敌人挡住了去路。"))


func _build_log_panel() -> void:
	_log_panel = _make_panel("BattleLogPanel", Color(UIStyle.BG, 0.36), Color.TRANSPARENT, 16, 6.0, false)
	_ui_layer.add_child(_log_panel)
	var log_box := VBoxContainer.new()
	log_box.add_theme_constant_override("separation", 0)
	_log_panel.add_child(log_box)
	_log_label = RichTextLabel.new()
	_log_label.name = "LogText"
	_log_label.bbcode_enabled = true
	_log_label.fit_content = false
	_log_label.scroll_active = true
	_log_label.scroll_following = true
	_log_label.selection_enabled = false
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_label.add_theme_color_override("default_color", UIStyle.TEXT_MUTED)
	_log_label.add_theme_font_size_override("normal_font_size", 16)
	_log_label.add_theme_font_size_override("italics_font_size", 16)
	_log_label.add_theme_font_size_override("bold_font_size", 16)
	log_box.add_child(_log_label)


func _build_command_panel() -> void:
	_command_panel = _make_panel("CommandPanel", Color(UIStyle.BG, 0.80), Color.TRANSPARENT, 16, 8.0, true)
	_ui_layer.add_child(_command_panel)
	var command_root := VBoxContainer.new()
	command_root.add_theme_constant_override("separation", 4)
	_command_panel.add_child(command_root)
	var command_header := HBoxContainer.new()
	command_header.add_theme_constant_override("separation", 8)
	command_root.add_child(command_header)
	_command_title = _make_label("行动", 16, UIStyle.GOLD)
	command_header.add_child(_command_title)
	_command_box = VBoxContainer.new()
	_command_box.add_theme_constant_override("separation", 3)
	_command_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	command_root.add_child(_command_box)
	_command_notice = _make_label("", 14, MUTED)
	_command_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_command_notice.max_lines_visible = 2
	_command_notice.visible = false
	command_root.add_child(_command_notice)


func _build_party_cards() -> void:
	_party_cards.clear()


func _make_stat_row(prefix: String, color: Color) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var tag := _make_label(prefix, 13, color)
	tag.custom_minimum_size = Vector2(28.0, 0.0)
	row.add_child(tag)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = 1.0
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(0.0, 6.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color(1, 1, 1, 0.08)
	background.set_corner_radius_all(5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	var value := _make_label("", 14, MUTED)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.custom_minimum_size = Vector2(64.0, 0.0)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value)
	return {"row": row, "bar": bar, "value": value, "tag": tag}


func _build_intro_overlay() -> void:
	_intro_overlay = Control.new()
	_intro_overlay.name = "IntroOverlay"
	_intro_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_intro_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_intro_overlay.visible = false
	_ui_layer.add_child(_intro_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.012, 0.03, 0.44)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_intro_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_intro_overlay.add_child(center)
	_intro_panel = _make_panel("IntroPanel", UIStyle.GLASS_ELEVATED, Color.TRANSPARENT, 18, 18.0, true)
	_intro_panel.custom_minimum_size = Vector2(560.0, 150.0)
	center.add_child(_intro_panel)
	var intro_box := VBoxContainer.new()
	intro_box.alignment = BoxContainer.ALIGNMENT_CENTER
	intro_box.add_theme_constant_override("separation", 4)
	_intro_panel.add_child(intro_box)
	_intro_kicker = _make_label("", 16, ROSE)
	_intro_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_box.add_child(_intro_kicker)
	_intro_title = _make_label("", 36, INK)
	_intro_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_box.add_child(_intro_title)
	_intro_subtitle = _make_label("", 18, MUTED)
	_intro_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro_box.add_child(_intro_subtitle)


func _build_result_overlay() -> void:
	_result_overlay = Control.new()
	_result_overlay.name = "ResultOverlay"
	_result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_result_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_overlay.visible = false
	_ui_layer.add_child(_result_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.012, 0.03, 0.58)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_overlay.add_child(center)
	_result_panel = _make_panel("ResultPanel", UIStyle.GLASS_ELEVATED, Color.TRANSPARENT, 18, 16.0, true)
	_result_panel.custom_minimum_size = Vector2(680.0, 430.0)
	center.add_child(_result_panel)
	var result_box := VBoxContainer.new()
	result_box.add_theme_constant_override("separation", 6)
	_result_panel.add_child(result_box)
	_result_kicker = _make_label("", 16, SKY.darkened(0.3))
	_result_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(_result_kicker)
	_result_title = _make_label("", 34, INK)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(_result_title)
	_result_subtitle = _make_label("", 17, MUTED)
	_result_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(_result_subtitle)
	var divider := HSeparator.new()
	divider.add_theme_color_override("separator", Color(1, 1, 1, 0.08))
	result_box.add_child(divider)
	_result_body = RichTextLabel.new()
	_result_body.bbcode_enabled = true
	_result_body.scroll_active = true
	_result_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_body.add_theme_color_override("default_color", INK)
	_result_body.add_theme_font_size_override("normal_font_size", 19)
	_result_body.add_theme_font_size_override("bold_font_size", 19)
	result_box.add_child(_result_body)
	_result_continue = _make_button("继续", HONEY)
	_result_continue.custom_minimum_size = Vector2(0.0, _px(48.0, 48.0))
	_result_continue.pressed.connect(_dismiss_result)
	result_box.add_child(_result_continue)


func _build_combatants() -> void:
	allies.clear()
	enemies.clear()
	var override_value: Variant = options.get("party_override", [])
	var override_entries: Array = override_value if override_value is Array else []
	var party_entries: Array = []
	if not override_entries.is_empty():
		for raw_entry in override_entries.slice(0, 3):
			if raw_entry is Dictionary:
				var entry: Dictionary = raw_entry
				var hid := str(entry.get("id", ""))
				if DataDB.characters.has(hid):
					party_entries.append({"id": hid, "level": int(entry.get("level", 20)), "override": true})
			else:
				var hid := str(raw_entry)
				if DataDB.characters.has(hid):
					party_entries.append({"id": hid, "level": 20, "override": true})
	else:
		var party_ids: Array = GameState.active_party.slice(0, 3)
		if party_ids.is_empty():
			party_ids = GameState.party.keys().slice(0, 3)
		for raw_id in party_ids:
			var hid := str(raw_id)
			if GameState.party.has(hid):
				party_entries.append({"id": hid, "override": false})
	for entry_dict in party_entries:
		var hero_id := str(entry_dict.get("id", ""))
		var is_override := bool(entry_dict.get("override", false))
		var hero: Dictionary = GameState.new_hero_state(hero_id, int(entry_dict.get("level", 20))) if is_override else GameState.party[hero_id]
		var hero_def: Dictionary = DataDB.characters.get(hero_id, {})
		var stats: Dictionary = GameState.effective_hero_stats_for(hero_id, hero) if is_override else GameState.effective_hero_stats(hero_id)
		var max_hp := maxi(1, int(stats.get("hp", 1)))
		var max_mp := maxi(0, int(stats.get("mp", 0)))
		var hp := clampi(int(hero.get("hp", max_hp)), 0, max_hp)
		var mp := clampi(int(hero.get("mp", max_mp)), 0, max_mp)
		if not is_override:
			hero["hp"] = hp
			hero["mp"] = mp
		allies.append({
			"kind": "ally",
			"uid": "ally-" + hero_id,
			"id": hero_id,
			"name": str(hero_def.get("name", hero_id)),
			"level": int(hero.get("level", 1)),
			"hp": hp,
			"max_hp": max_hp,
			"mp": mp,
			"max_mp": max_mp,
			"atk": int(stats.get("atk", 0)),
			"def": int(stats.get("def", 0)),
			"mag": int(stats.get("mag", 0)),
			"mdef": int(stats.get("mdef", stats.get("def", 0))),
			"spd": int(stats.get("spd", 0)),
			"luck": int(stats.get("luck", 0)),
			"crit_bonus": int(stats.get("crit_bonus", 0)),
			"dodge_bonus": int(stats.get("dodge_bonus", 0)),
			"flee_bonus": int(stats.get("flee_bonus", 0)),
			"statuses": {},
			"guarding": false,
			"color": str(hero_def.get("color", "#68b7df")),
			"view": null,
		})

	var enemy_ids: Array = encounter.get("enemies", [])
	var totals: Dictionary = {}
	for raw_enemy_id in enemy_ids:
		var id := str(raw_enemy_id)
		totals[id] = int(totals.get(id, 0)) + 1
	var seen: Dictionary = {}
	var suffixes := ["甲", "乙", "丙", "丁"]
	for index in range(enemy_ids.size()):
		var enemy_id := str(enemy_ids[index])
		var enemy_def: Dictionary = DataDB.enemies.get(enemy_id, {})
		if enemy_def.is_empty():
			continue
		var count := int(seen.get(enemy_id, 0))
		seen[enemy_id] = count + 1
		var suffix := ""
		if int(totals.get(enemy_id, 0)) > 1:
			suffix = " " + str(suffixes[mini(count, suffixes.size() - 1)])
		var enemy_name := str(enemy_def.get("name", enemy_id))
		var enemy_max_hp := maxi(1, int(enemy_def.get("hp", 1)))
		enemies.append({
			"kind": "enemy",
			"uid": "enemy-%d-%s" % [index, enemy_id],
			"id": enemy_id,
			"name": enemy_name + suffix,
			"level": int(enemy_def.get("level", 1)),
			"hp": enemy_max_hp,
			"max_hp": enemy_max_hp,
			"mp": 0,
			"max_mp": 0,
			"atk": int(enemy_def.get("atk", 0)),
			"def": int(enemy_def.get("def", 0)),
			"mag": int(enemy_def.get("mag", 0)),
			"mdef": int(enemy_def.get("mdef", enemy_def.get("def", 0))),
			"spd": int(enemy_def.get("spd", 0)),
			"luck": int(enemy_def.get("luck", 0)),
			"statuses": {},
			"guarding": false,
			"boss": bool(enemy_def.get("boss", false)),
			"xp": int(enemy_def.get("xp", enemy_def.get("exp", 0))),
			"gold": int(enemy_def.get("gold", 0)),
			"moves": enemy_def.get("moves", []),
			"definition": enemy_def,
			"color": _enemy_color(enemy_id),
			"view": null,
		})


func _build_fighters() -> void:
	for ally in allies:
		var hero_id := str(ally.get("id", ""))
		var hero_def: Dictionary = DataDB.characters.get(hero_id, {})
		var fighter := BattleFighterScript.new()
		fighter.name = "Hero_" + hero_id
		fighter.setup({
			"uid": str(ally.get("uid", "")),
			"kind": "ally",
			"name": str(ally.get("name", hero_id)),
			"level": int(ally.get("level", 1)),
			"character_id": hero_id,
			"color": str(hero_def.get("color", "#68b7df")),
			"manifest": DataDB.character_battle_frames(hero_id),
			"portrait_path": "res://assets/characters/%s/portrait.png" % hero_id,
			"show_plate": true,
		})
		fighter.clicked.connect(_on_fighter_clicked)
		_fighter_layer.add_child(fighter)
		ally["view"] = fighter

	for enemy in enemies:
		var enemy_id := str(enemy.get("id", ""))
		var fighter := BattleFighterScript.new()
		fighter.name = "Enemy_" + str(enemy.get("uid", enemy_id))
		fighter.setup({
			"uid": str(enemy.get("uid", "")),
			"kind": "enemy",
			"name": str(enemy.get("name", enemy_id)),
			"level": int(enemy.get("level", 1)),
			"enemy_id": enemy_id,
			"color": str(enemy.get("color", "#d96a7b")),
			"portrait_path": DataDB.enemy_art(enemy_id),
			"show_plate": true,
			"boss": bool(enemy.get("boss", false)),
		})
		fighter.clicked.connect(_on_fighter_clicked)
		_fighter_layer.add_child(fighter)
		enemy["view"] = fighter


func _enemy_color(enemy_id: String) -> String:
	return BattleRules.enemy_color(enemy_id)


func _make_panel(panel_name: String, fill: Color, border: Color, radius: int, padding: float, shadow: bool) -> PanelContainer:
	var panel := BattlePanelScript.new()
	panel.name = panel_name
	panel.clip_contents = true
	panel.configure(fill, border, radius, padding, shadow)
	return panel


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	font_size = maxi(font_size, 13 if font_size <= 13 else 17)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font_size >= 26:
		label.add_theme_font_override("font", UIStyle.get_heading_font())
	return label


func _make_button(text: String, accent_color: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", _font_size(20, 20))
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", UIStyle.GOLD)
	button.add_theme_color_override("font_disabled_color", UIStyle.TEXT_DIM)
	button.add_theme_font_override("font", UIStyle.get_heading_font())
	button.add_theme_stylebox_override("normal", UIStyle.button_style(UIStyle.ROW_PRIMARY, Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("hover", UIStyle.button_style(Color(1, 1, 1, 0.09), Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("pressed", UIStyle.button_style(Color(0.874, 0.741, 0.510, 0.18), Color.TRANSPARENT, 14))
	button.add_theme_stylebox_override("focus", UIStyle.focus_style())
	button.add_theme_stylebox_override("disabled", UIStyle.button_style(Color(1, 1, 1, 0.025), Color.TRANSPARENT, 14))
	return button


func _button_style(fill: Color, _border: Color, radius: int) -> StyleBoxFlat:
	return UIStyle.button_style(fill, Color.TRANSPARENT, radius)


func _set_notice(text_value: String) -> void:
	if _command_notice == null:
		return
	_command_notice.text = text_value
	_command_notice.visible = not text_value.is_empty()


func _update_auto_button() -> void:
	if _auto_button == null:
		return
	var label_text := "AUTO  OFF"
	var font_col := MUTED
	var fill_col := Color(0.06, 0.05, 0.09, 0.78)
	var border_col := Color(UIStyle.GOLD, 0.28)
	if auto_speed_mode == 1:
		label_text = "AUTO  1x"
		font_col = UIStyle.GOLD
		fill_col = Color(0.14, 0.11, 0.08, 0.88)
		border_col = Color(UIStyle.GOLD, 0.65)
	elif auto_speed_mode == 2:
		label_text = "AUTO  2x"
		font_col = UIStyle.GOLD_BRIGHT
		fill_col = Color(0.20, 0.14, 0.08, 0.92)
		border_col = UIStyle.GOLD_BRIGHT
	_auto_button.text = label_text
	_auto_button.add_theme_color_override("font_color", font_col)
	_auto_button.add_theme_color_override("font_hover_color", UIStyle.GOLD_BRIGHT if auto_battle else UIStyle.TEXT)
	_auto_button.add_theme_font_size_override("font_size", _physical_font_size(14, 14))
	var style := StyleBoxFlat.new()
	style.bg_color = fill_col
	style.border_color = border_col
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.anti_aliasing = true
	_auto_button.add_theme_stylebox_override("normal", style)


func _layout_ui() -> void:
	if _stage == null:
		return
	var view_size := size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	var scale := _ui_scale if _compact else 1.0
	var design_size := view_size / scale
	var margin := 8.0 if _compact else 18.0
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _compact:
		_encounter_panel.configure(Color.TRANSPARENT, Color.TRANSPARENT, roundi(14.0 * scale), 2.0 * scale, false)
		_turn_panel.configure(Color.TRANSPARENT, Color.TRANSPARENT, roundi(14.0 * scale), 1.0 * scale, false)
		_log_panel.configure(Color(UIStyle.BG, 0.36), Color.TRANSPARENT, roundi(16.0 * scale), 6.0 * scale, false)
		_command_panel.configure(Color(UIStyle.BG, 0.78), Color.TRANSPARENT, roundi(16.0 * scale), 5.0 * scale, true)
	else:
		_encounter_panel.configure(Color.TRANSPARENT, Color.TRANSPARENT, 14, 2.0, false)
		_turn_panel.configure(Color.TRANSPARENT, Color.TRANSPARENT, 14, 1.0, false)
		_log_panel.configure(Color(UIStyle.BG, 0.36), Color.TRANSPARENT, 16, 6.0, false)
		_command_panel.configure(Color(UIStyle.BG, 0.82), Color.TRANSPARENT, 16, 8.0, true)

	if _compact:
		_encounter_panel.position = Vector2(margin, 6.0) * scale
		_encounter_panel.size = Vector2(240.0, 58.0) * scale
		_auto_button.position = Vector2(design_size.x - margin - 112.0, 8.0) * scale
		_auto_button.size = Vector2(112.0, 44.0) * scale
		var turn_x := margin + 248.0
		_turn_panel.position = Vector2(turn_x, 6.0) * scale
		var turn_width := maxf(250.0, design_size.x - turn_x - margin - 118.0)
		_turn_panel.size = Vector2(turn_width, 48.0) * scale
		_turn_title.visible = false
		_turn_row.add_theme_constant_override("separation", roundi(_px(4.0, 5.0)))
		_log_panel.position = Vector2(margin, 92.0) * scale
		_log_panel.size = Vector2(240.0, 84.0) * scale
		_layout_command_panel()
	else:
		_encounter_panel.position = Vector2(margin, 12.0)
		_encounter_panel.size = Vector2(330.0, 60.0)
		_auto_button.position = Vector2(view_size.x - margin - 126.0, 14.0)
		_auto_button.size = Vector2(126.0, 44.0)
		_turn_panel.position = Vector2(404.0, 12.0)
		_turn_panel.size = Vector2(maxf(340.0, _auto_button.position.x - 420.0), 46.0)
		_turn_title.visible = true
		_turn_row.add_theme_constant_override("separation", 5)
		_log_panel.position = Vector2(margin, 92.0)
		_log_panel.size = Vector2(300.0, 92.0)
		_layout_command_panel()

	_intro_panel.custom_minimum_size = Vector2(minf(760.0, design_size.x - 24.0) * scale, minf(180.0, design_size.y - 24.0) * scale) if _compact else Vector2(620.0, 170.0)
	_result_panel.custom_minimum_size = Vector2(minf(792.0, design_size.x - 24.0) * scale, minf(352.0, design_size.y - 24.0) * scale) if _compact else Vector2(760.0, 470.0)

	_apply_responsive_fonts()
	_layout_fighters(view_size)
	if not turn_order.is_empty():
		_refresh_turn_chips()
	for ally in allies:
		var view: Control = ally.get("view", null)
		if view != null:
			view.set_compact(_compact, _ui_scale)
	for enemy in enemies:
		var view: Control = enemy.get("view", null)
		if view != null:
			view.set_compact(_compact, _ui_scale)
	if _waiting_for_command:
		_refresh_command_menu()


func _apply_responsive_fonts() -> void:
	if _encounter_title == null:
		return
	_encounter_title.add_theme_font_size_override("font_size", _font_size(24, 26))
	_encounter_subtitle.add_theme_font_size_override("font_size", _font_size(17, 18))
	_turn_title.add_theme_font_size_override("font_size", 15)
	_command_title.add_theme_font_size_override("font_size", _font_size(17, 17))
	_command_notice.add_theme_font_size_override("font_size", _font_size(15, 16))
	_command_notice.max_lines_visible = 1 if _compact else 2
	_log_label.add_theme_font_size_override("normal_font_size", _font_size(16, 16))
	_log_label.add_theme_font_size_override("italics_font_size", _font_size(16, 16))
	_log_label.add_theme_font_size_override("bold_font_size", _font_size(16, 16))
	_intro_kicker.add_theme_font_size_override("font_size", _font_size(18, 16))
	_intro_title.add_theme_font_size_override("font_size", _font_size(32, 38))
	_intro_subtitle.add_theme_font_size_override("font_size", _font_size(17, 18))
	_result_kicker.add_theme_font_size_override("font_size", _font_size(18, 16))
	_result_title.add_theme_font_size_override("font_size", _font_size(32, 36))
	_result_subtitle.add_theme_font_size_override("font_size", _font_size(17, 18))
	_result_body.add_theme_font_size_override("normal_font_size", _font_size(18, 19))
	_result_body.add_theme_font_size_override("bold_font_size", _font_size(18, 19))
	_result_continue.add_theme_font_size_override("font_size", _font_size(20, 20))
	for card_data in _party_cards:
		var name_label: Label = card_data["name"]
		var level_label: Label = card_data["level"]
		var hp_text: Label = card_data["hp_text"]
		var mp_text: Label = card_data["mp_text"]
		var status_label: Label = card_data["status"]
		name_label.add_theme_font_size_override("font_size", _font_size(18, 18))
		level_label.add_theme_font_size_override("font_size", _font_size(15, 15))
		hp_text.add_theme_font_size_override("font_size", _font_size(15, 15))
		mp_text.add_theme_font_size_override("font_size", _font_size(15, 15))
		status_label.add_theme_font_size_override("font_size", _font_size(15, 15))
		var hp_bar: ProgressBar = card_data["hp"]
		var mp_bar: ProgressBar = card_data["mp"]
		var tag_hp: Label = card_data["hp_tag"]
		var tag_mp: Label = card_data["mp_tag"]
		tag_hp.add_theme_font_size_override("font_size", _font_size(15, 15))
		tag_mp.add_theme_font_size_override("font_size", _font_size(15, 15))
		hp_bar.custom_minimum_size.y = 6.0
		mp_bar.custom_minimum_size.y = 6.0
	_update_auto_button()


func _layout_fighters(view_size: Vector2) -> void:
	if _compact:
		_layout_compact_fighters()
		return
	var enemy_positions: Array[Vector2] = [
		Vector2(55.0, 278.0),
		Vector2(240.0, 238.0),
		Vector2(425.0, 286.0),
	]
	var enemy_sizes: Array[Vector2] = [
		Vector2(178.0, 242.0),
		Vector2(188.0, 258.0),
		Vector2(178.0, 242.0),
	]
	if enemies.size() == 2:
		enemy_positions = [Vector2(130.0, 270.0), Vector2(350.0, 236.0)]
		enemy_sizes = [Vector2(215.0, 260.0), Vector2(225.0, 275.0)]
	elif enemies.size() == 1:
		enemy_positions = [Vector2(300.0, 222.0)]
		enemy_sizes = [Vector2(270.0, 300.0)]

	var ally_positions: Array[Vector2] = [
		Vector2(675.0, 300.0),
		Vector2(860.0, 274.0),
		Vector2(1045.0, 312.0),
	]
	var ally_sizes: Array[Vector2] = [
		Vector2(205.0, 238.0),
		Vector2(205.0, 238.0),
		Vector2(205.0, 238.0),
	]
	if allies.size() == 2:
		ally_positions = [Vector2(760.0, 304.0), Vector2(955.0, 278.0)]
	elif allies.size() == 1:
		ally_positions = [Vector2(825.0, 294.0)]

	for index in range(enemies.size()):
		var view: Control = enemies[index].get("view", null)
		if view != null:
			view.position = enemy_positions[mini(index, enemy_positions.size() - 1)]
			view.size = enemy_sizes[mini(index, enemy_sizes.size() - 1)]
	for index in range(allies.size()):
		var view: Control = allies[index].get("view", null)
		if view != null:
			view.position = ally_positions[mini(index, ally_positions.size() - 1)]
			view.size = ally_sizes[mini(index, ally_sizes.size() - 1)]


func _layout_compact_fighters() -> void:
	var scale := _ui_scale
	var enemy_positions: Array[Vector2] = [
		Vector2(312.0, 96.0),
		Vector2(414.0, 76.0),
		Vector2(516.0, 96.0),
	]
	var enemy_sizes: Array[Vector2] = [
		Vector2(94.0, 120.0),
		Vector2(102.0, 130.0),
		Vector2(94.0, 120.0),
	]
	if enemies.size() == 2:
		enemy_positions = [Vector2(320.0, 90.0), Vector2(485.0, 64.0)]
		enemy_sizes = [Vector2(138.0, 166.0), Vector2(150.0, 180.0)]
	elif enemies.size() == 1:
		enemy_positions = [Vector2(340.0, 48.0)]
		enemy_sizes = [Vector2(240.0, 220.0)]

	var ally_positions: Array[Vector2] = [
		Vector2(570.0, 132.0),
		Vector2(650.0, 114.0),
		Vector2(730.0, 132.0),
	]
	var ally_size := Vector2(102.0, 116.0)
	if allies.size() == 2:
		ally_positions = [Vector2(620.0, 132.0), Vector2(720.0, 114.0)]
	elif allies.size() == 1:
		ally_positions = [Vector2(700.0, 118.0)]

	for index in range(enemies.size()):
		var view: Control = enemies[index].get("view", null)
		if view != null:
			view.position = enemy_positions[mini(index, enemy_positions.size() - 1)] * scale
			view.size = enemy_sizes[mini(index, enemy_sizes.size() - 1)] * scale
	for index in range(allies.size()):
		var view: Control = allies[index].get("view", null)
		if view != null:
			view.position = ally_positions[mini(index, ally_positions.size() - 1)] * scale
			view.size = ally_size * scale


func _on_resized() -> void:
	if _stage == null:
		return
	var next_compact := _should_use_compact_layout()
	var next_scale := _layout_scale_for_mode()
	if next_compact != _compact or not is_equal_approx(next_scale, _ui_scale):
		_compact = next_compact
		_ui_scale = next_scale
		_last_compact_state = next_compact
	_layout_ui()


func _should_use_compact_layout() -> bool:
	return UILayout.is_compact(self)


func _layout_scale_for_mode() -> float:
	if not _compact:
		return 1.0
	return UILayout.design_scale(self)


func _font_size(desktop_size: int, compact_size: int) -> int:
	if not _compact:
		return maxi(UILayout.MIN_BODY_FONT, desktop_size)
	return maxi(UILayout.MIN_BODY_FONT, ceili(float(compact_size) * _ui_scale))


func _physical_font_size(desktop_size: int, compact_size: int) -> int:
	if not _compact:
		return desktop_size
	return maxi(1, ceili(float(compact_size) * _ui_scale))


func _px(compact_value: float, desktop_value: float) -> float:
	if not _compact:
		return desktop_value
	return compact_value * _ui_scale


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _start_battle_sequence() -> void:
	await get_tree().process_frame
	if encounter.is_empty() or enemies.is_empty() or allies.is_empty():
		var reason := "无法载入战斗数据。"
		if encounter.is_empty():
			reason = "未知遭遇：%s" % encounter_id
		elif allies.is_empty():
			reason = "当前没有可以出战的同伴。"
		_log(reason, "bad")
		await _delay(0.5)
		await _complete_defeat(reason)
		return
	_log("遭遇「%s」。" % str(encounter.get("name", encounter_id)), "system")
	var intro_subtitle := str(encounter.get("subtitle", ""))
	if not intro_subtitle.is_empty():
		_log(intro_subtitle, "normal")
	_refresh_ui()
	await _play_intro()
	await _run_battle()


func _play_intro() -> void:
	_intro_kicker.text = "强敌来袭" if is_boss_encounter else "遭遇战"
	_intro_kicker.add_theme_color_override("font_color", ROSE if is_boss_encounter else SKY.darkened(0.3))
	_intro_title.text = str(encounter.get("name", encounter_id))
	_intro_subtitle.text = str(encounter.get("subtitle", "敌人挡住了去路。"))
	_intro_panel.configure(
		Color(0.30, 0.08, 0.13, 0.88) if is_boss_encounter else UIStyle.GLASS_ELEVATED,
		Color.TRANSPARENT,
		roundi(_px(20.0, 20.0)),
		_px(14.0, 18.0),
		true
	)
	_intro_overlay.visible = true
	_intro_overlay.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_intro_panel.scale = Vector2(0.88, 0.88)
	_intro_panel.pivot_offset = _intro_panel.size * 0.5
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(_intro_overlay, "modulate", Color.WHITE, 0.2 * _pacing)
	tween.tween_property(_intro_panel, "scale", Vector2.ONE, 0.26 * _pacing).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if is_boss_encounter:
		_flash_screen(Color(1.0, 0.66, 0.7, 0.34), 0.45)
		_shake_stage(6.0)
		_log("强敌的威压让空气变得沉重。", "critical")
	await _delay(1.15 if is_boss_encounter else 0.82)
	var fade: Tween = create_tween()
	fade.tween_property(_intro_overlay, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.22 * _pacing)
	await _delay(0.24)
	_intro_overlay.visible = false
	_intro_overlay.modulate = Color.WHITE


func _run_battle() -> void:
	round_number = 1
	while not finished:
		turn_order = _build_turn_order()
		_refresh_turn_chips()
		_log("第 %d 回合" % round_number, "system")
		_refresh_ui()
		await _delay(0.24)
		for uid in turn_order:
			if finished:
				break
			var unit := _unit_by_uid(uid)
			if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
				continue
			active_uid = uid
			phase = "turn"
			_set_active_views()
			_refresh_ui()
			await _tick_turn_start(unit)
			_check_outcome()
			if finished:
				break
			if int(unit.get("hp", 0)) <= 0:
				continue
			if str(unit.get("kind", "")) == "ally":
				var command := await _wait_for_command()
				if finished:
					break
				await _perform_ally_command(unit, command)
			else:
				_set_notice("")
				_refresh_command_menu()
				await _delay(0.42)
				await _perform_enemy_turn(unit)
			_check_outcome()
			_sync_allies_to_state()
			_refresh_ui()
			if not finished:
				await _delay(0.16)
		if finished:
			break
		round_number += 1
		active_uid = ""
		_set_active_views()
		await _delay(0.12)


func _build_turn_order() -> Array[String]:
	var entries: Array[Dictionary] = []
	for unit in _all_units():
		if int(unit.get("hp", 0)) <= 0:
			continue
		entries.append({
			"uid": str(unit.get("uid", "")),
			"speed": _effective_spd(unit) + randf_range(0.0, 4.0),
		})
	entries.sort_custom(_sort_speed_desc)
	var order: Array[String] = []
	for entry in entries:
		order.append(str(entry.get("uid", "")))
	return order


func _sort_speed_desc(a: Dictionary, b: Dictionary) -> bool:
	return float(a.get("speed", 0.0)) > float(b.get("speed", 0.0))


func _all_units() -> Array[Dictionary]:
	var units: Array[Dictionary] = []
	units.append_array(allies)
	units.append_array(enemies)
	return units


func _living_allies() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in allies:
		if int(unit.get("hp", 0)) > 0:
			result.append(unit)
	return result


func _living_enemies() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in enemies:
		if int(unit.get("hp", 0)) > 0:
			result.append(unit)
	return result


func _unit_by_uid(uid: String) -> Dictionary:
	for unit in allies:
		if str(unit.get("uid", "")) == uid:
			return unit
	for unit in enemies:
		if str(unit.get("uid", "")) == uid:
			return unit
	return {}


func _active_ally() -> Dictionary:
	var unit := _unit_by_uid(active_uid)
	if str(unit.get("kind", "")) == "ally":
		return unit
	return {}


func _active_unit() -> Dictionary:
	return _unit_by_uid(active_uid)


func _set_active_views() -> void:
	for unit in _all_units():
		var view: Control = unit.get("view", null)
		if view != null:
			view.set_active(str(unit.get("uid", "")) == active_uid)


func _wait_for_command() -> Dictionary:
	phase = "choose"
	_command_mode = "root"
	_pending_action.clear()
	_target_candidates.clear()
	_target_index = 0
	_clear_target_highlights()
	_waiting_for_command = true
	_set_notice("")
	_refresh_ui()
	_refresh_command_menu()
	if auto_battle:
		_queue_auto_attack()
	await command_submitted
	_waiting_for_command = false
	var command: Dictionary = _buffered_command.duplicate(true)
	_buffered_command.clear()
	_clear_target_highlights()
	return command


func _submit_command(command: Dictionary) -> void:
	if not _waiting_for_command or finished:
		return
	var command_type := str(command.get("type", ""))
	if auto_battle and command_type != "attack":
		return
	if command_type == "attack" or command_type == "skill" or command_type == "item":
		var target_uid := str(command.get("target_uid", ""))
		if not target_uid.is_empty() and not _target_candidates.is_empty() and not _target_candidates.has(target_uid):
			return
	_buffered_command = command.duplicate(true)
	_pending_action.clear()
	_target_candidates.clear()
	_target_index = 0
	_command_mode = "root"
	_clear_target_highlights()
	phase = "animating"
	command_submitted.emit()


func _toggle_auto_battle() -> void:
	if finished or _result_overlay.visible:
		return
	auto_speed_mode = (auto_speed_mode + 1) % 3
	auto_battle = auto_speed_mode > 0
	_pacing = _base_pacing * (0.5 if auto_speed_mode == 2 else 1.0)
	_auto_token += 1
	_set_notice("")
	if auto_battle:
		_cancel_target_mode(false)
		_command_mode = "root"
		_log("自动战斗（%s）" % ("2倍速" if auto_speed_mode == 2 else "1倍速"), "system")
		_update_auto_button()
		_refresh_ui()
		if _waiting_for_command:
			_refresh_command_menu()
			_queue_auto_attack()
	else:
		_log("自动战斗关闭", "normal")
		_update_auto_button()
		_refresh_ui()
		if _waiting_for_command:
			_refresh_command_menu()


func _queue_auto_attack() -> void:
	if not auto_battle or not _waiting_for_command or finished:
		return
	_auto_token += 1
	var token := _auto_token
	var actor := _active_ally()
	if actor.is_empty():
		return
	_command_mode = "root"
	_refresh_command_menu()
	await _delay(0.55)
	if token != _auto_token or not auto_battle or not _waiting_for_command or finished:
		return
	actor = _active_ally()
	var living_enemies := _living_enemies()
	if actor.is_empty() or living_enemies.is_empty():
		return
	var target := living_enemies[0]
	_submit_command({"type": "attack", "target_uid": str(target.get("uid", ""))})


func _on_attack_pressed() -> void:
	if not _command_allowed():
		return
	_begin_target_mode({"type": "attack"})


func _on_skills_pressed() -> void:
	if not _command_allowed():
		return
	_command_mode = "skills"
	_set_notice("")
	_refresh_command_menu()


func _on_items_pressed() -> void:
	if not _command_allowed():
		return
	_command_mode = "items"
	_set_notice("")
	_refresh_command_menu()


func _on_guard_pressed() -> void:
	if not _command_allowed():
		return
	_submit_command({"type": "guard"})


func _on_flee_pressed() -> void:
	if not _command_allowed():
		return
	_submit_command({"type": "flee"})


func _command_allowed() -> bool:
	if not _waiting_for_command or auto_battle or finished:
		return false
	return true


func _choose_skill(skill_id: String) -> void:
	if not _command_allowed():
		return
	var actor := _active_ally()
	var skill: Dictionary = DataDB.skills.get(skill_id, {})
	if actor.is_empty() or skill.is_empty():
		return
	var cost := int(skill.get("mp", 0))
	if int(actor.get("mp", 0)) < cost:
		_set_notice("MP 不足。")
		return
	var target_type := str(skill.get("target", "enemy"))
	if target_type == "all-enemies" or target_type == "all-allies" or target_type == "self":
		_submit_command({"type": "skill", "skill_id": skill_id})
		return
	_begin_target_mode({"type": "skill", "skill_id": skill_id}, target_type)


func _choose_item(item_id: String) -> void:
	if not _command_allowed():
		return
	var item: Dictionary = DataDB.items.get(item_id, {})
	if item.is_empty() or GameState.item_count(item_id) <= 0:
		_set_notice("道具数量不足。")
		return
	var use: Dictionary = item.get("use", {})
	if use.is_empty():
		return
	var target_type := str(use.get("target", "ally"))
	if target_type == "all-allies":
		_submit_command({"type": "item", "item_id": item_id})
		return
	_pending_action = {"type": "item", "item_id": item_id, "target_type": "ally"}
	_target_candidates = _valid_targets_for_action(_pending_action)
	if _target_candidates.is_empty():
		_set_notice("没有可使用的同伴。")
		_pending_action.clear()
		return
	_command_mode = "item_target"
	_set_notice("")
	_refresh_command_menu()


func _begin_target_mode(action: Dictionary, explicit_target_type: String = "") -> void:
	if not _command_allowed():
		return
	_pending_action = action.duplicate(true)
	var target_type := explicit_target_type
	if target_type.is_empty():
		target_type = "enemy"
	_pending_action["target_type"] = target_type
	_target_candidates = _valid_targets_for_action(_pending_action)
	if _target_candidates.is_empty():
		_set_notice("没有可选目标。")
		_command_mode = "root"
		_pending_action.clear()
		_refresh_command_menu()
		return
	_target_index = 0
	_command_mode = "target"
	_set_notice("")
	_refresh_target_highlights()
	_refresh_command_menu()


func _valid_targets_for_action(action: Dictionary) -> Array[String]:
	var targets: Array[String] = []
	var target_type := str(action.get("target_type", "enemy"))
	if target_type == "enemy":
		for enemy in _living_enemies():
			targets.append(str(enemy.get("uid", "")))
		return targets
	var revive := false
	if str(action.get("type", "")) == "skill":
		var skill: Dictionary = DataDB.skills.get(str(action.get("skill_id", "")), {})
		revive = str(skill.get("kind", "")) == "revive"
	elif str(action.get("type", "")) == "item":
		var item: Dictionary = DataDB.items.get(str(action.get("item_id", "")), {})
		var use: Dictionary = item.get("use", {})
		revive = str(use.get("kind", "")) == "revive"
	for ally in allies:
		var hp := int(ally.get("hp", 0))
		if revive:
			if hp <= 0:
				targets.append(str(ally.get("uid", "")))
		elif hp > 0:
			targets.append(str(ally.get("uid", "")))
	return targets


func _cycle_target(direction: int) -> void:
	if _target_candidates.is_empty():
		return
	_target_index = posmod(_target_index + direction, _target_candidates.size())
	_refresh_target_highlights()
	_refresh_command_menu()


func _confirm_selected_target() -> void:
	if _pending_action.is_empty() or _target_candidates.is_empty():
		return
	var command := _pending_action.duplicate(true)
	command.erase("target_type")
	command["target_uid"] = _target_candidates[clampi(_target_index, 0, _target_candidates.size() - 1)]
	_submit_command(command)


func _cancel_target_mode(return_to_root: bool = true) -> void:
	_pending_action.clear()
	_target_candidates.clear()
	_target_index = 0
	_clear_target_highlights()
	if return_to_root:
		_command_mode = "root"
		_set_notice("")
		_refresh_command_menu()


func _refresh_target_highlights() -> void:
	_clear_target_highlights()
	for index in range(_target_candidates.size()):
		var uid := _target_candidates[index]
		var unit := _unit_by_uid(uid)
		var view: Control = unit.get("view", null)
		if view != null:
			view.set_targetable(true)
			view.set_targeted(index == _target_index)
	_update_card_styles()


func _clear_target_highlights() -> void:
	for unit in _all_units():
		var view: Control = unit.get("view", null)
		if view != null:
			view.set_targeted(false)
			view.set_targetable(false)


func _on_fighter_clicked(uid: String) -> void:
	if not _waiting_for_command or auto_battle or finished:
		return
	if _command_mode == "target" and _target_candidates.has(uid):
		_target_index = _target_candidates.find(uid)
		_confirm_selected_target()


func _on_party_card_input(event: InputEvent, uid: String) -> void:
	if not _waiting_for_command or auto_battle or finished:
		return
	var activate := false
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		activate = mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed
	elif event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		activate = touch_event.pressed
	if not activate:
		return
	if _command_mode == "target" and _target_candidates.has(uid):
		_target_index = _target_candidates.find(uid)
		_confirm_selected_target()


func _return_to_root() -> void:
	if not _command_allowed():
		return
	_cancel_target_mode(false)
	_command_mode = "root"
	_set_notice("")
	_refresh_command_menu()


func _layout_command_panel() -> void:
	if _command_panel == null:
		return
	var view_size := size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	var scale := _ui_scale if _compact else 1.0
	var design_size := view_size / scale
	var expanded := _command_mode in ["skills", "items", "item_target"]
	if expanded:
		var panel_w := minf(700.0, design_size.x - 28.0) if _compact else minf(760.0, view_size.x - 48.0)
		var panel_h := minf(310.0, design_size.y - 84.0) if _compact else minf(390.0, view_size.y - 140.0)
		var px := ((design_size.x - panel_w) * 0.5) * scale if _compact else (view_size.x - panel_w) * 0.5
		var py := ((design_size.y - panel_h) * 0.54) * scale if _compact else (view_size.y - panel_h) * 0.56
		_command_panel.position = Vector2(px, py)
		_command_panel.size = Vector2(panel_w, panel_h) * (scale if _compact else 1.0)
		_command_panel.configure(Color(0.06, 0.05, 0.09, 0.94), Color(UIStyle.GOLD, 0.42), roundi(_px(16.0, 18.0)), _px(12.0, 16.0), true)
	else:
		var bar_w := minf(640.0, design_size.x - 24.0) if _compact else minf(680.0, view_size.x - 40.0)
		var bar_h := 92.0 if _compact else 102.0
		var margin_b := 10.0 if _compact else 16.0
		var px := ((design_size.x - bar_w) * 0.5) * scale if _compact else (view_size.x - bar_w) * 0.5
		var py := (design_size.y - margin_b - bar_h) * scale if _compact else (view_size.y - margin_b - bar_h)
		_command_panel.position = Vector2(px, py)
		_command_panel.size = Vector2(bar_w, bar_h) * (scale if _compact else 1.0)
		_command_panel.configure(Color(0.06, 0.05, 0.09, 0.86), Color(UIStyle.GOLD, 0.34), roundi(_px(14.0, 16.0)), _px(8.0, 10.0), true)


func _refresh_command_menu() -> void:
	if _command_box == null:
		return
	_layout_command_panel()
	_clear_children(_command_box)
	match _command_mode:
		"skills":
			_build_skill_menu()
		"items":
			_build_item_menu()
		"item_target":
			_build_item_target_menu()
		"target":
			_build_target_menu()
		_:
			_build_root_menu()


func _build_root_menu() -> void:
	var actor := _active_ally()
	var actor_name := str(actor.get("name", "行动"))
	_command_title.text = "%s · 行动" % actor_name if not actor.is_empty() else "行动"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_command_box.add_child(row)
	var disabled := auto_battle or not _waiting_for_command
	var defs := [
		["攻击", "sword", ROSE, _on_attack_pressed],
		["技能", "scroll", SKY, _on_skills_pressed],
		["道具", "flask", LEAF, _on_items_pressed],
		["防御", "shield", HONEY, _on_guard_pressed],
		["撤退", "arrow-left", SKY, _on_flee_pressed],
	]
	for index in range(defs.size()):
		var definition: Array = defs[index]
		var button := _make_command_button(str(definition[0]), str(definition[1]), definition[2], disabled)
		var callback: Callable = definition[3]
		button.pressed.connect(callback)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


func _make_command_button(text: String, icon_name: String, color: Color, disabled: bool) -> Button:
	var button := _make_button(text, color)
	button.disabled = disabled
	button.custom_minimum_size = Vector2(0.0, _px(44.0, 48.0))
	button.add_theme_font_size_override("font_size", _font_size(19, 17))
	button.add_theme_constant_override("h_separation", 5 if _compact else 7)
	UIStyle.apply_button_icon(button, icon_name, 16 if _compact else 18)
	if _compact:
		button.add_theme_stylebox_override("normal", _command_button_style(UIStyle.ROW_PRIMARY))
		button.add_theme_stylebox_override("hover", _command_button_style(Color(1, 1, 1, 0.09)))
		button.add_theme_stylebox_override("pressed", _command_button_style(Color(0.874, 0.741, 0.510, 0.18)))
		button.add_theme_stylebox_override("disabled", _command_button_style(Color(1, 1, 1, 0.025)))
	button.pressed.connect(UIStyle.haptic_tap)
	return button


func _command_button_style(fill: Color) -> StyleBoxFlat:
	var style := UIStyle.button_style(fill, Color.TRANSPARENT, 12)
	style.content_margin_left = 8.0
	style.content_margin_top = 5.0
	style.content_margin_right = 8.0
	style.content_margin_bottom = 5.0
	return style


func _build_skill_menu() -> void:
	var actor := _active_ally()
	_command_title.text = "%s · 技能" % str(actor.get("name", "同伴"))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	_command_box.add_child(header)
	var mp_label := _make_label("MP  %d / %d" % [int(actor.get("mp", 0)), int(actor.get("max_mp", 0))], _font_size(17, 16), SKY_LIGHT)
	mp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(mp_label)
	var back := _make_button("返回", HONEY)
	back.custom_minimum_size = Vector2(_px(96.0, 108.0), _px(38.0, 40.0))
	back.add_theme_font_size_override("font_size", _font_size(17, 16))
	UIStyle.apply_button_icon(back, "back", 16)
	back.pressed.connect(_return_to_root)
	header.add_child(back)
	_command_box.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	_command_box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	var skills := _skills_for(actor)
	if skills.is_empty():
		grid.add_child(_make_label("还没有可用技能。", _font_size(17, 16), MUTED))
		return
	for skill in skills:
		var cost := int(skill.get("mp", 0))
		var can_cast := int(actor.get("mp", 0)) >= cost
		var skill_id := str(skill.get("id", ""))
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		grid.add_child(card)
		var card_row := HBoxContainer.new()
		card_row.add_theme_constant_override("separation", 8)
		card.add_child(card_row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		card_row.add_child(info)
		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 6)
		info.add_child(title_row)
		var name_lbl := _make_label(str(skill.get("name", "技能")), _font_size(17, 16), INK if can_cast else MUTED)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_row.add_child(name_lbl)
		title_row.add_child(_make_label("MP %d" % cost, _font_size(15, 14), SKY_LIGHT if can_cast else ROSE_DARK))
		var desc := _make_label(str(skill.get("description", "")), _font_size(14, 13), MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)
		var cast_btn := _make_button("施放", SKY)
		cast_btn.disabled = not can_cast
		cast_btn.custom_minimum_size = Vector2(_px(72.0, 82.0), _px(40.0, 42.0))
		cast_btn.add_theme_font_size_override("font_size", _font_size(16, 15))
		cast_btn.pressed.connect(_choose_skill.bind(skill_id))
		cast_btn.pressed.connect(UIStyle.haptic_tap)
		card_row.add_child(cast_btn)


func _skills_for(actor: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if actor.is_empty():
		return result
	var hero_def: Dictionary = DataDB.characters.get(str(actor.get("id", "")), {})
	var unlocks: Array = hero_def.get("unlocks", [])
	var hero_level := int(actor.get("level", 1))
	for raw_unlock in unlocks:
		var unlock: Dictionary = raw_unlock
		if int(unlock.get("level", 1)) > hero_level:
			continue
		var skill_id := str(unlock.get("skill", ""))
		if DataDB.skills.has(skill_id):
			result.append(DataDB.skills[skill_id])
	return result


func _build_item_menu() -> void:
	_command_title.text = "道具"
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	_command_box.add_child(header)
	var gold_label := _make_label("金币  %d G" % GameState.gold, _font_size(17, 16), HONEY)
	gold_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(gold_label)
	var back := _make_button("返回", HONEY)
	back.custom_minimum_size = Vector2(_px(96.0, 108.0), _px(38.0, 40.0))
	back.add_theme_font_size_override("font_size", _font_size(17, 16))
	UIStyle.apply_button_icon(back, "back", 16)
	back.pressed.connect(_return_to_root)
	header.add_child(back)
	_command_box.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	_command_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	var any := false
	for item_id_variant in GameState.inventory.keys():
		var item_id := str(item_id_variant)
		var count := GameState.item_count(item_id)
		if count <= 0:
			continue
		var item: Dictionary = DataDB.items.get(item_id, {})
		if item.is_empty() or not item.has("use") or str(item.get("category", "")) != "consumable":
			continue
		any = true
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		list.add_child(row_panel)
		var item_row := HBoxContainer.new()
		item_row.add_theme_constant_override("separation", 10)
		row_panel.add_child(item_row)
		var item_icon := UIStyle.make_item_icon(item_id, 28, LEAF_LIGHT)
		item_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item_row.add_child(item_icon)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		item_row.add_child(info)
		info.add_child(_make_label("%s  ×%d" % [str(item.get("name", item_id)), count], _font_size(17, 16), INK))
		var desc := _make_label(str(item.get("description", "")), _font_size(14, 13), MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc)
		var use_btn := _make_button("使用", LEAF)
		use_btn.custom_minimum_size = Vector2(_px(78.0, 88.0), _px(40.0, 42.0))
		use_btn.add_theme_font_size_override("font_size", _font_size(16, 15))
		use_btn.pressed.connect(_choose_item.bind(item_id))
		use_btn.pressed.connect(UIStyle.haptic_tap)
		item_row.add_child(use_btn)
	if not any:
		list.add_child(_make_label("没有可用道具。", _font_size(17, 16), MUTED))


func _build_item_target_menu() -> void:
	var item_id := str(_pending_action.get("item_id", ""))
	var item: Dictionary = DataDB.items.get(item_id, {})
	_command_title.text = "道具  ›  使用 %s" % str(item.get("name", item_id))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	_command_box.add_child(header)
	var desc_lbl := _make_label(str(item.get("description", "")), _font_size(15, 14), MUTED)
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(desc_lbl)
	var back := _make_button("返回", HONEY)
	back.custom_minimum_size = Vector2(_px(96.0, 108.0), _px(38.0, 40.0))
	back.add_theme_font_size_override("font_size", _font_size(17, 16))
	UIStyle.apply_button_icon(back, "back", 16)
	back.pressed.connect(func() -> void:
		_pending_action.clear()
		_command_mode = "items"
		_refresh_command_menu()
	)
	header.add_child(back)
	_command_box.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	_command_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	for ally in allies:
		var uid := str(ally.get("uid", ""))
		var can_target := _target_candidates.has(uid)
		var hero_id := str(ally.get("id", ""))
		var hp := int(ally.get("hp", 0))
		var max_hp := maxi(1, int(ally.get("max_hp", 1)))
		var mp := int(ally.get("mp", 0))
		var max_mp := maxi(1, int(ally.get("max_mp", 1)))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		list.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var portrait_path := "res://assets/characters/%s/portrait.png" % hero_id
		if ResourceLoader.exists(portrait_path):
			var tex := TextureRect.new()
			tex.texture = load(portrait_path)
			tex.custom_minimum_size = Vector2(46, 46)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			row.add_child(tex)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 3)
		row.add_child(info)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		info.add_child(top)
		top.add_child(_make_label("%s  Lv.%d" % [str(ally.get("name", hero_id)), int(ally.get("level", 1))], _font_size(17, 16), INK if can_target else MUTED))
		if hp <= 0:
			top.add_child(_make_label("倒下", _font_size(14, 13), ROSE_DARK))
		info.add_child(_make_label("HP %d/%d    MP %d/%d" % [hp, max_hp, mp, max_mp], _font_size(14, 13), MUTED))
		var apply_btn := _make_button("使用", LEAF)
		apply_btn.disabled = not can_target
		apply_btn.custom_minimum_size = Vector2(_px(78.0, 88.0), _px(40.0, 42.0))
		apply_btn.add_theme_font_size_override("font_size", _font_size(16, 15))
		apply_btn.pressed.connect(func() -> void:
			_submit_command({"type": "item", "item_id": item_id, "target_uid": uid})
		)
		apply_btn.pressed.connect(UIStyle.haptic_tap)
		row.add_child(apply_btn)


func _build_target_menu() -> void:
	var target_name := "目标"
	if not _target_candidates.is_empty():
		var target := _unit_by_uid(_target_candidates[clampi(_target_index, 0, _target_candidates.size() - 1)])
		target_name = "%s  Lv.%d" % [str(target.get("name", "目标")), int(target.get("level", 1))]
	_command_title.text = "选择目标"
	var target_label := _make_label(target_name, _font_size(19, 17), ROSE_DARK)
	target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	target_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_command_box.add_child(target_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_command_box.add_child(row)
	var previous := _make_command_button("" if _compact else "上一个", "back", HONEY, false)
	var next := _make_command_button("" if _compact else "下一个", "arrow", HONEY, false)
	var confirm := _make_command_button("确认", "sword", LEAF, false)
	var cancel := _make_command_button("取消", "close", SKY, false)
	previous.pressed.connect(_cycle_target.bind(-1))
	next.pressed.connect(_cycle_target.bind(1))
	confirm.pressed.connect(_confirm_selected_target)
	cancel.pressed.connect(_return_to_root)
	for button in [previous, next, confirm, cancel]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	var key := key_event.physical_keycode
	if key == KEY_NONE:
		key = key_event.keycode
	if _result_overlay.visible:
		if key == KEY_ENTER or key == KEY_KP_ENTER or key == KEY_SPACE or key == KEY_ESCAPE:
			_dismiss_result()
			get_viewport().set_input_as_handled()
		return
	if key == KEY_A:
		_toggle_auto_battle()
		get_viewport().set_input_as_handled()
		return
	if not _waiting_for_command or auto_battle or finished:
		return
	if _command_mode == "target":
		if key == KEY_LEFT or key == KEY_UP:
			_cycle_target(-1)
			get_viewport().set_input_as_handled()
		elif key == KEY_RIGHT or key == KEY_DOWN:
			_cycle_target(1)
			get_viewport().set_input_as_handled()
		elif key == KEY_ENTER or key == KEY_KP_ENTER or key == KEY_SPACE:
			_confirm_selected_target()
			get_viewport().set_input_as_handled()
		elif key == KEY_ESCAPE or key == KEY_BACKSPACE:
			_return_to_root()
			get_viewport().set_input_as_handled()
		return
	if key == KEY_ESCAPE or key == KEY_BACKSPACE:
		if _command_mode != "root":
			_return_to_root()
			get_viewport().set_input_as_handled()
		return
	if _command_mode != "root":
		return
	match key:
		KEY_1:
			_on_attack_pressed()
		KEY_2:
			_on_skills_pressed()
		KEY_3:
			_on_items_pressed()
		KEY_4:
			_on_guard_pressed()
		KEY_5:
			_on_flee_pressed()
		_:
			return
	get_viewport().set_input_as_handled()


func _tick_turn_start(unit: Dictionary) -> void:
	unit["guarding"] = false
	var statuses: Dictionary = unit.get("statuses", {})
	if _status_value(unit, "burn") > 0:
		var burn_damage := maxi(2, roundi(float(unit.get("max_hp", 1)) * 0.055))
		var was_alive := int(unit.get("hp", 0)) > 0
		var next_hp := maxi(0, int(unit.get("hp", 0)) - burn_damage)
		unit["hp"] = next_hp
		_log("%s 受到灼烧，失去 %d 点生命。" % [str(unit.get("name", "目标")), burn_damage], "bad")
		var view: Control = unit.get("view", null)
		if view != null:
			view.play_hurt(false)
			_spawn_damage_number(view, burn_damage, Color("#ed7b55"), "-")
			_spawn_hit_fx(view, Color("#f08a4f"), false)
			_shake_stage(3.0)
		if next_hp <= 0 and was_alive:
			_handle_unit_death(unit)
		_sync_allies_to_state()
		_refresh_ui()
		await _delay(0.34)
		if int(unit.get("hp", 0)) <= 0:
			return
	for status_id_variant in statuses.keys():
		var status_id := str(status_id_variant)
		var remaining := int(statuses.get(status_id, 0)) - 1
		if remaining <= 0:
			statuses.erase(status_id)
		else:
			statuses[status_id] = remaining
	unit["statuses"] = statuses
	_refresh_ui()


func _perform_ally_command(actor: Dictionary, command: Dictionary) -> void:
	if int(actor.get("hp", 0)) <= 0:
		return
	match str(command.get("type", "")):
		"attack":
			await _perform_attack(actor, command)
		"skill":
			await _perform_skill(actor, str(command.get("skill_id", "")), str(command.get("target_uid", "")))
		"item":
			await _perform_item(actor, str(command.get("item_id", "")), str(command.get("target_uid", "")))
		"guard":
			actor["guarding"] = true
			_log("%s 摆出防御姿态。" % str(actor.get("name", "同伴")), "good")
			_spawn_cast_aura(actor.get("view", null), SKY)
			_refresh_ui()
			await _delay(0.42)
		"flee":
			await _attempt_flee(actor)
		_:
			_log("无法识别该指令。", "bad")


func _perform_attack(actor: Dictionary, command: Dictionary) -> void:
	var target := _unit_by_uid(str(command.get("target_uid", "")))
	if target.is_empty() or int(target.get("hp", 0)) <= 0:
		var living := _living_enemies()
		if living.is_empty():
			return
		target = living[0]
	var view: Control = actor.get("view", null)
	var target_view: Control = target.get("view", null)
	if view != null:
		view.play_attack(_pacing)
		_lunge_view(view, target_view)
	await _delay(0.12)
	var hit := _calculate_damage(actor, target, 1.0, false)
	if bool(hit.get("missed", false)):
		_log("%s 闪避了 %s 的攻击。" % [
			str(target.get("name", "敌人")),
			str(actor.get("name", "同伴")),
		], "system")
		await _delay(0.22)
		if view != null:
			_return_view(view)
			await _delay(0.12)
			view.play_idle()
		return
	var amount := int(hit.get("amount", 1))
	var critical := bool(hit.get("critical", false))
	_log(
		"%s 攻击 %s，造成 %d 点物理伤害%s。" % [
			str(actor.get("name", "同伴")),
			str(target.get("name", "敌人")),
			amount,
			"（会心一击）" if critical else "",
		],
		"critical" if critical else "normal"
	)
	_spawn_sword_slash(view, target_view, Color("#f0c762") if critical else Color("#f5e6c0"), critical)
	_apply_damage_to_unit(target, amount, critical, "physical")
	if view != null:
		view.apply_hitstop(0.055 * _pacing)
	if target_view != null:
		target_view.apply_hitstop(0.065 * _pacing)
	await _delay(0.34)
	if view != null:
		_return_view(view)
		await _delay(0.16)
		view.play_idle()


func _perform_skill(actor: Dictionary, skill_id: String, target_uid: String) -> void:
	var skill: Dictionary = DataDB.skills.get(skill_id, {})
	if skill.is_empty():
		return
	var cost := int(skill.get("mp", 0))
	if int(actor.get("mp", 0)) < cost:
		_log("%s 的 MP 不足。" % str(actor.get("name", "同伴")), "bad")
		return
	actor["mp"] = int(actor.get("mp", 0)) - cost
	_sync_unit_to_state(actor)
	var actor_view: Control = actor.get("view", null)
	var kind := str(skill.get("kind", "physical"))
	var target_type := str(skill.get("target", "enemy"))
	_log("%s 使用了「%s」。" % [str(actor.get("name", "同伴")), str(skill.get("name", skill_id))], "system")
	_spawn_cast_aura(actor_view, _element_color(str(skill.get("element", "arcane"))))
	if actor_view != null:
		actor_view.play_attack(_pacing)
	_refresh_ui()
	await _delay(0.24)

	if kind == "heal":
		await _resolve_heal_skill(actor, skill, target_uid)
	elif kind == "revive":
		await _resolve_revive_skill(actor, skill, target_uid)
	elif kind == "buff":
		await _resolve_buff_skill(actor, skill, target_uid)
	else:
		await _resolve_damage_skill(actor, skill, target_uid)
	if actor_view != null:
		actor_view.play_idle()
	_refresh_ui()


func _resolve_heal_skill(actor: Dictionary, skill: Dictionary, target_uid: String) -> void:
	var targets: Array[Dictionary] = []
	var target_type := str(skill.get("target", "ally"))
	var animation := str(skill.get("animation", ""))
	var element_color := _element_color(str(skill.get("element", "holy")))
	if target_type == "all-allies":
		targets = _living_allies()
	elif target_type == "self":
		targets = [actor]
	else:
		var target := _unit_by_uid(target_uid)
		if not target.is_empty() and int(target.get("hp", 0)) > 0:
			targets.append(target)
	var heal_power := roundi(float(actor.get("mag", 0)) * float(skill.get("power", 1.0)) + float(actor.get("level", 1)) * 2.0 + 24.0)
	for target in targets:
		var actual := _heal_unit(target, heal_power)
		if bool(skill.get("cleanse", false)):
			target["statuses"] = {}
			_log("%s 的异常状态被净化了。" % str(target.get("name", "同伴")), "good")
		_log("%s 恢复了 %d 点生命。" % [str(target.get("name", "同伴")), actual], "good")
		if not animation.is_empty():
			_spawn_skill_effect(animation, target.get("view", null), element_color)
	await _delay(0.52)


func _resolve_revive_skill(actor: Dictionary, skill: Dictionary, target_uid: String) -> void:
	var target := _unit_by_uid(target_uid)
	if target.is_empty() or int(target.get("hp", 0)) > 0:
		for ally in allies:
			if int(ally.get("hp", 0)) <= 0:
				target = ally
				break
	if target.is_empty():
		_log("没有需要复活的同伴。", "bad")
		return
	var ratio := clampf(float(skill.get("healRatio", 0.4)), 0.1, 1.0)
	var revived_hp := maxi(1, roundi(float(target.get("max_hp", 1)) * ratio))
	target["hp"] = revived_hp
	target["statuses"] = {}
	target["guarding"] = false
	target["death_handled"] = false
	var view: Control = target.get("view", null)
	if view != null:
		view.restore_from_defeat()
		_spawn_cast_aura(view, Color("#f5d76c"))
		_spawn_skill_effect(str(skill.get("animation", "holy")), view, Color("#f5d76c"))
		_spawn_damage_number(view, revived_hp, Color("#f2c94c"), "+")
	_log("%s 在圣光中重新站起。" % str(target.get("name", "同伴")), "good")
	_sync_unit_to_state(target)
	_refresh_ui()
	await _delay(0.58)


func _resolve_buff_skill(actor: Dictionary, skill: Dictionary, target_uid: String) -> void:
	var targets: Array[Dictionary] = []
	var target_type := str(skill.get("target", "self"))
	var animation := str(skill.get("animation", ""))
	var element_color := _element_color(str(skill.get("element", "physical")))
	if target_type == "all-allies":
		targets = _living_allies()
	elif target_type == "self":
		targets = [actor]
	else:
		var target := _unit_by_uid(target_uid)
		if not target.is_empty() and int(target.get("hp", 0)) > 0:
			targets.append(target)
	for target in targets:
		var ratio := float(skill.get("power", 0.0))
		if ratio > 0.0:
			var heal_amount := maxi(1, roundi(float(target.get("max_hp", 1)) * ratio))
			var actual := _heal_unit(target, heal_amount)
			_log("%s 恢复了 %d 点生命。" % [str(target.get("name", "同伴")), actual], "good")
		var status_id := str(skill.get("status", ""))
		if not status_id.is_empty():
			_apply_status(target, status_id, int(skill.get("statusTurns", 3)), 1.0)
		var view: Control = target.get("view", null)
		_spawn_cast_aura(view, SKY)
		if not animation.is_empty() and animation != "axe":
			_spawn_skill_effect(animation, view, element_color)
	_log("%s 展开了「%s」。" % [str(actor.get("name", "同伴")), str(skill.get("name", "技能"))], "good")
	await _delay(0.52)


func _resolve_damage_skill(actor: Dictionary, skill: Dictionary, target_uid: String) -> void:
	var targets: Array[Dictionary] = []
	if str(skill.get("target", "enemy")) == "all-enemies":
		targets = _living_enemies()
	else:
		var target := _unit_by_uid(target_uid)
		if target.is_empty() or int(target.get("hp", 0)) <= 0:
			targets = _living_enemies().slice(0, 1)
		else:
			targets.append(target)
	if targets.is_empty():
		return
	var kind := str(skill.get("kind", "physical"))
	var element := str(skill.get("element", "physical"))
	var magic := kind == "magic"
	var animation := str(skill.get("animation", ""))
	var element_color := _element_color(element)
	var hits := maxi(1, int(skill.get("hits", 1)))
	var power := float(skill.get("power", 1.0))
	var actor_view: Control = actor.get("view", null)
	if kind == "physical" and targets.size() == 1:
		_lunge_view(actor_view, targets[0].get("view", null))
		await _delay(0.1)
	if kind == "physical" and actor_view != null:
		actor_view.play_attack(_pacing)
	var total_heal := 0
	for target in targets:
		var target_damage := 0
		var critical := false
		var target_view: Control = target.get("view", null)
		if kind != "physical":
			_spawn_cast_aura(target_view, _element_color(element))
		for hit_index in range(hits):
			if int(target.get("hp", 0)) <= 0:
				break
			var hit := _calculate_damage(actor, target, power, magic)
			if bool(hit.get("missed", false)):
				_log("%s 闪避了攻击。" % str(target.get("name", "敌人")), "system")
				continue
			var hit_amount := int(hit.get("amount", 1))
			var hit_critical := bool(hit.get("critical", false))
			target_damage += hit_amount
			critical = critical or hit_critical
			target["hp"] = maxi(0, int(target.get("hp", 0)) - hit_amount)
			if hit_amount > 0:
				if not animation.is_empty() and animation != "slash":
					if hit_index == 0:
						_spawn_skill_effect(animation, target_view, element_color)
				elif kind == "physical" and targets.size() == 1:
					_spawn_sword_slash(actor_view, target_view, element_color, hit_critical)
					if actor_view != null:
						actor_view.apply_hitstop(0.035 * _pacing)
				if target_view != null:
					_show_damage_feedback(target, hit_amount, hit_critical, element)
					target_view.apply_hitstop(0.04 * _pacing)
				if hit_index < hits - 1 and int(target.get("hp", 0)) > 0:
					await _delay(0.075)
		if target_damage <= 0:
			continue
		total_heal += target_damage
		var element_name := str(ELEMENT_NAMES.get(element, "法术"))
		_log(
			"%s 受到 %d 点%s伤害%s。" % [
				str(target.get("name", "敌人")),
				target_damage,
				element_name,
				"（会心一击）" if critical else "",
			],
			"critical" if critical else "normal"
		)
		var status_id := str(skill.get("status", ""))
		if not status_id.is_empty() and int(target.get("hp", 0)) > 0:
			_apply_status(
				target,
				status_id,
				int(skill.get("statusTurns", 2)),
				float(skill.get("statusChance", 0.25))
			)
		if int(target.get("hp", 0)) <= 0 and target_view != null:
			_handle_unit_death(target)
	if kind == "drain" and total_heal > 0:
		var drain_ratio := float(skill.get("healRatio", 0.45))
		var drain_heal := maxi(1, roundi(float(total_heal) * drain_ratio))
		var actual := _heal_unit(actor, drain_heal)
		_log("%s 吸取了 %d 点生命。" % [str(actor.get("name", "同伴")), actual], "good")
	if actor_view != null and kind == "physical" and targets.size() == 1:
		_return_view(actor_view)
	await _delay(0.42)


func _perform_item(actor: Dictionary, item_id: String, target_uid: String) -> void:
	var item: Dictionary = DataDB.items.get(item_id, {})
	if item.is_empty() or GameState.item_count(item_id) <= 0:
		_log("道具数量不足。", "bad")
		return
	var use: Dictionary = item.get("use", {})
	if use.is_empty():
		return
	var target := _unit_by_uid(target_uid)
	if target.is_empty():
		var use_kind := str(use.get("kind", "heal"))
		if use_kind == "revive":
			for ally in allies:
				if int(ally.get("hp", 0)) <= 0:
					target = ally
					break
		else:
			target = _active_ally()
	if target.is_empty():
		return
	var use_kind := str(use.get("kind", "heal"))
	if use_kind == "revive" and int(target.get("hp", 0)) > 0:
		_log("该同伴并未倒下。", "bad")
		return
	if use_kind != "revive" and int(target.get("hp", 0)) <= 0:
		_log("倒下的同伴需要复活类道具。", "bad")
		return
	GameState.spend_item(item_id)
	_log("%s 对 %s 使用了「%s」。" % [
		str(actor.get("name", "同伴")),
		str(target.get("name", "同伴")),
		str(item.get("name", item_id)),
	], "system")
	var target_view: Control = target.get("view", null)
	_spawn_cast_aura(target_view, Color("#f5d76c"))
	match use_kind:
		"heal":
			var actual := _heal_unit(target, int(use.get("power", 0)))
			_log("%s 恢复了 %d 点生命。" % [str(target.get("name", "同伴")), actual], "good")
		"mana":
			var restore := mini(int(target.get("max_mp", 0)) - int(target.get("mp", 0)), int(use.get("power", 0)))
			restore = maxi(0, restore)
			target["mp"] = int(target.get("mp", 0)) + restore
			_log("%s 恢复了 %d 点 MP。" % [str(target.get("name", "同伴")), restore], "good")
			if target_view != null:
				_spawn_damage_number(target_view, restore, Color("#64bde5"), "+MP")
		"revive":
			var ratio := clampf(float(use.get("power", 0.45)), 0.1, 1.0)
			target["hp"] = maxi(1, roundi(float(target.get("max_hp", 1)) * ratio))
			target["statuses"] = {}
			target["death_handled"] = false
			if target_view != null:
				target_view.restore_from_defeat()
				_spawn_damage_number(target_view, int(target.get("hp", 0)), Color("#f2c94c"), "+")
			_log("%s 重新站了起来。" % str(target.get("name", "同伴")), "good")
		"cure":
			target["statuses"] = {}
			var heal_amount := int(use.get("power", 0))
			if heal_amount > 0:
				var actual := _heal_unit(target, heal_amount)
				_log("%s 恢复了 %d 点生命，异常状态被解除。" % [str(target.get("name", "同伴")), actual], "good")
			else:
				_log("%s 的异常状态被解除。" % str(target.get("name", "同伴")), "good")
	_sync_unit_to_state(target)
	_refresh_ui()
	await _delay(0.48)


func _attempt_flee(actor: Dictionary) -> void:
	if is_boss_encounter:
		_log("强敌封锁了退路，无法逃跑。", "bad")
		_spawn_cast_aura(actor.get("view", null), ROSE)
		await _delay(0.42)
		return
	var party_speed := 0.0
	var party_flee := 0.0
	for ally in _living_allies():
		party_speed += _effective_spd(ally)
		party_flee += float(ally.get("flee_bonus", 0))
	if not _living_allies().is_empty():
		party_speed /= float(_living_allies().size())
		party_flee /= float(_living_allies().size())
	var enemy_speed := 0.0
	for enemy in _living_enemies():
		enemy_speed += _effective_spd(enemy)
	if not _living_enemies().is_empty():
		enemy_speed /= float(_living_enemies().size())
	var chance := clampf(0.56 + (party_speed - enemy_speed) * 0.012 + party_flee / 100.0, 0.25, 0.95)
	if randf() <= chance:
		_log("队伍抓住了空隙，成功脱离战斗。", "system")
		await _delay(0.38)
		_complete_flee()
	else:
		_log("逃跑失败，敌人的气息封住了退路。", "bad")
		_spawn_cast_aura(actor.get("view", null), Color("#8d84b7"))
		await _delay(0.45)


func _perform_enemy_turn(enemy: Dictionary) -> void:
	if int(enemy.get("hp", 0)) <= 0:
		return
	var moves: Array = enemy.get("moves", [])
	if moves.is_empty():
		moves = [{"name": "攻击", "kind": "physical", "power": 1.0, "weight": 1, "element": "physical"}]
	var move := _pick_enemy_move(enemy, moves)
	var move_kind := str(move.get("kind", "physical"))
	var element := str(move.get("element", "physical"))
	var enemy_view: Control = enemy.get("view", null)
	_log("%s 使用「%s」。" % [str(enemy.get("name", "敌人")), str(move.get("name", "攻击"))], "bad")
	if move_kind != "physical":
		_spawn_cast_aura(enemy_view, _element_color(element))
	await _delay(0.18)

	if move_kind == "buff":
		var status_id := str(move.get("status", ""))
		if not status_id.is_empty():
			_apply_status(enemy, status_id, int(move.get("statusTurns", 3)), 1.0)
		_spawn_cast_aura(enemy_view, _element_color(element))
		_log("%s 的气息增强了。" % str(enemy.get("name", "敌人")), "bad")
		await _delay(0.5)
		return
	if move_kind == "heal":
		var healed := maxi(1, roundi(float(enemy.get("max_hp", 1)) * float(move.get("power", 0.1))))
		var actual := _heal_unit(enemy, healed)
		_log("%s 恢复了 %d 点生命。" % [str(enemy.get("name", "敌人")), actual], "bad")
		await _delay(0.5)
		return

	var living_allies := _living_allies()
	if living_allies.is_empty():
		return
	var targets: Array[Dictionary] = []
	if move_kind == "aoe":
		targets = living_allies
	else:
		var chosen_index := randi_range(0, living_allies.size() - 1)
		if randf() < 0.35:
			var lowest_ratio := 2.0
			for index in range(living_allies.size()):
				var ally := living_allies[index]
				var ratio := float(ally.get("hp", 0)) / float(maxi(1, int(ally.get("max_hp", 1))))
				if ratio < lowest_ratio:
					lowest_ratio = ratio
					chosen_index = index
		targets.append(living_allies[chosen_index])
	if move_kind == "physical":
		if enemy_view != null:
			enemy_view.play_attack(_pacing)
		_lunge_view(enemy_view, targets[0].get("view", null))
		await _delay(0.12)
	var magic := move_kind == "magic" or move_kind == "drain"
	var total_damage := 0
	for target in targets:
		var hit := _calculate_damage(enemy, target, float(move.get("power", 1.0)), magic)
		if bool(hit.get("missed", false)):
			_log("%s 闪避了攻击。" % str(target.get("name", "同伴")), "system")
			continue
		var amount := int(hit.get("amount", 1))
		var critical := bool(hit.get("critical", false))
		total_damage += amount
		var element_name := str(ELEMENT_NAMES.get(element, "法术"))
		_log(
			"%s 受到 %d 点%s伤害%s。" % [
				str(target.get("name", "同伴")),
				amount,
				element_name,
				"（会心一击）" if critical else "",
			],
			"critical" if critical else "bad"
		)
		var target_view: Control = target.get("view", null)
		if move_kind == "physical" and targets.size() == 1:
			_spawn_sword_slash(enemy_view, target_view, _element_color(element), critical)
		_apply_damage_to_unit(target, amount, critical, element)
		if move_kind == "physical" and enemy_view != null:
			enemy_view.apply_hitstop(0.05 * _pacing)
		if target_view != null:
			target_view.apply_hitstop(0.06 * _pacing)
		var status_id := str(move.get("status", ""))
		if not status_id.is_empty() and int(target.get("hp", 0)) > 0:
			_apply_status(
				target,
				status_id,
				int(move.get("statusTurns", 2)),
				float(move.get("statusChance", 0.2))
			)
	if move_kind == "drain" and total_damage > 0:
		var drain := maxi(1, roundi(float(total_damage) * 0.42))
		var actual := _heal_unit(enemy, drain)
		_log("%s 吸取了 %d 点生命。" % [str(enemy.get("name", "敌人")), actual], "bad")
	if enemy_view != null and move_kind == "physical":
		_return_view(enemy_view)
		await _delay(0.16)
		enemy_view.play_idle()
	await _delay(0.54)


func _pick_enemy_move(enemy: Dictionary, moves: Array) -> Dictionary:
	return BattleRules.pick_enemy_move(enemy, moves)


func _effective_spd(unit: Dictionary) -> float:
	return BattleRules.effective_spd(unit)


func _calculate_damage(attacker: Dictionary, defender: Dictionary, power: float, magic: bool) -> Dictionary:
	return BattleRules.calculate_damage(attacker, defender, power, magic)


func _apply_damage_to_unit(target: Dictionary, amount: int, critical: bool, element: String) -> void:
	if int(target.get("hp", 0)) <= 0:
		return
	var was_alive := int(target.get("hp", 0)) > 0
	target["hp"] = maxi(0, int(target.get("hp", 0)) - maxi(0, amount))
	_show_damage_feedback(target, amount, critical, element)
	if int(target.get("hp", 0)) <= 0 and was_alive:
		_handle_unit_death(target)
	_sync_allies_to_state()
	_refresh_ui()


func _show_damage_feedback(target: Dictionary, amount: int, critical: bool, element: String) -> void:
	var view: Control = target.get("view", null)
	var color := _element_color(element)
	if critical:
		color = Color("#f08a4f")
	if view != null:
		view.play_hurt(critical)
		_spawn_damage_number(view, amount, color, "-", critical)
		_spawn_hit_fx(view, color, critical)
		_fx.spawn_impact_particles(view, color, critical, 1.15 if critical else 1.0, _pacing)
		_fx.spawn_impact_streak(view, color, critical, _pacing)
		AudioManager.play_sfx("critical" if critical else "hit")
		if critical:
			_flash_screen(Color(1.0, 0.91, 0.61, 0.11), 0.14)
	_shake_stage(4.0 if not critical else 7.5)


func _heal_unit(target: Dictionary, amount: int) -> int:
	if amount <= 0 or int(target.get("hp", 0)) <= 0:
		return 0
	var maximum := maxi(1, int(target.get("max_hp", 1)))
	var before := int(target.get("hp", 0))
	target["hp"] = mini(maximum, before + amount)
	var actual := int(target.get("hp", 0)) - before
	var view: Control = target.get("view", null)
	if view != null and actual > 0:
		_spawn_damage_number(view, actual, Color("#62b86a"), "+")
		_spawn_cast_aura(view, Color("#a9db84"))
	_sync_allies_to_state()
	_refresh_ui()
	return actual


func _apply_status(target: Dictionary, status_id: String, turns: int, chance: float) -> bool:
	if status_id.is_empty() or int(target.get("hp", 0)) <= 0:
		return false
	if randf() > clampf(chance, 0.0, 1.0):
		return false
	var statuses: Dictionary = target.get("statuses", {})
	var previous := int(statuses.get(status_id, 0))
	statuses[status_id] = maxi(previous, turns)
	target["statuses"] = statuses
	var name := str(STATUS_NAMES.get(status_id, status_id))
	var negative := status_id == "burn" or status_id == "weaken" or status_id == "chill"
	_log(
		"%s 获得了「%s」状态。" % [str(target.get("name", "目标")), name] if not negative else "%s 陷入了「%s」状态。" % [str(target.get("name", "目标")), name],
		"bad" if negative else "good"
	)
	_refresh_ui()
	return true


func _status_value(unit: Dictionary, status_id: String) -> int:
	return BattleRules.status_value(unit, status_id)


func _handle_unit_death(unit: Dictionary) -> void:
	if bool(unit.get("death_handled", false)):
		return
	unit["death_handled"] = true
	unit["hp"] = 0
	unit["guarding"] = false
	var view: Control = unit.get("view", null)
	if str(unit.get("kind", "")) == "enemy":
		_log("%s 化作光点消散了。" % str(unit.get("name", "敌人")), "good")
		if view != null:
			view.set_active(false)
			view.play_enemy_defeat()
	else:
		_log("%s 倒下了。" % str(unit.get("name", "同伴")), "bad")
		if view != null:
			view.set_active(false)
			view.play_hero_defeat()
		_sync_unit_to_state(unit)
	_refresh_ui()


func _sync_unit_to_state(unit: Dictionary) -> void:
	if is_scripted_battle or str(unit.get("kind", "")) != "ally":
		return
	var hero_id := str(unit.get("id", ""))
	if not GameState.party.has(hero_id):
		return
	var hero: Dictionary = GameState.party[hero_id]
	hero["hp"] = clampi(int(unit.get("hp", 0)), 0, maxi(1, int(unit.get("max_hp", 1))))
	hero["mp"] = clampi(int(unit.get("mp", 0)), 0, maxi(0, int(unit.get("max_mp", 0))))


func _sync_allies_to_state() -> void:
	for ally in allies:
		_sync_unit_to_state(ally)


func _check_outcome() -> void:
	if finished:
		return
	if _living_enemies().is_empty():
		_complete_victory()
		return
	if _living_allies().is_empty():
		_complete_defeat("队伍失去了战斗能力。")


func _complete_victory() -> void:
	if finished:
		return
	finished = true
	phase = "victory"
	AudioManager.play_theme("victory")
	_waiting_for_command = false
	_auto_token += 1
	_clear_target_highlights()
	active_uid = ""
	_set_active_views()
	_sync_allies_to_state()
	_log("战斗胜利！", "good")
	var rewards := _collect_rewards()
	var apply_rewards := bool(options.get("apply_rewards", true))
	var levels: Array = []
	if apply_rewards:
		var loot := {
			"gold": int(rewards.get("gold", 0)),
			"items": rewards.get("items", {}),
			"equipment": rewards.get("equipment", []),
		}
		GameState.apply_loot(loot)
		levels = GameState.add_experience(int(rewards.get("xp", 0)))
		if not levels.is_empty():
			for ally in allies:
				var ally_id := str(ally.get("id", ""))
				if not GameState.party.has(ally_id):
					continue
				var hero: Dictionary = GameState.party[ally_id]
				var stats := GameState.effective_hero_stats(ally_id)
				ally["level"] = int(hero.get("level", ally.get("level", 1)))
				ally["max_hp"] = maxi(1, int(stats.get("hp", ally.get("max_hp", 1))))
				ally["max_mp"] = maxi(0, int(stats.get("mp", ally.get("max_mp", 0))))
				ally["hp"] = int(hero.get("hp", ally["max_hp"]))
				ally["mp"] = int(hero.get("mp", ally["max_mp"]))
				var view: Control = ally.get("view", null)
				if view != null and int(ally["hp"]) > 0:
					view.restore_from_defeat()
			_refresh_ui()
	rewards["levels"] = levels
	rewards["applied"] = apply_rewards
	_reward_result = rewards
	result_data = {
		"victory": true,
		"defeat": false,
		"fled": false,
		"encounter_id": encounter_id,
		"rewards": rewards,
		"rounds": round_number,
		"party": _party_snapshot(),
		"message": "战斗胜利。",
	}
	_log("获得 %d 经验，%d 金币。" % [int(rewards.get("xp", 0)), int(rewards.get("gold", 0))], "system")
	for level_up in levels:
		var info: Dictionary = level_up
		var hero_id := str(info.get("hero", ""))
		var hero_def: Dictionary = DataDB.characters.get(hero_id, {})
		var learned: Array = info.get("learned_skills", [])
		var skill_suffix := ""
		if not learned.is_empty():
			skill_suffix = " 习得新技能：「%s」" % "」、「".join(learned)
		_log("%s 升到了 Lv.%d！（HP/MP 已补满）%s" % [str(hero_def.get("name", hero_id)), int(info.get("level", 1)), skill_suffix], "good")
	for ally in allies:
		if int(ally.get("hp", 0)) > 0:
			var view: Control = ally.get("view", null)
			if view != null:
				view.play_victory()
	await _delay(0.7)
	await _present_result("victory")


func _complete_defeat(reason: String = "") -> void:
	if finished:
		return
	finished = true
	phase = "defeat"
	AudioManager.play_sfx("defeat")
	_waiting_for_command = false
	_auto_token += 1
	_clear_target_highlights()
	active_uid = ""
	_set_active_views()
	_sync_allies_to_state()
	if not reason.is_empty():
		_log(reason, "bad")
	_log("压倒性的黑暗吞没了战场……" if is_scripted_defeat else "圣血源的火光暂时熄灭了……", "bad")
	result_data = {
		"victory": false,
		"defeat": true,
		"scripted_defeat": is_scripted_defeat,
		"fled": false,
		"encounter_id": encounter_id,
		"rewards": _empty_rewards(),
		"rounds": round_number,
		"party": _party_snapshot(),
		"message": reason,
	}
	await _delay(0.55)
	await _present_result("scripted_defeat" if is_scripted_defeat else "defeat")


func _complete_flee() -> void:
	if finished:
		return
	finished = true
	phase = "fled"
	AudioManager.play_sfx("flee")
	_waiting_for_command = false
	_auto_token += 1
	_clear_target_highlights()
	active_uid = ""
	_set_active_views()
	_sync_allies_to_state()
	_log("成功撤退。", "system")
	result_data = {
		"victory": false,
		"defeat": false,
		"fled": true,
		"encounter_id": encounter_id,
		"rewards": _empty_rewards(),
		"rounds": round_number,
		"party": _party_snapshot(),
		"message": "队伍成功脱离战斗。",
	}
	await _delay(0.4)
	await _present_result("fled")


func _empty_rewards() -> Dictionary:
	return BattleRules.empty_rewards()


func _collect_rewards() -> Dictionary:
	return BattleRules.collect_rewards(enemies, DataDB.items, DataDB.equipment)


func _party_snapshot() -> Dictionary:
	var snapshot: Dictionary = {}
	for ally in allies:
		var hero_id := str(ally.get("id", ""))
		var hero: Dictionary = GameState.party.get(hero_id, {})
		snapshot[hero_id] = {
			"hp": int(hero.get("hp", ally.get("hp", 0))),
			"mp": int(hero.get("mp", ally.get("mp", 0))),
			"level": int(hero.get("level", ally.get("level", 1))),
			"xp": int(hero.get("xp", 0)),
		}
	return snapshot


func _present_result(kind: String) -> void:
	var rewards: Dictionary = result_data.get("rewards", _empty_rewards())
	var fill := PANEL_FILL
	var border := HONEY
	var kicker := ""
	var title := ""
	var subtitle := str(encounter.get("name", encounter_id))
	var body := ""
	match kind:
		"victory":
			kicker = "胜利"
			title = "战斗胜利"
			fill = Color(UIStyle.BG, 0.92)
			border = HONEY
			body += "[center][b]经验 +%d   金币 +%d[/b][/center]\n" % [int(rewards.get("xp", 0)), int(rewards.get("gold", 0))]
			var levels: Array = rewards.get("levels", [])
			for raw_level in levels:
				var info: Dictionary = raw_level
				var hero_id := str(info.get("hero", ""))
				var hero_def: Dictionary = DataDB.characters.get(hero_id, {})
				body += "[center][color=#91aa86]%s 升到了 Lv.%d！（HP/MP 已补满）[/color][/center]\n" % [str(hero_def.get("name", hero_id)), int(info.get("level", 1))]
				var learned: Array = info.get("learned_skills", [])
				if not learned.is_empty():
					body += "[center][color=#dfbd82]习得新技能：%s[/color][/center]\n" % "、".join(learned)
			var drops: Dictionary = rewards.get("items", {})
			var equipment: Array = rewards.get("equipment", [])
			if not drops.is_empty() or not equipment.is_empty():
				var drop_parts: Array[String] = []
				for item_id_variant in drops.keys():
					var item_id := str(item_id_variant)
					var item_def: Dictionary = DataDB.items.get(item_id, {})
					drop_parts.append("%s ×%d" % [str(item_def.get("name", item_id)), int(drops[item_id_variant])])
				for equipment_id_variant in equipment:
					var equipment_id := str(equipment_id_variant)
					var equipment_def: Dictionary = DataDB.equipment.get(equipment_id, {})
					drop_parts.append(str(equipment_def.get("name", equipment_id)))
				body += "[center][color=#9fb8c8]掉落：%s[/color][/center]" % "、".join(drop_parts)
		"scripted_defeat":
			kicker = "序章"
			title = "黑夜吞噬"
			fill = Color(0.20, 0.06, 0.11, 0.92)
			border = ROSE
			body += "[center][color=#d18391]双生魔王德古拉的黑暗魔力压倒了三名圣血源战士。[/color][/center]\n"
			body += "[center]威廉、辛普与芭芭拉的气息渐渐沉入恶魔城深处……[/center]"
		"defeat":
			kicker = "败北"
			title = "战斗败北"
			fill = Color(0.27, 0.07, 0.11, 0.92)
			border = ROSE
			body += "[center][color=#d18391]队伍已经无法继续战斗。[/color][/center]\n"
			body += "[center]圣血源尚未熄灭，回到安全之地整备后再来吧。[/center]\n"
			body += "[center][color=#b9a68c]本轮奖励：无[/color][/center]"
		"fled":
			kicker = "撤退"
			title = "撤退成功"
			fill = Color(0.08, 0.13, 0.18, 0.92)
			border = SKY
			body += "[center][color=#9fb8c8]队伍安全离开了战场。[/color][/center]\n"
			body += "[center]没有获得经验与金币。[/center]\n"
			body += "[center][color=#b9a68c]死亡或倒下的同伴需要用道具或祈祷恢复。[/color][/center]"
		_:
			kicker = "战斗"
			title = "战斗结束"
			body = "[center]战斗结束。[/center]"
	_result_panel.configure(fill, Color.TRANSPARENT, roundi(_px(18.0, 18.0)), _px(16.0, 22.0), true)
	_result_kicker.text = kicker
	_result_kicker.add_theme_color_override("font_color", border)
	_result_title.text = title
	_result_subtitle.text = subtitle
	_result_body.clear()
	_result_body.append_text(body)
	_result_continue.text = "继续"
	_result_overlay.visible = true
	_result_overlay.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var fade: Tween = create_tween()
	fade.tween_property(_result_overlay, "modulate", Color.WHITE, 0.18 * _pacing)
	_result_continue.grab_focus()
	_result_waiting = true
	_result_timeout_token += 1
	_wait_for_result_timeout(_result_timeout_token)
	await result_dismissed
	_result_overlay.visible = false
	if not result_emitted:
		result_emitted = true
		battle_finished.emit(result_data)


func _wait_for_result_timeout(token: int) -> void:
	await _delay(8.0)
	if _result_waiting and token == _result_timeout_token:
		_dismiss_result()


func _dismiss_result() -> void:
	if not _result_waiting:
		return
	_result_waiting = false
	result_dismissed.emit()


func _refresh_ui() -> void:
	if _ui_layer == null:
		return
	for unit in _all_units():
		var view: Control = unit.get("view", null)
		if view == null:
			continue
		view.update_status(
			int(unit.get("hp", 0)),
			int(unit.get("max_hp", 1)),
			int(unit.get("mp", 0)),
			int(unit.get("max_mp", 0)),
			unit.get("statuses", {}),
			int(unit.get("hp", 0)) > 0
		)
	for index in range(_party_cards.size()):
		if index >= allies.size():
			continue
		_refresh_party_card(_party_cards[index], allies[index])
	_refresh_turn_chips()
	_update_card_styles()
	_update_auto_button()


func _refresh_party_card(card_data: Dictionary, ally: Dictionary) -> void:
	var name_label: Label = card_data["name"]
	var level_label: Label = card_data["level"]
	var hp_bar: ProgressBar = card_data["hp"]
	var hp_text: Label = card_data["hp_text"]
	var mp_bar: ProgressBar = card_data["mp"]
	var mp_text: Label = card_data["mp_text"]
	var status_label: Label = card_data["status"]
	var hp := int(ally.get("hp", 0))
	var max_hp := maxi(1, int(ally.get("max_hp", 1)))
	var mp := int(ally.get("mp", 0))
	var max_mp := maxi(0, int(ally.get("max_mp", 0)))
	name_label.text = str(ally.get("name", "同伴"))
	hp_bar.max_value = float(max_hp)
	hp_bar.value = float(clampi(hp, 0, max_hp))
	hp_text.text = "%d/%d" % [hp, max_hp]
	mp_bar.max_value = float(maxi(1, max_mp))
	mp_bar.value = float(clampi(mp, 0, maxi(1, max_mp)))
	mp_text.text = "%d/%d" % [mp, max_mp]
	var status_text := _status_text(ally)
	if str(ally.get("uid", "")) == active_uid and hp > 0 and not _compact:
		status_text = "行动中" if status_text.is_empty() else status_text + " · 行动中"
	if hp <= 0:
		status_text = "倒下" if status_text.is_empty() else status_text + " · 倒下"
	name_label.tooltip_text = status_text
	if _compact:
		var compact_suffix := ""
		if hp <= 0:
			compact_suffix = " 倒下"
		elif not status_text.is_empty():
			var first_status := str(status_text.split(" · ")[0])
			compact_suffix = " · " + first_status
		level_label.text = "Lv.%d%s" % [int(ally.get("level", 1)), compact_suffix]
		status_label.visible = false
	else:
		level_label.text = "Lv.%d" % int(ally.get("level", 1))
		status_label.text = status_text
		status_label.visible = not status_text.is_empty()


func _status_text(unit: Dictionary) -> String:
	return BattleRules.status_text(unit)


func _update_card_styles() -> void:
	for card_data in _party_cards:
		var panel: PanelContainer = card_data["panel"]
		var uid := str(card_data.get("uid", ""))
		var ally := _unit_by_uid(uid)
		var fill := Color(0, 0, 0, 0)
		if not ally.is_empty() and int(ally.get("hp", 0)) <= 0:
			fill = Color(0, 0, 0, 0.18)
		if uid == active_uid:
			fill = Color(0.874, 0.741, 0.510, 0.10)
		if _command_mode == "target" and _target_candidates.has(uid):
			fill = Color(0.71, 0.28, 0.35, 0.12)
			if _target_candidates[clampi(_target_index, 0, _target_candidates.size() - 1)] == uid:
				fill = Color(0.874, 0.741, 0.510, 0.18)
		panel.configure(fill, Color.TRANSPARENT, roundi(_px(12.0, 12.0)), _px(4.0, 5.0), false)


func _refresh_turn_chips() -> void:
	if _turn_row == null:
		return
	_clear_children(_turn_row)
	if turn_order.is_empty():
		var waiting_label := _make_label("等待战斗开始…", _font_size(15, 15), MUTED)
		_turn_row.add_child(waiting_label)
		return
	var shown_count := mini(turn_order.size(), 6)
	var chip_width := _px(84.0, 94.0)
	if _compact:
		var available := maxf(_px(52.0, 64.0), _turn_panel.size.x - _px(10.0, 16.0))
		var gap := _px(4.0, 5.0)
		var fitted := floorf((available - gap * float(maxi(0, shown_count - 1))) / float(shown_count))
		chip_width = clampf(fitted, _px(54.0, 64.0), _px(82.0, 94.0))
	for index in range(shown_count):
		var uid := str(turn_order[index])
		var unit := _unit_by_uid(uid)
		if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
			continue
		var active := uid == active_uid
		var chip := BattlePanelScript.new()
		chip.configure(
			Color(0.874, 0.741, 0.510, 0.15) if active else Color(0, 0, 0, 0.32),
			Color.TRANSPARENT,
			roundi(_px(12.0, 12.0)),
			_px(3.0, 4.0),
			false
		)
		chip.custom_minimum_size = Vector2(chip_width, _px(32.0, 34.0))
		_turn_row.add_child(chip)
		var content := HBoxContainer.new()
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.add_theme_constant_override("separation", 4)
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		chip.add_child(content)
		var portrait_path := ""
		if str(unit.get("kind", "")) == "ally":
			portrait_path = "res://assets/characters/%s/portrait.png" % str(unit.get("id", ""))
		else:
			portrait_path = DataDB.enemy_art(str(unit.get("id", "")))
		if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
			var portrait := TextureRect.new()
			portrait.texture = load(portrait_path)
			portrait.custom_minimum_size = Vector2(_px(22.0, 24.0), _px(22.0, 24.0))
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
			content.add_child(portrait)
		var chip_text := _turn_chip_name(str(unit.get("name", "?")), 3 if _compact else 6)
		var label := _make_label(chip_text, _font_size(14, 14), UIStyle.GOLD_BRIGHT if active else INK)
		label.add_theme_font_size_override("font_size", _physical_font_size(14, 14))
		label.custom_minimum_size = Vector2(_px(30.0, 56.0), 0.0)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(label)


func _turn_chip_name(value: String, limit: int) -> String:
	var clean := value.strip_edges()
	if clean.length() <= limit:
		return clean
	return clean.substr(0, limit)


func _log(text: String, tone: String = "normal") -> void:
	if _log_label == null:
		return
	var color := INK
	match tone:
		"good":
			color = UIStyle.SAGE_SOFT
		"bad":
			color = UIStyle.BLOOD_SOFT
		"system":
			color = UIStyle.GOLD
		"critical":
			color = Color("e58b8e")
	var safe_text := text.replace("[", "[lb]")
	_log_history.append("[color=#%s]%s[/color]" % [color.to_html(false), safe_text])
	while _log_history.size() > 3:
		_log_history.pop_front()
	_log_label.text = "\n".join(_log_history)


func _delay(seconds: float) -> void:
	await get_tree().create_timer(maxf(0.01, seconds * _pacing)).timeout


func _element_color(element: String) -> Color:
	return BattleRules.element_color(element)


func _lunge_view(view: Control, target_view: Variant) -> void:
	_fx.lunge_view(view, target_view, _pacing)


func _spawn_sword_slash(attacker_view: Control, target_view: Control, color: Color, critical: bool) -> void:
	if attacker_view == null or target_view == null:
		return
	_fx.spawn_sword_slash(attacker_view, target_view, color, critical, _pacing)


func _return_view(view: Control) -> void:
	_fx.return_view(view, _pacing)


func _spawn_damage_number(view: Control, amount: int, color: Color, prefix: String = "-", critical: bool = false) -> void:
	var size := _font_size(34, 34) if critical else _font_size(26, 26)
	_fx.spawn_damage_number(view, amount, color, prefix, critical, size, _pacing)


func _spawn_hit_fx(view: Control, color: Color, critical: bool) -> void:
	var ring_width := _px(3.0 if critical else 2.0, 3.0 if critical else 2.0)
	_fx.spawn_hit_fx(view, color, critical, _px(18.0, 25.0), _px(7.0, 9.0), _px(23.0, 32.0), ring_width, _pacing)


func _spawn_cast_aura(view: Variant, color: Color) -> void:
	_fx.spawn_cast_aura(view, color, _px(28.0, 40.0), _px(3.0, 3.0), _pacing)


func _spawn_skill_effect(kind: String, view: Variant, color: Color) -> void:
	_fx.spawn_skill_effect(kind, view, color, _pacing)


func _flash_screen(color: Color, duration: float) -> void:
	_fx.flash_screen(color, duration, _pacing)


func _shake_stage(strength: float) -> void:
	_fx.shake_stage(strength, _pacing)
