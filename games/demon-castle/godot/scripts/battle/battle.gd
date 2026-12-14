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
const BattleUIScript := preload("res://scripts/battle/battle_ui.gd")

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
# 命中抖动强度：普通命中比旧值轻一半，暴击比旧值重 1.5 倍，时长不变。
const SHAKE_HIT := 2.0
const SHAKE_CRITICAL := 14.25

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
var _fx = BattleFxScript.new()
var _ui = null
var _ui_scale := 1.0
var _auto_style_mode := -1
var _auto_style: StyleBoxFlat = null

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
var _intro_skip_button: Button
var _intro_skipped := false
var _shown_enemy_uid := ""
var _target_name: Label
var _target_health: Label
var _target_hp: ProgressBar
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
	theme = UIStyle.make_theme()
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


func _build_combatants() -> void:
	allies.clear()
	enemies.clear()
	var override_value: Variant = options.get("party_override", [])
	var override_entries: Array = override_value if override_value is Array else []
	var party_entries: Array = []
	if not override_entries.is_empty():
		for raw_entry in override_entries.slice(0, GameState.MAX_PARTY_MEMBERS):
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
		# 原作 l.java::fight 会把整支队伍都加入战斗（t.java 提供六个站位），
		# 因此这里不再只取前三名出战成员。
		var party_ids: Array = GameState.active_party.slice(0, GameState.MAX_PARTY_MEMBERS)
		if party_ids.is_empty():
			party_ids = GameState.party.keys().slice(0, GameState.MAX_PARTY_MEMBERS)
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
			"boss": bool(enemy_def.get("boss", false)),
			"xp": int(enemy_def.get("xp", enemy_def.get("exp", 0))),
			"gold": int(enemy_def.get("gold", 0)),
			"moves": enemy_def.get("moves", []),
			"ai": enemy_def.get("ai", {}),
			"ai_index": 0,
			"fled": false,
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
	# StyleBoxFlat 按 auto_speed_mode 缓存，避免每次刷新都重新分配。
	if _auto_style == null or _auto_style_mode != auto_speed_mode:
		_auto_style = StyleBoxFlat.new()
		_auto_style.bg_color = fill_col
		_auto_style.border_color = border_col
		_auto_style.set_border_width_all(1)
		_auto_style.set_corner_radius_all(12)
		_auto_style.anti_aliasing = true
		_auto_style_mode = auto_speed_mode
		_auto_button.add_theme_stylebox_override("normal", _auto_style)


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


func _ensure_ui():
	if _ui == null:
		_ui = BattleUIScript.new()
		_ui.battle = self
	return _ui


# 以下为对 BattleUI 的薄转发，保留原有内部调用点不变。
func _build_interface() -> void:
	_ensure_ui().build_interface()


func _layout_ui() -> void:
	_ensure_ui().layout_ui()


func _refresh_command_menu() -> void:
	_ensure_ui().refresh_command_menu()


func _refresh_turn_chips() -> void:
	_ensure_ui().refresh_turn_chips()


func _update_card_styles() -> void:
	_ensure_ui().update_card_styles()


func _refresh_party_card(card_data: Dictionary, ally: Dictionary) -> void:
	_ensure_ui().refresh_party_card(card_data, ally)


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
	_intro_subtitle.text = str(encounter.get("subtitle", ""))
	_intro_panel.configure(
		Color(0.30, 0.08, 0.13, 0.88) if is_boss_encounter else UIStyle.GLASS_ELEVATED,
		Color.TRANSPARENT,
		roundi(_px(20.0, 20.0)),
		_px(14.0, 18.0),
		true
	)
	_intro_skipped = false
	_intro_overlay.visible = true
	_intro_overlay.modulate = Color.WHITE
	for enemy in enemies:
		var hidden_view: Control = enemy.get("view")
		if hidden_view != null:
			hidden_view.hide()
	if is_boss_encounter:
		_flash_screen(Color(1.0, 0.66, 0.7, 0.34), 0.45)
		_shake_stage(6.0)
	for enemy in enemies:
		if _intro_skipped:
			break
		var view: Control = enemy.get("view")
		if view != null:
			view.show()
		_intro_title.text = "%s出现" % str(enemy.get("name", "敌人"))
		_log(_intro_title.text, "system")
		await _intro_beat(0.48)
	for enemy in enemies:
		var view: Control = enemy.get("view")
		if view != null:
			view.show()
	_intro_title.text = "进入战斗"
	_log(_intro_title.text, "system")
	await _intro_beat(0.36)
	_intro_overlay.hide()


func _skip_intro() -> void:
	_intro_skipped = true


func _intro_beat(duration: float) -> void:
	var remaining := duration * _pacing
	while not _intro_skipped and remaining > 0.0:
		var slice := minf(0.06, remaining)
		await get_tree().create_timer(slice).timeout
		remaining -= slice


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
		if int(unit.get("hp", 0)) > 0 and not bool(unit.get("fled", false)):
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
	_refresh_target_hp()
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


func _return_to_root() -> void:
	if not _command_allowed():
		return
	_cancel_target_mode(false)
	_command_mode = "root"
	_set_notice("")
	_refresh_command_menu()


func _skills_for(actor: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if actor.is_empty():
		return result
	var character_id := str(actor.get("id", ""))
	var hero_def: Dictionary = DataDB.characters.get(character_id, {})
	var hero_level := int(actor.get("level", 1))
	if not is_scripted_battle and GameState.has_method("skills_for_hero"):
		for entry in GameState.call("skills_for_hero", character_id):
			if entry is Dictionary:
				result.append(entry)
			elif DataDB.skills.has(str(entry)):
				result.append(DataDB.skills[str(entry)])
		return result
	for unlock in hero_def.get("unlocks", []):
		var skill_id := str(unlock.get("skill", ""))
		if int(unlock.get("level", 1)) <= hero_level and DataDB.skills.has(skill_id):
			result.append(DataDB.skills[skill_id])
	return result


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	var key := key_event.physical_keycode
	if key == KEY_NONE:
		key = key_event.keycode
	if _intro_overlay.visible and key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
		_skip_intro()
		get_viewport().set_input_as_handled()
		return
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
		KEY_5:
			_on_flee_pressed()
		_:
			return
	get_viewport().set_input_as_handled()


func _tick_turn_start(unit: Dictionary) -> void:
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
			_shake_stage(SHAKE_HIT)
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
	_track_enemy(target)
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
		"%s 攻击 %s，造成 %d 点物理伤害。" % [
			str(actor.get("name", "同伴")),
			str(target.get("name", "敌人")),
			amount,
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
		_track_enemy(target)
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
			_refresh_target_hp()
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
			"%s 受到 %d 点%s伤害。" % [
				str(target.get("name", "敌人")),
				target_damage,
				element_name,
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
	if DataDB.has_method("canonical_item_id"):
		item_id = str(DataDB.call("canonical_item_id", item_id))
	var item: Dictionary = DataDB.items.get(item_id, {})
	if item.is_empty() or GameState.item_count(item_id) <= 0:
		_log("道具数量不足。", "bad")
		return
	var use: Dictionary = item.get("use", {})
	if use.is_empty():
		return
	if str(use.get("target", "")) == "all-allies":
		await _perform_party_item(actor, item_id, item, use)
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
	if use_kind == "restore" and int(target.get("hp", 0)) >= int(target.get("max_hp", 0)) and int(target.get("mp", 0)) >= int(target.get("max_mp", 0)):
		_log("生命和魔力已经全满。", "bad")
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
		"restore":
			var hp_amount := roundi(float(target.get("max_hp", 0)) * float(use.get("hp_pct", 0.0)))
			var mp_amount := roundi(float(target.get("max_mp", 0)) * float(use.get("mp_pct", 0.0)))
			var restored_hp := _heal_unit(target, hp_amount)
			var before_mp := int(target.get("mp", 0))
			target["mp"] = mini(int(target.get("max_mp", 0)), before_mp + mp_amount)
			var restored_mp := int(target["mp"]) - before_mp
			_log("%s 恢复了 %d 点生命和 %d 点魔力。" % [str(target.get("name", "同伴")), restored_hp, restored_mp], "good")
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


func _perform_party_item(actor: Dictionary, item_id: String, item: Dictionary, use: Dictionary) -> void:
	GameState.spend_item(item_id)
	_log("%s 使用了「%s」。" % [str(actor.get("name", "同伴")), str(item.get("name", item_id))], "system")
	var hp_ratio := float(use.get("hp_pct", 0.0))
	var mp_ratio := float(use.get("mp_pct", 0.0))
	var healed_total := 0
	var mp_total := 0
	for ally in allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		var view: Control = ally.get("view", null)
		if hp_ratio > 0.0:
			var amount := maxi(1, roundi(float(ally.get("max_hp", 1)) * hp_ratio))
			healed_total += _heal_unit(ally, amount)
		if mp_ratio > 0.0:
			var maximum := maxi(0, int(ally.get("max_mp", 0)))
			var before := int(ally.get("mp", 0))
			ally["mp"] = mini(maximum, before + roundi(float(maximum) * mp_ratio))
			var restored := int(ally.get("mp", 0)) - before
			mp_total += restored
			if view != null:
				_spawn_damage_number(view, restored, Color("#64bde5"), "+MP")
	_log("全体同伴恢复了 %d 点生命与 %d 点魔力。" % [healed_total, mp_total], "good")
	_sync_allies_to_state()
	_refresh_ui()
	await _delay(0.6)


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
	if int(enemy.get("hp", 0)) <= 0 or bool(enemy.get("fled", false)):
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

	if move_kind == "flee":
		_log("%s 逃走了。" % str(enemy.get("name", "敌人")), "system")
		enemy["fled"] = true
		if enemy_view != null:
			enemy_view.visible = false
		await _delay(0.32)
		_check_outcome()
		return
	if move_kind == "buff":
		var status_id := str(move.get("status", ""))
		if not status_id.is_empty():
			_apply_status(enemy, status_id, int(move.get("statusTurns", 3)), 1.0)
		_spawn_cast_aura(enemy_view, _element_color(element))
		_log("%s 的气息增强了。" % str(enemy.get("name", "敌人")), "bad")
		await _delay(0.5)
		return
	if move_kind == "heal":
		var healed := maxi(1, int(move.get("power", 0.1))) if bool(move.get("flat", false)) else maxi(1, roundi(float(enemy.get("max_hp", 1)) * float(move.get("power", 0.1))))
		var heal_targets: Array[Dictionary] = [enemy]
		if str(move.get("target", "")) == "all":
			heal_targets = _living_enemies()
		var total_healed := 0
		for heal_target in heal_targets:
			total_healed += _heal_unit(heal_target, healed)
		_log("%s 恢复了 %d 点生命。" % [str(enemy.get("name", "敌人")), total_healed], "bad")
		await _delay(0.5)
		return

	var living_allies := _living_allies()
	if living_allies.is_empty():
		return
	var targets: Array[Dictionary] = []
	if move_kind == "aoe" or str(move.get("target", "")) == "all":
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
	var magic := move_kind == "magic" or move_kind == "drain" or bool(move.get("magic", false))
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
			"%s 受到 %d 点%s伤害。" % [
				str(target.get("name", "同伴")),
				amount,
				element_name,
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
		var mp_drain := float(move.get("mpDrain", 0.0))
		if mp_drain > 0.0 and int(target.get("hp", 0)) > 0:
			var before_mp := int(target.get("mp", 0))
			var mp_loss := maxi(1, roundi(float(target.get("max_mp", 0)) * mp_drain))
			target["mp"] = maxi(0, before_mp - mp_loss)
			var actual_loss := before_mp - int(target.get("mp", 0))
			if actual_loss > 0:
				_sync_unit_to_state(target)
				_refresh_ui()
				_log("%s 被抽走了 %d 点魔力。" % [str(target.get("name", "同伴")), actual_loss], "bad")
	var drain_ratio := float(move.get("drain", 0.42)) if move_kind == "drain" else float(move.get("drain", 0.0))
	if drain_ratio > 0.0 and total_damage > 0:
		var drain := maxi(1, roundi(float(total_damage) * drain_ratio))
		var actual := _heal_unit(enemy, drain)
		_log("%s 吸取了 %d 点生命。" % [str(enemy.get("name", "敌人")), actual], "bad")
	if enemy_view != null and move_kind == "physical":
		_return_view(enemy_view)
		await _delay(0.16)
		enemy_view.play_idle()
	await _delay(0.54)


func _pick_enemy_move(enemy: Dictionary, moves: Array) -> Dictionary:
	var ai: Dictionary = enemy.get("ai", {})
	var sequence: Array = ai.get("sequence", [])
	if not sequence.is_empty():
		var index := int(enemy.get("ai_index", 0))
		var entry: Variant = sequence[index % sequence.size()]
		if entry is Dictionary and int((entry as Dictionary).get("random", 0)) > 0:
			var window := maxi(1, int((entry as Dictionary).get("random", 1)))
			entry = sequence[(index + randi_range(1, window)) % sequence.size()]
			enemy["ai_index"] = index + window + 1
		else:
			enemy["ai_index"] = index + 1
		# 序列项既可能是招式名字符串，也可能是带 "name"/"move" 字段的字典。
		# 早期直接 str(entry) 会把字典转成文本而无法匹配招式名，导致静默回退随机。
		var move_name := ""
		if entry is String:
			move_name = str(entry)
		elif entry is Dictionary:
			var entry_dict: Dictionary = entry
			move_name = str(entry_dict.get("name", entry_dict.get("move", "")))
		else:
			move_name = str(entry)
		if not move_name.is_empty():
			for raw_move in moves:
				var move: Dictionary = raw_move
				if str(move.get("name", "")) == move_name:
					return move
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
	_track_enemy(target)
	_show_damage_feedback(target, amount, critical, element)
	if int(target.get("hp", 0)) <= 0 and was_alive:
		_handle_unit_death(target)
	_sync_allies_to_state()
	_refresh_ui()


func _show_damage_feedback(target: Dictionary, amount: int, critical: bool, element: String) -> void:
	var view: Control = target.get("view", null)
	var color := _element_color(element)
	if critical:
		color = Color("#ff4b4b")
	if view != null:
		view.play_hurt(critical)
		_spawn_damage_number(view, amount, color, "-", critical)
		_spawn_hit_fx(view, color, critical)
		_fx.spawn_impact_particles(view, color, critical, 1.15 if critical else 1.0, _pacing)
		_fx.spawn_impact_streak(view, color, critical, _pacing)
		if critical:
			_fx.spawn_critical_blood(view, _pacing)
		AudioManager.play_sfx("critical" if critical else "hit")
		if critical:
			_flash_screen(Color(0.92, 0.10, 0.14, 0.24), 0.20)
	_shake_stage(SHAKE_HIT if not critical else SHAKE_CRITICAL)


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
	var negative := status_id == "burn" or status_id == "weaken" or status_id == "chill" or status_id == "sunder"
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
	var defeated: Array[Dictionary] = []
	for enemy in enemies:
		if int(enemy.get("hp", 0)) <= 0 and not bool(enemy.get("fled", false)):
			defeated.append(enemy)
	return BattleRules.collect_rewards(defeated, DataDB.items, DataDB.equipment)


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


func _track_enemy(unit: Dictionary) -> void:
	var uid := str(unit.get("uid", ""))
	for enemy in enemies:
		if str(enemy.get("uid", "")) == uid:
			_shown_enemy_uid = uid
			break
	_refresh_target_hp()


func _refresh_target_hp() -> void:
	if _target_hp == null:
		return
	var target: Dictionary = {}
	if _command_mode == "target" and not _target_candidates.is_empty():
		var selected := _unit_by_uid(_target_candidates[clampi(_target_index, 0, _target_candidates.size() - 1)])
		for enemy in enemies:
			if selected == enemy and int(enemy.get("hp", 0)) > 0:
				target = enemy
				_shown_enemy_uid = str(enemy.get("uid", ""))
				break
	if target.is_empty():
		target = _unit_by_uid(_shown_enemy_uid)
	if target.is_empty() or int(target.get("hp", 0)) <= 0:
		var survivors := _living_enemies()
		if not survivors.is_empty():
			target = survivors[0]
			_shown_enemy_uid = str(target.get("uid", ""))
	if target.is_empty():
		_target_name.text = "无目标"
		_target_health.text = ""
		_target_hp.value = 0
		return
	var hp := maxi(0, int(target.get("hp", 0)))
	var max_hp := maxi(1, int(target.get("max_hp", 1)))
	_target_name.text = str(target.get("name", "敌人"))
	_target_health.text = "HP  %d / %d" % [hp, max_hp]
	_target_hp.max_value = max_hp
	_target_hp.value = hp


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
	_refresh_target_hp()
	_update_auto_button()


func _log(text: String, tone: String = "normal") -> void:
	if OS.get_environment("BATTLE_TRACE") == "1" and is_boss_encounter:
		print("BATTLE_TRACE [%s r%d] %s" % [str(encounter_id), int(round_number), text])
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
