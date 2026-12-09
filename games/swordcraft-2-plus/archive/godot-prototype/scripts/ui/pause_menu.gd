class_name PauseMenu
extends Control

signal closed
signal return_to_title_confirmed

var _category: String = "equip" # equip, items, guardian, arts, system
var _selected_weapon_uid: String = ""
var _content_box: VBoxContainer
var _status_lbl: Label
var _confirm_modal: PanelContainer
var _cat_buttons: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build_ui()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.02, 0.05, 0.78)
	add_child(dim)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(20, 16, 18, UIStyle.BG_PANEL_DARK))
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 60
	frame.offset_right = -60
	frame.offset_top = 38
	frame.offset_bottom = -38
	add_child(frame)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	frame.add_child(root_v)

	# Top bar
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	root_v.add_child(top)

	for cat in [["equip", "武器装备"], ["items", "道具与锻材"], ["guardian", "护卫兽"], ["arts", "秘传图鉴"], ["system", "存档与系统"]]:
		var b := Button.new()
		b.text = cat[1]
		UIStyle.style_button(b)
		var cid: String = cat[0]
		b.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click")
			_category = cid
			refresh()
		)
		top.add_child(b)
		_cat_buttons[cid] = b

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)

	var close_btn := Button.new()
	close_btn.text = "返回"
	UIStyle.style_button(close_btn, UIStyle.GOLD_BRIGHT)
	close_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click")
		closed.emit()
	)
	top.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIStyle.enable_touch_scroll(scroll)
	root_v.add_child(scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_content_box)

	_status_lbl = Label.new()
	_status_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	root_v.add_child(_status_lbl)

	# Confirmation modal for Return to Title
	_confirm_modal = PanelContainer.new()
	_confirm_modal.visible = false
	_confirm_modal.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(24, 20, 16, UIStyle.BG_OBSIDIAN))
	_confirm_modal.anchor_left = 0.30
	_confirm_modal.anchor_right = 0.70
	_confirm_modal.anchor_top = 0.34
	_confirm_modal.anchor_bottom = 0.64
	add_child(_confirm_modal)

	var cmv := VBoxContainer.new()
	cmv.alignment = BoxContainer.ALIGNMENT_CENTER
	cmv.add_theme_constant_override("separation", 18)
	_confirm_modal.add_child(cmv)

	var clbl := Label.new()
	clbl.text = "确认返回标题画面？未保存的进度将会丢失。"
	clbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	clbl.add_theme_color_override("font_color", UIStyle.IVORY)
	cmv.add_child(clbl)

	var crow := HBoxContainer.new()
	crow.alignment = BoxContainer.ALIGNMENT_CENTER
	crow.add_theme_constant_override("separation", 18)
	cmv.add_child(crow)

	var cancel_btn := Button.new()
	cancel_btn.text = "取消"
	UIStyle.style_button(cancel_btn, UIStyle.GOLD_BRIGHT)
	cancel_btn.pressed.connect(cancel_return_to_title)
	crow.add_child(cancel_btn)

	var ok_btn := Button.new()
	ok_btn.text = "返回标题"
	UIStyle.style_button(ok_btn, UIStyle.DANGER_RED)
	ok_btn.pressed.connect(func() -> void:
		_confirm_modal.visible = false
		visible = false
		return_to_title_confirmed.emit()
	)
	crow.add_child(ok_btn)


func open() -> void:
	visible = true
	_confirm_modal.visible = false
	_status_lbl.text = ""
	if _selected_weapon_uid == "" and not GameState.weapons.is_empty():
		_selected_weapon_uid = GameState.weapons[0]["uid"]
	refresh()


func request_return_to_title() -> void:
	_confirm_modal.visible = true


func cancel_return_to_title() -> void:
	_confirm_modal.visible = false


func is_confirm_visible() -> bool:
	return _confirm_modal.visible


func refresh() -> void:
	for k in _cat_buttons.keys():
		UIStyle.style_button(_cat_buttons[k], UIStyle.GOLD_BRIGHT if k == _category else Color.TRANSPARENT)
	for c in _content_box.get_children():
		c.queue_free()

	if _category == "equip":
		_render_equip()
	elif _category == "items":
		_render_items()
	elif _category == "guardian":
		_render_guardian()
	elif _category == "arts":
		_render_arts()
	elif _category == "system":
		_render_system()


func _load_icon(path: String) -> Texture2D:
	if path != "" and ResourceLoader.exists(path):
		return load(path)
	return null


func _weapon_icon_path(w: Dictionary) -> String:
	var rid: String = str(w.get("recipe_id", ""))
	if DataDB.recipes_by_id.has(rid):
		return str(DataDB.recipes_by_id[rid].get("icon", ""))
	return "res://assets/weapons/%s.png" % str(w.get("weapon_class", "sword"))


func _apply_btn_icon(btn: Button, path: String, sz: int = 28) -> void:
	var tex := _load_icon(path)
	if tex != null:
		btn.icon = tex
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", sz)
		btn.add_theme_constant_override("h_separation", 10)


func _render_equip() -> void:
	var header := Label.new()
	header.text = "Lv.%d   HP %d/%d   MP %d/%d   攻 %d / 防 %d   %d G" % [
		GameState.level, GameState.hp, GameState.get_effective_max_hp(), GameState.mp, GameState.get_effective_max_mp(),
		GameState.base_atk, GameState.base_def, GameState.gold
	]
	header.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	_content_box.add_child(header)

	if not GameState.weapons.is_empty():
		var sel := GameState.get_weapon_by_uid(_selected_weapon_uid)
		if sel.is_empty():
			_selected_weapon_uid = GameState.weapons[0]["uid"]

	# 2-column split: Left weapon list / Right weapon preview showcase
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 16)
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_child(split)

	var left_v := VBoxContainer.new()
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.add_theme_constant_override("separation", 8)
	split.add_child(left_v)

	for w in GameState.weapons:
		var st := GameState.get_weapon_stats(w)
		var is_sel: bool = (w["uid"] == _selected_weapon_uid)
		var slot_tag := ""
		for si in range(3):
			if GameState.equipped_weapon_uids[si] == w["uid"]:
				slot_tag = " [槽%d]" % (si + 1)
				break
		var wb := Button.new()
		wb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		wb.custom_minimum_size = Vector2(0, 44)
		wb.text = "%s%s   ATK %d  DUR %d/%d" % [
			GameState.get_weapon_display_name(w), slot_tag, int(st["atk"]), int(w["dur"]), int(st["max_dur"])
		]
		_apply_btn_icon(wb, _weapon_icon_path(w), 30)
		UIStyle.style_button(wb, UIStyle.GOLD_BRIGHT if is_sel else Color.TRANSPARENT)
		var uid: String = w["uid"]
		wb.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click")
			_selected_weapon_uid = uid
			refresh()
		)
		left_v.add_child(wb)

	# Right: Weapon Visual Preview Card
	var cur_w := GameState.get_weapon_by_uid(_selected_weapon_uid)
	if not cur_w.is_empty():
		var preview_card := PanelContainer.new()
		preview_card.custom_minimum_size = Vector2(400, 0)
		preview_card.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(20, 18, 16, UIStyle.BG_OBSIDIAN))
		split.add_child(preview_card)

		var pv := VBoxContainer.new()
		pv.add_theme_constant_override("separation", 10)
		preview_card.add_child(pv)

		var art_stage := PanelContainer.new()
		art_stage.add_theme_stylebox_override("panel", UIStyle.make_hud_pill(14, 14, false))
		art_stage.custom_minimum_size = Vector2(0, 136)
		pv.add_child(art_stage)

		var art_rect := TextureRect.new()
		art_rect.texture = _load_icon(_weapon_icon_path(cur_w))
		art_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art_rect.custom_minimum_size = Vector2(108, 108)
		art_stage.add_child(art_rect)

		var wc: Dictionary = DataDB.weapon_classes.get(cur_w["weapon_class"], {})
		var st := GameState.get_weapon_stats(cur_w)
		var wtitle := Label.new()
		wtitle.text = "%s（%s）" % [GameState.get_weapon_display_name(cur_w), wc.get("name", "")]
		wtitle.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
		wtitle.add_theme_font_size_override("font_size", 21)
		pv.add_child(wtitle)

		var stat_lbl := Label.new()
		stat_lbl.text = "ATK %d   DEF %d   AGL %d   DUR %d / %d" % [
			int(st["atk"]), int(st["def"]), int(st["agl"]), int(cur_w["dur"]), int(st["max_dur"])
		]
		stat_lbl.add_theme_color_override("font_color", UIStyle.IVORY)
		stat_lbl.add_theme_font_size_override("font_size", 16)
		pv.add_child(stat_lbl)

		pv.add_child(UIStyle.make_mini_bar(UIStyle.DUR_AMBER, int(st["max_dur"]), int(cur_w["dur"]), 340.0, 7.0))

		var art_name: String = DataDB.secret_arts.get(cur_w.get("secret_art_id", ""), {}).get("name", "无")
		var meta_lbl := Label.new()
		meta_lbl.text = "秘传：%s" % art_name
		if str(cur_w.get("affix_id", "")) != "" and DataDB.affixes.has(cur_w["affix_id"]):
			meta_lbl.text += "   ·   %s" % DataDB.affixes[cur_w["affix_id"]]["name"]
		meta_lbl.add_theme_color_override("font_color", UIStyle.MUTED)
		meta_lbl.add_theme_font_size_override("font_size", 15)
		pv.add_child(meta_lbl)

		var slot_row := HBoxContainer.new()
		slot_row.add_theme_constant_override("separation", 8)
		pv.add_child(slot_row)
		for slot_i in range(3):
			var sb := Button.new()
			var eq_here: bool = (GameState.equipped_weapon_uids[slot_i] == cur_w["uid"])
			sb.text = "★槽%d" % (slot_i + 1) if eq_here else "装入槽%d" % (slot_i + 1)
			sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UIStyle.style_button(sb, UIStyle.GOLD_BRIGHT if eq_here else Color.TRANSPARENT)
			var uid: String = cur_w["uid"]
			var si := slot_i
			sb.pressed.connect(func() -> void:
				GameState.equip_weapon_to_slot(uid, si)
				_status_lbl.text = "已将 %s 装备至战斗槽 %d" % [cur_w["name"], si + 1]
				refresh()
			)
			slot_row.add_child(sb)

	# Accessories
	var acc_title := Label.new()
	acc_title.text = "饰品"
	acc_title.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	_content_box.add_child(acc_title)
	for aid in GameState.owned_accessories:
		if not DataDB.accessories.has(aid):
			continue
		var acc: Dictionary = DataDB.accessories[aid]
		var is_eq: bool = (GameState.equipped_accessory_id == aid)
		var ab := Button.new()
		ab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		ab.custom_minimum_size = Vector2(0, 42)
		ab.text = "%s%s — %s" % ["★[已装备] " if is_eq else "", acc["name"], acc["desc"]]
		_apply_btn_icon(ab, str(acc.get("icon", "")), 26)
		UIStyle.style_button(ab, UIStyle.GOLD_BRIGHT if is_eq else Color.TRANSPARENT)
		var cap_aid: String = aid
		ab.pressed.connect(func() -> void:
			GameState.equip_accessory(cap_aid)
			_status_lbl.text = "已装备饰品：%s" % acc["name"]
			refresh()
		)
		_content_box.add_child(ab)


func _render_items() -> void:
	var t1 := Label.new()
	t1.text = "消耗道具"
	t1.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	_content_box.add_child(t1)

	for cid in DataDB.consumables.keys():
		var qty := int(GameState.consumables.get(cid, 0))
		if qty <= 0:
			continue
		var item: Dictionary = DataDB.consumables[cid]
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 42)
		btn.text = "%s ×%d — %s" % [item["name"], qty, item["desc"]]
		_apply_btn_icon(btn, str(item.get("icon", "")), 26)
		UIStyle.style_button(btn)
		var captured_cid: String = cid
		btn.pressed.connect(func() -> void:
			var res := GameState.use_consumable(captured_cid)
			_status_lbl.text = res["msg"]
			refresh()
		)
		_content_box.add_child(btn)

	var t2 := Label.new()
	t2.text = "持有锻造材料"
	t2.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	_content_box.add_child(t2)

	for mid in GameState.materials.keys():
		var qty := int(GameState.materials[mid])
		if qty <= 0:
			continue
		var m: Dictionary = DataDB.materials[mid]
		var af: Dictionary = DataDB.affixes[m["affix_id"]]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_content_box.add_child(row)

		var ic := TextureRect.new()
		ic.texture = _load_icon(str(m.get("icon", "")))
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.custom_minimum_size = Vector2(26, 26)
		row.add_child(ic)

		var lbl := Label.new()
		lbl.text = "%s ×%d（附加：【%s】）— %s" % [m["name"], qty, af["name"], m["desc"]]
		lbl.add_theme_color_override("font_color", UIStyle.IVORY)
		row.add_child(lbl)


func _render_guardian() -> void:
	if not GameState.has_guardian():
		var l0 := Label.new()
		l0.text = "尚未缔结护卫兽契约"
		l0.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
		_content_box.add_child(l0)
		return
	var g := GameState.get_guardian()
	var l1 := Label.new()
	l1.text = "%s（%s · %s属性）   好感度：%d" % [g["name"], g["title"], g["element"], GameState.guardian_affinity]
	l1.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	l1.add_theme_font_size_override("font_size", 22)
	_content_box.add_child(l1)

	var l2 := Label.new()
	l2.text = "%s\n\n攻击魔法 [I]：%s（MP %d）— %s\n支援魔法 [O]：%s（MP %d）— %s" % [
		g["desc"],
		g["attack_spell"]["name"], int(g["attack_spell"]["mp_cost"]), g["attack_spell"]["desc"],
		g["support_spell"]["name"], int(g["support_spell"]["mp_cost"]), g["support_spell"]["desc"],
	]
	l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l2.add_theme_color_override("font_color", UIStyle.IVORY)
	_content_box.add_child(l2)


func _render_arts() -> void:
	for aid in DataDB.secret_arts.keys():
		var art: Dictionary = DataDB.secret_arts[aid]
		var unlocked: bool = GameState.unlocked_secret_arts.get(aid, false)
		var lbl := Label.new()
		if unlocked:
			lbl.text = "★ %s（消耗 %d DUR · 伤害 %.2fx · 破武 %.2fx）— %s" % [
				art["name"], int(art["dur_cost"]), float(art["damage_mult"]), float(art["break_mult"]), art["desc"]
			]
			lbl.add_theme_color_override("font_color", UIStyle.IVORY)
		else:
			lbl.text = "？ 未解锁秘传"
			lbl.add_theme_color_override("font_color", UIStyle.MUTED)
		_content_box.add_child(lbl)


func _render_system() -> void:
	var save_btn := Button.new()
	save_btn.text = "立即保存进度"
	UIStyle.style_button(save_btn, UIStyle.GOLD_BRIGHT)
	save_btn.pressed.connect(func() -> void:
		GameState.save_game()
		_status_lbl.text = "存档已保存。"
	)
	_content_box.add_child(save_btn)

	var title_btn := Button.new()
	title_btn.text = "返回标题画面"
	UIStyle.style_button(title_btn, UIStyle.DANGER_RED)
	title_btn.pressed.connect(request_return_to_title)
	_content_box.add_child(title_btn)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _confirm_modal.visible:
			cancel_return_to_title()
		else:
			closed.emit()
		get_viewport().set_input_as_handled()
