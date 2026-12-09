extends Node

var exploration: ExplorationScene
var battle: SideBattleScene
var ui_layer: CanvasLayer
var title_screen: TitleScreen
var forge_panel: ForgePanel
var shop_panel: ShopPanel
var pause_menu: PauseMenu
var dialogue_overlay: DialogueOverlay
var guardian_contract: GuardianContractOverlay
var toast_panel: PanelContainer
var toast_lbl: Label
var toast_timer: float = 0.0

var _pending_battle: Dictionary = {}
var _pending_guardian_contract: bool = false
var _current_cutscene_actors: Array = []


func _ready() -> void:
	exploration = ExplorationScene.new()
	add_child(exploration)
	exploration.set_active_visibility(false)

	battle = SideBattleScene.new()
	add_child(battle)
	battle.set_battle_visible(false)

	ui_layer = CanvasLayer.new()
	ui_layer.layer = 20
	add_child(ui_layer)

	title_screen = TitleScreen.new()
	ui_layer.add_child(title_screen)

	forge_panel = ForgePanel.new()
	forge_panel.visible = false
	ui_layer.add_child(forge_panel)

	shop_panel = ShopPanel.new()
	shop_panel.visible = false
	ui_layer.add_child(shop_panel)

	pause_menu = PauseMenu.new()
	pause_menu.visible = false
	ui_layer.add_child(pause_menu)

	dialogue_overlay = DialogueOverlay.new()
	dialogue_overlay.visible = false
	ui_layer.add_child(dialogue_overlay)

	guardian_contract = GuardianContractOverlay.new()
	guardian_contract.visible = false
	ui_layer.add_child(guardian_contract)

	# Toast message card cleanly positioned at bottom center
	toast_panel = PanelContainer.new()
	toast_panel.visible = false
	toast_panel.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(18, 12, 10, UIStyle.BG_PANEL_DARK))
	toast_panel.position = Vector2(260, 610)
	toast_panel.size = Vector2(760, 76)
	toast_panel.custom_minimum_size = Vector2(760, 64)
	ui_layer.add_child(toast_panel)

	toast_lbl = Label.new()
	toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	toast_panel.add_child(toast_lbl)

	# Connect signals
	title_screen.start_new_requested.connect(_on_start_new)
	title_screen.continue_requested.connect(_on_continue)

	exploration.interact_forge.connect(_open_forge)
	exploration.interact_shop.connect(_open_shop)
	exploration.interact_night_talk.connect(_on_night_talk)
	exploration.request_menu.connect(_open_pause)
	exploration.request_battle.connect(_on_request_battle)
	exploration.show_toast.connect(_show_toast)
	exploration.room_entered.connect(_on_room_entered)

	forge_panel.closed.connect(_close_subpanel)
	shop_panel.closed.connect(_close_subpanel)
	pause_menu.closed.connect(_close_subpanel)
	pause_menu.return_to_title_confirmed.connect(_return_to_title)

	battle.battle_ended.connect(_on_battle_ended)
	dialogue_overlay.line_changed.connect(_on_dialogue_line_changed)
	dialogue_overlay.finished.connect(_on_dialogue_finished)
	guardian_contract.guardian_chosen.connect(_on_guardian_chosen)

	title_screen.open()


func _process(delta: float) -> void:
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0:
			toast_panel.visible = false


func _on_start_new(hero_gender: String) -> void:
	GameState.start_new_game(hero_gender)
	title_screen.visible = false
	battle.set_battle_visible(false)
	exploration.set_active_visibility(true)
	exploration.input_enabled = true
	exploration.load_room("smithery")
	_play_cutscene("opening_intro")


func _on_continue() -> void:
	if GameState.load_game():
		title_screen.visible = false
		battle.set_battle_visible(false)
		exploration.set_active_visibility(true)
		exploration.input_enabled = true
		exploration.load_room(GameState.current_room_id, GameState.player_tile)


func _on_room_entered(rid: String) -> void:
	# Authentic SC2 story timing: Guardian Beast awakening triggers on first arrival at 魔剑封印湖畔 (ruins_b2)!
	if rid == "ruins_b2" and not GameState.has_guardian():
		_pending_guardian_contract = true
		_play_cutscene("guardian_awakening")


func _on_guardian_chosen(gid: String) -> void:
	GameState.contract_guardian(gid)
	var g := GameState.get_guardian()
	exploration.input_enabled = true
	exploration.refresh_hud()
	_show_toast("契约缔结成功！护卫兽【%s】加入冒险，已解锁护卫魔法 [I] / [O] 与夜间对话！" % g["name"], 4.5)


func _open_forge() -> void:
	exploration.input_enabled = false
	forge_panel.open()


func _open_shop() -> void:
	exploration.input_enabled = false
	shop_panel.open()


func _open_pause() -> void:
	exploration.input_enabled = false
	pause_menu.open()


func _close_subpanel() -> void:
	forge_panel.visible = false
	shop_panel.visible = false
	pause_menu.visible = false
	exploration.input_enabled = true
	exploration.refresh_hud()


func _return_to_title() -> void:
	forge_panel.visible = false
	shop_panel.visible = false
	pause_menu.visible = false
	dialogue_overlay.visible = false
	guardian_contract.visible = false
	battle.set_battle_visible(false)
	exploration.set_active_visibility(false)
	exploration.input_enabled = false
	title_screen.open()


func _on_night_talk() -> void:
	GameState.full_restore()
	if not GameState.has_guardian():
		_show_toast("休息完毕！生命、魔力与武器耐久已恢复。（前往魔剑封印湖畔缔结护卫兽契约后可开启夜间对话）", 3.5)
		exploration.refresh_hud()
		return
	GameState.guardian_affinity += 3
	exploration.input_enabled = false
	_current_cutscene_actors.clear()
	var g := GameState.get_guardian()
	dialogue_overlay.play_lines(_personalize_lines(g["night_dialogue"]), "res://assets/cg/night_moon_cg.png")


func _personalize_lines(lines: Array) -> Array:
	var out: Array = []
	for line in lines:
		var d: Dictionary = line.duplicate()
		if str(d.get("speaker", "")) == "艾奇" or str(d.get("actor_id", "")) == "hero":
			if str(d.get("speaker", "")) == "艾奇":
				d["speaker"] = GameState.hero_name
			if str(d.get("portrait", "")).ends_with("hero.png"):
				d["portrait"] = GameState.get_hero_portrait()
		out.append(d)
	return out


func _play_cutscene(cutscene_id: String) -> void:
	if not DataDB.cutscenes.has(cutscene_id):
		return
	var cs: Dictionary = DataDB.cutscenes[cutscene_id]
	exploration.input_enabled = false
	_current_cutscene_actors = cs.get("actors", [])
	var cg_p := "res://assets/cg/ending_moon_cg.png" if cutscene_id == "ending_victory" else ""
	dialogue_overlay.play_lines(_personalize_lines(cs["lines"]), cg_p)


func _on_dialogue_line_changed(actor_id: String) -> void:
	if not _current_cutscene_actors.is_empty():
		exploration.set_cutscene_actors(_current_cutscene_actors, actor_id)


func _on_dialogue_finished() -> void:
	_current_cutscene_actors.clear()
	exploration.set_cutscene_actors([])
	if _pending_guardian_contract:
		_pending_guardian_contract = false
		exploration.input_enabled = false
		guardian_contract.open()
		return
	if not _pending_battle.is_empty():
		var pb := _pending_battle.duplicate()
		_pending_battle.clear()
		_launch_battle(pb["enemy_id"], pb["roamer_id"], pb["is_boss"], pb["boss_flag"])
	else:
		exploration.input_enabled = true
		exploration.refresh_hud()


func _on_request_battle(enemy_id: String, roamer_id: String, is_boss: bool, boss_flag: String, cutscene_id: String) -> void:
	if cutscene_id != "" and DataDB.cutscenes.has(cutscene_id):
		_pending_battle = {
			"enemy_id": enemy_id,
			"roamer_id": roamer_id,
			"is_boss": is_boss,
			"boss_flag": boss_flag,
		}
		_play_cutscene(cutscene_id)
	else:
		_launch_battle(enemy_id, roamer_id, is_boss, boss_flag)


func _launch_battle(enemy_id: String, roamer_id: String, is_boss: bool, boss_flag: String) -> void:
	exploration.input_enabled = false
	exploration.set_active_visibility(false)
	battle.set_battle_visible(true)
	var abg: String = str(DataDB.rooms.get(exploration.room_id, {}).get("arena_bg", "ruins"))
	battle.start_battle(enemy_id, roamer_id, is_boss, boss_flag, abg)


func _on_battle_ended(summary: Dictionary) -> void:
	battle.set_battle_visible(false)
	exploration.set_active_visibility(true)
	exploration.input_enabled = true
	var victory: bool = summary["victory"]
	if victory:
		exploration.on_battle_finished(summary["roamer_id"], summary["boss_flag"], true)
		var msg := "胜利！击败 %s，获得 %d EXP / %dG" % [summary["enemy_name"], int(summary["exp"]), int(summary["gold"])]
		if summary["weapon_broken"]:
			msg += " 【武器破坏奖励】"
		if not summary["drops"].is_empty():
			msg += "\n掉落：" + "、".join(summary["drops"])
		if summary["unlocked_art"] != "":
			msg += "\n习得新秘传：【%s】!" % summary["unlocked_art"]
		if summary["unlocked_recipe"] != "":
			msg += "\n解锁传说配方：【%s】!" % summary["unlocked_recipe"]
		_show_toast(msg, 4.5)
		if summary["boss_flag"] == "boss_gourai_blade_defeated":
			_play_cutscene("ending_victory")
	else:
		exploration.load_room("smithery")
		_show_toast("战斗失利，已返回贝尔格锻造工房休整。", 3.5)


func _show_toast(msg: String, duration: float = 3.2) -> void:
	toast_lbl.text = msg
	toast_panel.visible = true
	toast_timer = duration
