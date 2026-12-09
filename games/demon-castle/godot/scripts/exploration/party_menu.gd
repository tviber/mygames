extends Control

signal closed
signal save_imported

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")

const LAYER_MAIN := "main"
const LAYER_ITEMS := "items"
const LAYER_ITEM_TARGET := "item_target"
const LAYER_EQUIPMENT := "equipment"
const LAYER_STATUS := "status"
const LAYER_FORMATION := "formation"
const LAYER_SYSTEM := "system"

const SLOT_NAMES := {
	"weapon": "武器",
	"armor": "防具",
	"relic": "饰品",
}

const STAT_LABELS := {
	"hp": "生命",
	"mp": "魔力",
	"atk": "攻击",
	"def": "防御",
	"mag": "魔攻",
	"mdef": "魔防",
	"spd": "速度",
	"luck": "幸运",
}

const PCT_STAT_LABELS := {
	"hp_pct": "生命上限",
	"mp_pct": "魔力上限",
	"atk_pct": "攻击",
	"mag_pct": "魔攻",
	"spd_pct": "速度",
	"crit": "暴击率",
	"dodge": "闪避率",
	"flee": "逃跑率",
}

var _selected_id := ""
var _layer := LAYER_MAIN
var _pending_item_id := ""

var _breadcrumb_label: Label
var _header_meta: Label
var _nav_buttons: Dictionary = {}
var _content_box: VBoxContainer
var _feedback_label: Label
var _back_button: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_menu() -> void:
	visible = true
	_layer = LAYER_MAIN
	_pending_item_id = ""
	var heroes := GameState.party_heroes()
	if not heroes.is_empty() and not heroes.has(_selected_id):
		_selected_id = str(heroes[0])
	_set_feedback("", true)
	_refresh()
	move_to_front()


func close_menu() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func handle_back() -> bool:
	if not visible:
		return false
	if _layer == LAYER_ITEM_TARGET:
		_pending_item_id = ""
		_layer = LAYER_ITEMS
		_set_feedback("", true)
		_refresh()
		return true
	if _layer != LAYER_MAIN:
		_layer = LAYER_MAIN
		_set_feedback("", true)
		_refresh()
		return true
	close_menu()
	return true


func _build_interface() -> void:
	var compact := UILayout.is_compact(self)
	var design := UILayout.design_size(self)
	add_child(UIStyle.make_scrim(0.66))

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(
		minf(1040.0, design.x - 24.0) if compact else minf(1060.0, design.x - 64.0),
		minf(640.0, design.y - 24.0) if compact else minf(620.0, design.y - 72.0)
	)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18,
		UIStyle.GLASS_ELEVATED,
		true
	))
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	# Top bar: breadcrumb + gold/location meta
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root.add_child(header)
	header.add_child(UIStyle.make_icon("crown", 22, UIStyle.GOLD))
	_breadcrumb_label = UIStyle.make_heading("主菜单", 26, UIStyle.TEXT)
	_breadcrumb_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_breadcrumb_label)
	_header_meta = UIStyle.make_label("", 16, UIStyle.GOLD)
	_header_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_header_meta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_header_meta)

	root.add_child(HSeparator.new())

	# Middle split: Left JRPG command sidebar + Right detail workspace
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)

	var sidebar_panel := PanelContainer.new()
	sidebar_panel.custom_minimum_size = Vector2(168.0 if compact else 192.0, 0.0)
	sidebar_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(0.05, 0.04, 0.08, 0.56),
		Color(UIStyle.GOLD, 0.16),
		14,
		false
	))
	body.add_child(sidebar_panel)

	var sidebar := VBoxContainer.new()
	sidebar.add_theme_constant_override("separation", 6)
	sidebar_panel.add_child(sidebar)

	var nav_defs := [
		[LAYER_MAIN, "队伍总览", "crown"],
		[LAYER_ITEMS, "道具", "flask"],
		[LAYER_EQUIPMENT, "装备", "sword"],
		[LAYER_STATUS, "状态技能", "scroll"],
		[LAYER_FORMATION, "编队", "shield"],
		[LAYER_SYSTEM, "系统", "settings"],
	]
	for entry in nav_defs:
		var key := str(entry[0])
		var button := Button.new()
		button.text = str(entry[1])
		button.custom_minimum_size = Vector2(0, 46)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 19)
		UIStyle.apply_button_icon(button, str(entry[2]), 18)
		button.pressed.connect(_select_layer.bind(key))
		sidebar.add_child(button)
		_nav_buttons[key] = button

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sidebar.add_child(spacer)

	var quick_save := Button.new()
	quick_save.text = "快速保存"
	quick_save.custom_minimum_size = Vector2(0, 44)
	quick_save.alignment = HORIZONTAL_ALIGNMENT_LEFT
	quick_save.focus_mode = Control.FOCUS_NONE
	quick_save.add_theme_font_size_override("font_size", 17)
	UIStyle.apply_button_icon(quick_save, "save", 16)
	quick_save.pressed.connect(_save_game)
	sidebar.add_child(quick_save)

	# Right workspace scroll
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	body.add_child(scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_content_box)

	root.add_child(HSeparator.new())

	# Footer: feedback + contextual Back/Close button
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	root.add_child(footer)
	_feedback_label = UIStyle.make_label("", 16, UIStyle.SAGE_SOFT)
	_feedback_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_feedback_label)

	_back_button = Button.new()
	_back_button.text = "返回探索"
	_back_button.custom_minimum_size = Vector2(150, 44)
	_back_button.focus_mode = Control.FOCUS_NONE
	_back_button.add_theme_font_size_override("font_size", 18)
	UIStyle.apply_button_icon(_back_button, "back", 18)
	_back_button.pressed.connect(_on_back_pressed)
	footer.add_child(_back_button)


func _select_layer(next_layer: String) -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("confirm")
	_pending_item_id = ""
	_layer = next_layer
	_set_feedback("", true)
	_refresh()


func _on_back_pressed() -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("cancel")
	handle_back()


func _refresh() -> void:
	if _content_box == null:
		return
	var heroes := GameState.party_heroes()
	if not heroes.is_empty() and not heroes.has(_selected_id):
		_selected_id = str(heroes[0])
	var current_room_data := DataDB.room(GameState.current_room)
	var room_name := str(current_room_data.get("name", GameState.current_room))
	_header_meta.text = "%s  ·  金币 %d G  ·  探索 %d 室" % [
		room_name,
		GameState.gold,
		GameState.visited.size(),
	]
	_update_nav_styles()
	_update_breadcrumb_and_back()
	UIStyle.clear_children(_content_box)
	match _layer:
		LAYER_ITEMS:
			_build_items_view()
		LAYER_ITEM_TARGET:
			_build_item_target_view()
		LAYER_EQUIPMENT:
			_build_equipment_view()
		LAYER_STATUS:
			_build_status_view()
		LAYER_FORMATION:
			_build_formation_view()
		LAYER_SYSTEM:
			_build_system_view()
		_:
			_build_main_overview()


func _update_nav_styles() -> void:
	var active_nav := LAYER_ITEMS if _layer == LAYER_ITEM_TARGET else _layer
	for key in _nav_buttons.keys():
		var button: Button = _nav_buttons[key]
		var selected := str(key) == active_nav
		var fill := Color(0.874, 0.741, 0.510, 0.18) if selected else Color(1, 1, 1, 0.03)
		var border := Color(UIStyle.GOLD, 0.45) if selected else Color.TRANSPARENT
		button.add_theme_stylebox_override("normal", UIStyle.button_style(fill, border, 12))
		button.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT if selected else UIStyle.TEXT)


func _update_breadcrumb_and_back() -> void:
	match _layer:
		LAYER_MAIN:
			_breadcrumb_label.text = "队伍总览"
			_back_button.text = "返回探索"
		LAYER_ITEMS:
			_breadcrumb_label.text = "主菜单  ›  道具"
			_back_button.text = "返回主菜单"
		LAYER_ITEM_TARGET:
			var item_name := str(DataDB.items.get(_pending_item_id, {}).get("name", "道具"))
			_breadcrumb_label.text = "主菜单  ›  道具  ›  使用 %s" % item_name
			_back_button.text = "返回道具栏"
		LAYER_EQUIPMENT:
			_breadcrumb_label.text = "主菜单  ›  装备"
			_back_button.text = "返回主菜单"
		LAYER_STATUS:
			_breadcrumb_label.text = "主菜单  ›  状态与技能"
			_back_button.text = "返回主菜单"
		LAYER_FORMATION:
			_breadcrumb_label.text = "主菜单  ›  编队"
			_back_button.text = "返回主菜单"
		LAYER_SYSTEM:
			_breadcrumb_label.text = "主菜单  ›  系统"
			_back_button.text = "返回主菜单"


func _build_main_overview() -> void:
	var intro := UIStyle.make_label("出战队列（最多 3 人参战，点击角色可查看详细状态）", 15, UIStyle.TEXT_MUTED)
	_content_box.add_child(intro)
	var active := GameState.active_heroes()
	for raw_id in active:
		var hero_id := str(raw_id)
		_content_box.add_child(_make_hero_card(hero_id, true, func() -> void:
			_selected_id = hero_id
			_select_layer(LAYER_STATUS)
		))
	var standby: Array = []
	for raw_id in GameState.party_heroes():
		var hero_id := str(raw_id)
		if not active.has(hero_id):
			standby.append(hero_id)
	if not standby.is_empty():
		_content_box.add_child(UIStyle.make_label("待命同伴", 15, UIStyle.TEXT_MUTED))
		for raw_id in standby:
			var hero_id := str(raw_id)
			_content_box.add_child(_make_hero_card(hero_id, false, func() -> void:
				_selected_id = hero_id
				_select_layer(LAYER_STATUS)
			))


func _build_items_view() -> void:
	var consumables: Array = []
	var key_items: Array = []
	for raw_id in GameState.inventory.keys():
		var item_id := str(raw_id)
		var count := GameState.item_count(item_id)
		if count <= 0:
			continue
		var item: Dictionary = DataDB.items.get(item_id, {})
		if item.is_empty():
			continue
		if str(item.get("category", "")) == "consumable" and item.has("use"):
			consumables.append(item_id)
		else:
			key_items.append(item_id)

	_content_box.add_child(UIStyle.make_label("消耗品（点击道具后选择使用对象）", 15, UIStyle.GOLD))
	if consumables.is_empty():
		_content_box.add_child(UIStyle.make_label("背包中暂无可用消耗品。", 16, UIStyle.TEXT_MUTED))
	else:
		for item_id in consumables:
			var item: Dictionary = DataDB.items[item_id]
			var count := GameState.item_count(item_id)
			var row_panel := PanelContainer.new()
			row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
			_content_box.add_child(row_panel)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			row_panel.add_child(row)
			var icon := UIStyle.make_item_icon(item_id, 28, UIStyle.SAGE_SOFT)
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(icon)
			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info.add_theme_constant_override("separation", 2)
			row.add_child(info)
			info.add_child(UIStyle.make_label("%s  ×%d" % [str(item.get("name", item_id)), count], 18, UIStyle.TEXT))
			var desc := UIStyle.make_label(str(item.get("description", "")), 14, UIStyle.TEXT_MUTED)
			desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(desc)
			var use_btn := Button.new()
			use_btn.text = "使用"
			use_btn.custom_minimum_size = Vector2(96, 42)
			use_btn.focus_mode = Control.FOCUS_NONE
			use_btn.add_theme_font_size_override("font_size", 17)
			use_btn.pressed.connect(_begin_item_target.bind(item_id))
			row.add_child(use_btn)

	if not key_items.is_empty():
		_content_box.add_child(UIStyle.make_label("重要物品与圣印", 15, UIStyle.STEEL_SOFT))
		for item_id in key_items:
			var item: Dictionary = DataDB.items[item_id]
			var count := GameState.item_count(item_id)
			var row_panel := PanelContainer.new()
			row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
			_content_box.add_child(row_panel)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			row_panel.add_child(row)
			row.add_child(UIStyle.make_item_icon(item_id, 26, UIStyle.GOLD))
			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(info)
			info.add_child(UIStyle.make_label("%s  ×%d" % [str(item.get("name", item_id)), count], 17, UIStyle.TEXT))
			var desc := UIStyle.make_label(str(item.get("description", "")), 14, UIStyle.TEXT_MUTED)
			desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(desc)


func _begin_item_target(item_id: String) -> void:
	UIStyle.haptic_tap()
	AudioManager.play_sfx("confirm")
	_pending_item_id = item_id
	_layer = LAYER_ITEM_TARGET
	_set_feedback("请选择要使用「%s」的同伴。" % str(DataDB.items.get(item_id, {}).get("name", item_id)), true)
	_refresh()


func _build_item_target_view() -> void:
	var item: Dictionary = DataDB.items.get(_pending_item_id, {})
	var count := GameState.item_count(_pending_item_id)
	if item.is_empty() or count <= 0:
		_layer = LAYER_ITEMS
		_refresh()
		return
	var banner := PanelContainer.new()
	banner.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(0.874, 0.741, 0.510, 0.12),
		Color(UIStyle.GOLD, 0.35),
		12,
		false
	))
	_content_box.add_child(banner)
	var banner_row := HBoxContainer.new()
	banner_row.add_theme_constant_override("separation", 10)
	banner.add_child(banner_row)
	banner_row.add_child(UIStyle.make_item_icon(_pending_item_id, 26, UIStyle.GOLD_BRIGHT))
	banner_row.add_child(UIStyle.make_label(
		"%s（剩余 ×%d）  —  %s" % [
			str(item.get("name", _pending_item_id)),
			count,
			str(item.get("description", "")),
		],
		16,
		UIStyle.TEXT
	))

	_content_box.add_child(UIStyle.make_label("点击下方同伴立即使用：", 15, UIStyle.TEXT_MUTED))
	for raw_id in GameState.party_heroes():
		var hero_id := str(raw_id)
		var is_active := GameState.active_party.has(hero_id)
		_content_box.add_child(_make_hero_card(hero_id, is_active, func() -> void:
			_apply_item_to_hero(hero_id)
		, "使用"))


func _apply_item_to_hero(hero_id: String) -> void:
	UIStyle.haptic_tap()
	var result := GameState.use_item_on_hero(_pending_item_id, hero_id)
	var ok := bool(result.get("ok", false))
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback(str(result.get("message", "")), ok)
	if GameState.item_count(_pending_item_id) <= 0:
		_pending_item_id = ""
		_layer = LAYER_ITEMS
	_refresh()


func _build_equipment_view() -> void:
	_content_box.add_child(_make_hero_selector_bar())
	if _selected_id.is_empty() or not GameState.party.has(_selected_id):
		return
	var hero: Dictionary = GameState.party[_selected_id]
	var equipped: Dictionary = hero.get("equipment", {})
	var cur_stats := GameState.effective_hero_stats(_selected_id)

	_content_box.add_child(UIStyle.make_label("当前装备", 15, UIStyle.GOLD))
	var slots_row := HBoxContainer.new()
	slots_row.add_theme_constant_override("separation", 8)
	_content_box.add_child(slots_row)
	for slot in ["weapon", "armor", "relic"]:
		var eq_id := str(equipped.get(slot, ""))
		var piece: Dictionary = DataDB.equipment.get(eq_id, {})
		var slot_card := PanelContainer.new()
		slot_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		slots_row.add_child(slot_card)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		slot_card.add_child(box)
		box.add_child(UIStyle.make_label(str(SLOT_NAMES.get(slot, slot)), 13, UIStyle.GOLD))
		box.add_child(UIStyle.make_label(
			str(piece.get("name", "未装备")),
			17,
			UIStyle.TEXT if not piece.is_empty() else UIStyle.TEXT_MUTED
		))
		if not piece.is_empty():
			var summary := _equipment_detail_text(piece)
			var sum_lbl := UIStyle.make_label(summary, 13, UIStyle.TEXT_MUTED)
			sum_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(sum_lbl)

	_content_box.add_child(UIStyle.make_label("背包中的可更换装备（显示换装后的属性变化）", 15, UIStyle.GOLD))
	var any := false
	for raw_eq_id in GameState.equipment_bag.keys():
		var eq_id := str(raw_eq_id)
		var count := int(GameState.equipment_bag.get(eq_id, 0))
		if count <= 0:
			continue
		var piece: Dictionary = DataDB.equipment.get(eq_id, {})
		if piece.is_empty():
			continue
		var allowed_heroes: Variant = piece.get("heroes", [])
		if allowed_heroes is Array and not allowed_heroes.is_empty() and not allowed_heroes.has(_selected_id):
			continue
		any = true
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		_content_box.add_child(row_panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)
		var slot_label := str(SLOT_NAMES.get(str(piece.get("slot", "")), "装备"))
		info.add_child(UIStyle.make_label(
			"[%s] %s  ×%d" % [slot_label, str(piece.get("name", eq_id)), count],
			17,
			UIStyle.TEXT
		))
		var detail_text := _equipment_detail_text(piece)
		if not detail_text.is_empty():
			var detail_lbl := UIStyle.make_label(detail_text, 14, UIStyle.TEXT_MUTED)
			detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(detail_lbl)
		var diff_text := _stat_diff_preview(_selected_id, eq_id, cur_stats)
		if not diff_text.is_empty():
			var diff_label := UIStyle.make_label(
				"换装变化：" + diff_text,
				14,
				UIStyle.SAGE_SOFT if "+" in diff_text else UIStyle.BLOOD_SOFT
			)
			diff_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(diff_label)
		var equip_btn := Button.new()
		equip_btn.text = "装备"
		equip_btn.custom_minimum_size = Vector2(92, 42)
		equip_btn.focus_mode = Control.FOCUS_NONE
		equip_btn.add_theme_font_size_override("font_size", 17)
		equip_btn.pressed.connect(_equip.bind(eq_id))
		row.add_child(equip_btn)

	if not any:
		_content_box.add_child(UIStyle.make_label("当前没有适合该角色更换的装备。", 16, UIStyle.TEXT_MUTED))


func _equip(equipment_id: String) -> void:
	if _selected_id.is_empty():
		return
	var result := GameState.equip_item(_selected_id, equipment_id)
	var ok := bool(result.get("ok", false))
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback(str(result.get("message", "")), ok)
	_refresh()


func _build_status_view() -> void:
	_content_box.add_child(_make_hero_selector_bar())
	if _selected_id.is_empty() or not GameState.party.has(_selected_id):
		return
	var hero: Dictionary = GameState.party[_selected_id]
	var def: Dictionary = DataDB.characters.get(_selected_id, {})
	var stats := GameState.effective_hero_stats(_selected_id)
	var level := int(hero.get("level", 1))
	var xp := int(hero.get("xp", 0))
	var next_xp := GameState.xp_for_next_level(level)

	_content_box.add_child(_make_hero_card(_selected_id, GameState.active_party.has(_selected_id), Callable()))

	var stat_panel := PanelContainer.new()
	stat_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	_content_box.add_child(stat_panel)
	var stat_grid := GridContainer.new()
	stat_grid.columns = 4
	stat_grid.add_theme_constant_override("h_separation", 18)
	stat_grid.add_theme_constant_override("v_separation", 8)
	stat_panel.add_child(stat_grid)
	for key in ["atk", "def", "mag", "mdef", "spd", "luck"]:
		stat_grid.add_child(UIStyle.make_label(
			"%s  %d" % [str(STAT_LABELS.get(key, key)), int(stats.get(key, 0))],
			16,
			UIStyle.TEXT
		))
	var luck_val := maxi(0, int(stats.get("luck", 0)))
	var crit_bonus := int(stats.get("crit_bonus", 0))
	var crit_pct := clampf(4.5 + float(luck_val) * 0.35 + float(crit_bonus), 3.0, 75.0)
	var dodge_pct := clampi(int(stats.get("dodge_bonus", 0)), 0, 70)
	var flee_bonus := int(stats.get("flee_bonus", 0))
	stat_grid.add_child(UIStyle.make_label(
		"暴击率  %.1f%%" % crit_pct,
		16,
		UIStyle.GOLD_BRIGHT if crit_bonus > 0 else UIStyle.TEXT
	))
	stat_grid.add_child(UIStyle.make_label(
		"闪避率  %d%%" % dodge_pct,
		16,
		UIStyle.SAGE_SOFT if dodge_pct > 0 else UIStyle.TEXT
	))
	stat_grid.add_child(UIStyle.make_label(
		"逃跑加成  +%d%%" % flee_bonus if flee_bonus > 0 else "逃跑加成  0%",
		16,
		UIStyle.STEEL_SOFT if flee_bonus > 0 else UIStyle.TEXT_MUTED
	))
	stat_grid.add_child(UIStyle.make_label(
		"升级经验  %d / %d" % [xp, next_xp] if level < GameState.MAX_LEVEL else "已达最高等级",
		16,
		UIStyle.GOLD
	))

	_content_box.add_child(UIStyle.make_label("已习得技能", 15, UIStyle.GOLD))
	var unlocks: Array = def.get("unlocks", [])
	var skill_count := 0
	for raw_unlock in unlocks:
		if not (raw_unlock is Dictionary):
			continue
		var unlock: Dictionary = raw_unlock
		var req_lv := int(unlock.get("level", 1))
		var skill_id := str(unlock.get("skill", ""))
		var skill: Dictionary = DataDB.skills.get(skill_id, {})
		if skill.is_empty():
			continue
		var unlocked := level >= req_lv
		if unlocked:
			skill_count += 1
		var s_panel := PanelContainer.new()
		s_panel.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 12))
		_content_box.add_child(s_panel)
		var s_row := HBoxContainer.new()
		s_row.add_theme_constant_override("separation", 10)
		s_panel.add_child(s_row)
		var title_text := str(skill.get("name", skill_id))
		if not unlocked:
			title_text += "（Lv.%d 习得）" % req_lv
		var s_info := VBoxContainer.new()
		s_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s_row.add_child(s_info)
		s_info.add_child(UIStyle.make_label(title_text, 17, UIStyle.TEXT if unlocked else UIStyle.TEXT_MUTED))
		var desc := UIStyle.make_label(str(skill.get("description", "")), 14, UIStyle.TEXT_MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s_info.add_child(desc)
		var mp_label := UIStyle.make_label("MP %d" % int(skill.get("mp", 0)), 15, UIStyle.STEEL_SOFT if unlocked else UIStyle.TEXT_DIM)
		mp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		s_row.add_child(mp_label)
	if skill_count == 0 and unlocks.is_empty():
		_content_box.add_child(UIStyle.make_label("暂无技能数据。", 15, UIStyle.TEXT_MUTED))


func _build_formation_view() -> void:
	_content_box.add_child(UIStyle.make_label("调整出战成员（最多 3 人）与探索领队", 15, UIStyle.GOLD))
	var heroes := GameState.party_heroes()
	for raw_id in heroes:
		var hero_id := str(raw_id)
		var is_active := GameState.active_party.has(hero_id)
		var is_leader := not GameState.active_party.is_empty() and str(GameState.active_party[0]) == hero_id
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", UIStyle.row_style(is_leader, UIStyle.ROW_SOFT, 14))
		_content_box.add_child(row_panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)
		var def: Dictionary = DataDB.characters.get(hero_id, {})
		var hero: Dictionary = GameState.party[hero_id]
		var stats := GameState.effective_hero_stats(hero_id)
		var badge := "领队" if is_leader else ("出战" if is_active else "待命")
		var badge_color := UIStyle.GOLD_BRIGHT if is_leader else (UIStyle.SAGE_SOFT if is_active else UIStyle.TEXT_MUTED)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		info.add_child(UIStyle.make_label(
			"%s  Lv.%d  [%s]" % [str(def.get("name", hero_id)), int(hero.get("level", 1)), badge],
			18,
			badge_color
		))
		info.add_child(UIStyle.make_label(
			"HP %d/%d   MP %d/%d   %s" % [
				int(hero.get("hp", 0)),
				int(stats.get("hp", 1)),
				int(hero.get("mp", 0)),
				int(stats.get("mp", 0)),
				str(def.get("title", "")),
			],
			14,
			UIStyle.TEXT_MUTED
		))
		if not is_leader:
			var leader_btn := Button.new()
			leader_btn.text = "设为领队"
			leader_btn.custom_minimum_size = Vector2(104, 42)
			leader_btn.focus_mode = Control.FOCUS_NONE
			leader_btn.add_theme_font_size_override("font_size", 16)
			leader_btn.pressed.connect(_set_leader.bind(hero_id))
			row.add_child(leader_btn)
		var toggle_btn := Button.new()
		toggle_btn.text = "设为待命" if is_active else "加入出战"
		toggle_btn.custom_minimum_size = Vector2(104, 42)
		toggle_btn.focus_mode = Control.FOCUS_NONE
		toggle_btn.add_theme_font_size_override("font_size", 16)
		toggle_btn.pressed.connect(_toggle_member.bind(hero_id))
		row.add_child(toggle_btn)


func _build_system_view() -> void:
	_content_box.add_child(UIStyle.make_label("存档与音频设置", 15, UIStyle.GOLD))
	var save_btn := Button.new()
	save_btn.text = "立即保存进度"
	save_btn.custom_minimum_size = Vector2(0, 48)
	save_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.add_theme_font_size_override("font_size", 18)
	UIStyle.apply_button_icon(save_btn, "save", 18)
	save_btn.pressed.connect(_save_game)
	_content_box.add_child(save_btn)

	_content_box.add_child(_make_volume_control_row(
		"背景音乐（BGM）",
		AudioManager.get_music_volume(),
		func(vol: float) -> void:
			AudioManager.set_music_volume(vol)
			GameState.save_game()
			var pct := roundi(vol * 100.0)
			_set_feedback("背景音乐音量：%s" % ("静音" if pct <= 0 else "%d%%" % pct), true)
	))

	_content_box.add_child(_make_volume_control_row(
		"音效（SFX）",
		AudioManager.get_sfx_volume(),
		func(vol: float) -> void:
			AudioManager.set_sfx_volume(vol)
			GameState.save_game()
			if vol > 0.001:
				AudioManager.play_sfx("cursor")
			var pct := roundi(vol * 100.0)
			_set_feedback("音效音量：%s" % ("静音" if pct <= 0 else "%d%%" % pct), true)
	))

	_content_box.add_child(UIStyle.make_label("存档导入 / 导出（JSON 文本）", 15, UIStyle.GOLD))
	var transfer_card := PanelContainer.new()
	transfer_card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	_content_box.add_child(transfer_card)
	var transfer_col := VBoxContainer.new()
	transfer_col.add_theme_constant_override("separation", 8)
	transfer_card.add_child(transfer_col)

	var transfer_text := TextEdit.new()
	transfer_text.name = "SaveTransferText"
	transfer_text.placeholder_text = "点击「导出存档」生成 JSON 并复制到剪贴板，或在此粘贴存档 JSON 后点击「导入存档」…"
	transfer_text.custom_minimum_size = Vector2(0, 96)
	transfer_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	transfer_text.add_theme_font_size_override("font_size", 14)
	transfer_col.add_child(transfer_text)

	var transfer_btns := HBoxContainer.new()
	transfer_btns.add_theme_constant_override("separation", 10)
	transfer_col.add_child(transfer_btns)

	var export_btn := Button.new()
	export_btn.text = "导出存档（并复制）"
	export_btn.custom_minimum_size = Vector2(180, 42)
	export_btn.focus_mode = Control.FOCUS_NONE
	export_btn.add_theme_font_size_override("font_size", 16)
	export_btn.pressed.connect(func() -> void:
		var exported := GameState.export_save_json()
		transfer_text.text = exported
		DisplayServer.clipboard_set(exported)
		AudioManager.play_sfx("confirm")
		_set_feedback("已导出存档并复制到剪贴板（%d 字符）。" % exported.length(), true)
	)
	transfer_btns.add_child(export_btn)

	var paste_btn := Button.new()
	paste_btn.text = "粘贴剪贴板"
	paste_btn.custom_minimum_size = Vector2(126, 42)
	paste_btn.focus_mode = Control.FOCUS_NONE
	paste_btn.add_theme_font_size_override("font_size", 16)
	paste_btn.pressed.connect(func() -> void:
		var clip := DisplayServer.clipboard_get()
		transfer_text.text = clip
		AudioManager.play_sfx("cursor")
		_set_feedback("已从剪贴板粘贴内容。" if not clip.is_empty() else "剪贴板为空。", not clip.is_empty())
	)
	transfer_btns.add_child(paste_btn)

	var import_btn := Button.new()
	import_btn.text = "导入存档"
	import_btn.custom_minimum_size = Vector2(126, 42)
	import_btn.focus_mode = Control.FOCUS_NONE
	import_btn.add_theme_font_size_override("font_size", 16)
	import_btn.pressed.connect(func() -> void:
		var res := GameState.import_save_json(transfer_text.text)
		var ok := bool(res.get("ok", false))
		AudioManager.play_sfx("confirm" if ok else "cancel")
		_set_feedback(str(res.get("message", "")), ok)
		if ok:
			save_imported.emit()
	)
	transfer_btns.add_child(import_btn)

	var tips := UIStyle.make_label(
		"操作提示：方向键 / WASD 或触屏滑动移动 · 空格 / E / 回车互动 · M / Esc 打开或逐层返回菜单 · 升级自动恢复全部 HP/MP。",
		15,
		UIStyle.TEXT_MUTED
	)
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content_box.add_child(tips)


func _make_volume_control_row(title_text: String, initial_volume: float, on_changed: Callable) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var title_lbl := UIStyle.make_label(title_text, 17, UIStyle.TEXT)
	title_lbl.custom_minimum_size = Vector2(150, 0)
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title_lbl)

	var value_lbl := UIStyle.make_label("", 16, UIStyle.GOLD)
	value_lbl.custom_minimum_size = Vector2(58, 0)
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 5.0
	slider.value = roundf(clampf(initial_volume, 0.0, 1.0) * 100.0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(140, 32)
	slider.focus_mode = Control.FOCUS_NONE

	var update_label := func(pct_val: float) -> void:
		var pct := roundi(pct_val)
		value_lbl.text = "静音" if pct <= 0 else "%d%%" % pct
		value_lbl.add_theme_color_override("font_color", UIStyle.TEXT_MUTED if pct <= 0 else UIStyle.GOLD)
	update_label.call(slider.value)

	var minus_btn := Button.new()
	minus_btn.text = "－"
	minus_btn.custom_minimum_size = Vector2(44, 40)
	minus_btn.focus_mode = Control.FOCUS_NONE
	minus_btn.add_theme_font_size_override("font_size", 18)
	minus_btn.pressed.connect(func() -> void:
		slider.value = maxf(0.0, slider.value - 10.0)
	)
	row.add_child(minus_btn)
	row.add_child(slider)

	var plus_btn := Button.new()
	plus_btn.text = "＋"
	plus_btn.custom_minimum_size = Vector2(44, 40)
	plus_btn.focus_mode = Control.FOCUS_NONE
	plus_btn.add_theme_font_size_override("font_size", 18)
	plus_btn.pressed.connect(func() -> void:
		slider.value = minf(100.0, slider.value + 10.0)
	)
	row.add_child(plus_btn)
	row.add_child(value_lbl)

	slider.value_changed.connect(func(next_pct: float) -> void:
		update_label.call(next_pct)
		if on_changed.is_valid():
			on_changed.call(clampf(next_pct / 100.0, 0.0, 1.0))
	)
	return card


func _make_hero_selector_bar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	for raw_id in GameState.party_heroes():
		var hero_id := str(raw_id)
		var def: Dictionary = DataDB.characters.get(hero_id, {})
		var btn := Button.new()
		btn.text = str(def.get("name", hero_id))
		btn.custom_minimum_size = Vector2(96, 40)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 17)
		var selected := hero_id == _selected_id
		btn.add_theme_stylebox_override("normal", UIStyle.button_style(
			Color(0.874, 0.741, 0.510, 0.22) if selected else UIStyle.ROW_SOFT,
			Color(UIStyle.GOLD, 0.45) if selected else Color.TRANSPARENT,
			12
		))
		btn.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT if selected else UIStyle.TEXT)
		btn.pressed.connect(func() -> void:
			_selected_id = hero_id
			_refresh()
		)
		bar.add_child(btn)
	return bar


func _make_hero_card(hero_id: String, is_active: bool, on_click: Callable, action_text: String = "") -> PanelContainer:
	var hero: Dictionary = GameState.party.get(hero_id, {})
	var def: Dictionary = DataDB.characters.get(hero_id, {})
	var stats := GameState.effective_hero_stats(hero_id)
	var hp := int(hero.get("hp", 0))
	var max_hp := maxi(1, int(stats.get("hp", 1)))
	var mp := int(hero.get("mp", 0))
	var max_mp := maxi(0, int(stats.get("mp", 0)))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.row_style(false, UIStyle.ROW_SOFT, 14))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var portrait_path := "res://assets/characters/%s/portrait.png" % hero_id
	if ResourceLoader.exists(portrait_path):
		var tex := TextureRect.new()
		tex.texture = load(portrait_path)
		tex.custom_minimum_size = Vector2(56, 56)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(tex)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	info.add_child(top)
	var status_tag := "倒下" if hp <= 0 else ("出战" if is_active else "待命")
	top.add_child(UIStyle.make_heading(str(def.get("name", hero_id)), 19, UIStyle.TEXT))
	top.add_child(UIStyle.make_label("Lv.%d" % int(hero.get("level", 1)), 15, UIStyle.GOLD))
	top.add_child(UIStyle.make_label(
		status_tag,
		14,
		UIStyle.BLOOD_SOFT if hp <= 0 else (UIStyle.SAGE_SOFT if is_active else UIStyle.TEXT_MUTED)
	))

	var bars := HBoxContainer.new()
	bars.add_theme_constant_override("separation", 16)
	info.add_child(bars)
	bars.add_child(_make_bar_block("HP", hp, max_hp, UIStyle.BLOOD))
	bars.add_child(_make_bar_block("MP", mp, maxi(1, max_mp), UIStyle.STEEL))

	if on_click.is_valid():
		var btn := Button.new()
		btn.text = action_text if not action_text.is_empty() else "详情"
		btn.custom_minimum_size = Vector2(88, 42)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 17)
		btn.pressed.connect(on_click)
		row.add_child(btn)
	return card


func _make_bar_block(tag: String, value: int, maximum: int, color: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	row.add_child(UIStyle.make_label(tag, 13, color))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = float(maxi(1, maximum))
	bar.value = float(clampi(value, 0, maxi(1, maximum)))
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.custom_minimum_size = Vector2(72, 7)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	row.add_child(UIStyle.make_label("%d/%d" % [value, maximum], 14, UIStyle.TEXT_MUTED))
	return row


func _stat_diff_preview(hero_id: String, equipment_id: String, current_stats: Dictionary) -> String:
	var hero: Dictionary = GameState.party.get(hero_id, {}).duplicate(true)
	var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
	if hero.is_empty() or piece.is_empty():
		return ""
	var slot := str(piece.get("slot", ""))
	if slot.is_empty():
		return ""
	hero["equipment"][slot] = equipment_id
	var next_stats := GameState.effective_hero_stats_for(hero_id, hero)
	var parts: Array[String] = []
	for stat in ["atk", "def", "mag", "mdef", "spd", "hp", "mp"]:
		var diff := int(next_stats.get(stat, 0)) - int(current_stats.get(stat, 0))
		if diff != 0:
			parts.append("%s %+d" % [str(STAT_LABELS.get(stat, stat)), diff])
	for h_pair in [["crit_bonus", "暴击率"], ["dodge_bonus", "闪避率"], ["flee_bonus", "逃跑率"]]:
		var hkey := str(h_pair[0])
		var diff := int(next_stats.get(hkey, 0)) - int(current_stats.get(hkey, 0))
		if diff != 0:
			parts.append("%s %+d%%" % [str(h_pair[1]), diff])
	return "  ".join(parts)


func _bonus_summary(bonus: Dictionary, slot: String = "") -> String:
	var parts: Array[String] = []
	for key in bonus.keys():
		var k := str(key)
		var val := int(bonus[key])
		if val == 0:
			continue
		if PCT_STAT_LABELS.has(k):
			parts.append("%s %+d%%" % [str(PCT_STAT_LABELS[k]), val])
		elif k == "mag" and slot == "armor":
			parts.append("魔防 %+d" % val)
		elif STAT_LABELS.has(k):
			parts.append("%s %+d" % [str(STAT_LABELS[k]), val])
	return "  ".join(parts)


func _equipment_detail_text(piece: Dictionary) -> String:
	var bonus_txt := _bonus_summary(piece.get("bonus", {}), str(piece.get("slot", "")))
	var desc := str(piece.get("description", "")).strip_edges()
	if not bonus_txt.is_empty():
		return bonus_txt
	return desc


func _toggle_member(hero_id: String) -> void:
	var result := GameState.toggle_active_member(hero_id)
	AudioManager.play_sfx("confirm" if bool(result.get("ok", false)) else "cancel")
	_set_feedback(str(result.get("message", "")), bool(result.get("ok", false)))
	_refresh()


func _set_leader(hero_id: String) -> void:
	var result := GameState.set_party_leader(hero_id)
	AudioManager.play_sfx("confirm" if bool(result.get("ok", false)) else "cancel")
	_set_feedback(str(result.get("message", "")), bool(result.get("ok", false)))
	_refresh()


func _save_game() -> void:
	var ok := GameState.save_game()
	AudioManager.play_sfx("confirm" if ok else "cancel")
	_set_feedback("游戏进度已保存。" if ok else "保存失败。", ok)


func _set_feedback(message: String, ok: bool) -> void:
	if _feedback_label == null:
		return
	_feedback_label.text = message
	_feedback_label.add_theme_color_override("font_color", UIStyle.SAGE_SOFT if ok else UIStyle.BLOOD_SOFT)
