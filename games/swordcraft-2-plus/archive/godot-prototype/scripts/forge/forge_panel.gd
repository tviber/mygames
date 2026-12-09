class_name ForgePanel
extends Control

signal closed

var _mode: String = "forge" # forge, enhance, dismantle, arts
var _class_filter: String = "sword"
var _selected_recipe_id: String = "iron_sword"
var _selected_extra_mat: String = ""
var _selected_weapon_uid: String = ""

var _filter_bar: HBoxContainer
var _filter_buttons: Dictionary = {}
var _list_box: VBoxContainer
var _detail_box: VBoxContainer
var _header_gold: Label
var _status_lbl: Label
var _tab_buttons: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.02, 0.05, 0.78)
	add_child(dim)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(20, 16, 18, UIStyle.BG_PANEL_DARK))
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 44
	frame.offset_right = -44
	frame.offset_top = 34
	frame.offset_bottom = -34
	add_child(frame)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	frame.add_child(root_v)

	# Header bar
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	root_v.add_child(top)

	var title := Label.new()
	title.text = "锻造工房"
	title.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	title.add_theme_font_size_override("font_size", 24)
	top.add_child(title)

	for tab in [["forge", "锻造"], ["enhance", "强化"], ["dismantle", "解体"], ["arts", "秘传"]]:
		var b := Button.new()
		b.text = tab[1]
		UIStyle.style_button(b)
		var m: String = tab[0]
		b.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click")
			_mode = m
			refresh()
		)
		top.add_child(b)
		_tab_buttons[m] = b

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)

	_header_gold = Label.new()
	_header_gold.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	top.add_child(_header_gold)

	var close_btn := Button.new()
	close_btn.text = "返回"
	UIStyle.style_button(close_btn)
	close_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click")
		closed.emit()
	)
	top.add_child(close_btn)

	# Body split: Left list / Right detail
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root_v.add_child(body)

	var left_col := VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(456, 0)
	left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 8)
	body.add_child(left_col)

	_filter_bar = HBoxContainer.new()
	_filter_bar.add_theme_constant_override("separation", 4)
	left_col.add_child(_filter_bar)
	for fc in [["sword", "剑"], ["axe", "斧"], ["spear", "枪"], ["knuckle", "拳套"], ["drill", "钻头"], ["bow", "弓"]]:
		var fb := Button.new()
		fb.text = fc[1]
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.add_theme_font_size_override("font_size", 15)
		UIStyle.style_button(fb)
		var cls_id: String = fc[0]
		fb.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click")
			_class_filter = cls_id
			refresh()
		)
		_filter_bar.add_child(fb)
		_filter_buttons[cls_id] = fb

	var left_scroll := ScrollContainer.new()
	left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIStyle.enable_touch_scroll(left_scroll)
	left_col.add_child(left_scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	left_scroll.add_child(_list_box)

	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(18, 16, 16, UIStyle.BG_OBSIDIAN))
	body.add_child(right_panel)

	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIStyle.enable_touch_scroll(right_scroll)
	right_panel.add_child(right_scroll)

	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 10)
	right_scroll.add_child(_detail_box)

	_status_lbl = Label.new()
	_status_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	root_v.add_child(_status_lbl)


func open() -> void:
	visible = true
	_status_lbl.text = ""
	if not GameState.weapons.is_empty():
		_selected_weapon_uid = GameState.weapons[0]["uid"]
	refresh()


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


func _add_weapon_preview(icon_path: String, title_text: String, subtitle_text: String) -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.make_hud_pill(16, 12, true))
	_detail_box.add_child(card)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	h.alignment = BoxContainer.ALIGNMENT_BEGIN
	card.add_child(h)

	var art := TextureRect.new()
	art.texture = _load_icon(icon_path)
	art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(96, 96)
	h.add_child(art)

	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_theme_constant_override("separation", 4)
	h.add_child(tv)

	var t_lbl := Label.new()
	t_lbl.text = title_text
	t_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	t_lbl.add_theme_font_size_override("font_size", 22)
	tv.add_child(t_lbl)

	var s_lbl := Label.new()
	s_lbl.text = subtitle_text
	s_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s_lbl.add_theme_color_override("font_color", UIStyle.MUTED)
	s_lbl.add_theme_font_size_override("font_size", 15)
	tv.add_child(s_lbl)


func refresh() -> void:
	_header_gold.text = "%d G" % GameState.gold
	for m in _tab_buttons.keys():
		var b: Button = _tab_buttons[m]
		UIStyle.style_button(b, UIStyle.GOLD_BRIGHT if m == _mode else Color.TRANSPARENT)
	_filter_bar.visible = (_mode == "forge")
	for cid in _filter_buttons.keys():
		var fb: Button = _filter_buttons[cid]
		UIStyle.style_button(fb, UIStyle.GOLD_BRIGHT if cid == _class_filter else Color.TRANSPARENT)

	for c in _list_box.get_children():
		c.queue_free()
	for c in _detail_box.get_children():
		c.queue_free()

	if _mode == "forge":
		_render_forge_mode()
	elif _mode == "enhance":
		_render_enhance_mode()
	elif _mode == "dismantle":
		_render_dismantle_mode()
	elif _mode == "arts":
		_render_arts_mode()


func _render_forge_mode() -> void:
	var filtered: Array[Dictionary] = []
	var selected_in_filtered := false
	for rec in DataDB.recipes:
		if not GameState.unlocked_recipes.get(rec["id"], false):
			continue
		if rec["weapon_class"] != _class_filter:
			continue
		filtered.append(rec)
		if rec["id"] == _selected_recipe_id:
			selected_in_filtered = true
	if not selected_in_filtered and not filtered.is_empty():
		_selected_recipe_id = filtered[0]["id"]

	for rec in filtered:
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 42)
		btn.text = "%s   ATK %d / DUR %d   %dG" % [rec["name"], int(rec["atk"]), int(rec["dur"]), int(rec["cost_gold"])]
		_apply_btn_icon(btn, str(rec.get("icon", "")), 28)
		UIStyle.style_button(btn, UIStyle.GOLD_BRIGHT if rec["id"] == _selected_recipe_id else Color.TRANSPARENT)
		var rid: String = rec["id"]
		btn.pressed.connect(func() -> void:
			_selected_recipe_id = rid
			refresh()
		)
		_list_box.add_child(btn)

	if not DataDB.recipes_by_id.has(_selected_recipe_id):
		return
	var r: Dictionary = DataDB.recipes_by_id[_selected_recipe_id]
	var wc: Dictionary = DataDB.weapon_classes[r["weapon_class"]]
	_add_weapon_preview(str(r.get("icon", "")), "%s（%s）" % [r["name"], wc["name"]], wc["desc"])
	_add_detail_text("基础属性：ATK %d   DEF %d   AGL %d   DUR %d   破武倍率 %.2fx" % [
		int(r["atk"]), int(r["def"]), int(r["agl"]), int(r["dur"]), float(wc["weapon_break_mult"])
	])

	var mat_lines: Array[String] = []
	for mid in r["materials"].keys():
		var need := int(r["materials"][mid])
		var have := int(GameState.materials.get(mid, 0))
		var mname: String = DataDB.materials[mid]["name"]
		mat_lines.append("%s %d/%d" % [mname, have, need])
	_add_detail_text("所需材料：" + "   ".join(mat_lines) + "   费用 %dG" % int(r["cost_gold"]))

	_add_detail_title("附加素材")
	var extra_grid := GridContainer.new()
	extra_grid.columns = 2
	extra_grid.add_theme_constant_override("h_separation", 8)
	extra_grid.add_theme_constant_override("v_separation", 6)
	_detail_box.add_child(extra_grid)

	var none_btn := Button.new()
	none_btn.text = "不附加素材"
	UIStyle.style_button(none_btn, UIStyle.GOLD_BRIGHT if _selected_extra_mat == "" else Color.TRANSPARENT)
	none_btn.pressed.connect(func() -> void:
		_selected_extra_mat = ""
		refresh()
	)
	extra_grid.add_child(none_btn)

	for mid in GameState.materials.keys():
		if int(GameState.materials[mid]) <= 0:
			continue
		var mdata: Dictionary = DataDB.materials[mid]
		var af: Dictionary = DataDB.affixes[mdata["affix_id"]]
		var mb := Button.new()
		mb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		mb.text = "%s (%d) → [%s]" % [mdata["name"], int(GameState.materials[mid]), af["name"]]
		_apply_btn_icon(mb, str(mdata.get("icon", "")), 22)
		UIStyle.style_button(mb, UIStyle.GOLD_BRIGHT if _selected_extra_mat == mid else Color.TRANSPARENT)
		var captured_mid: String = mid
		mb.pressed.connect(func() -> void:
			_selected_extra_mat = captured_mid
			refresh()
		)
		extra_grid.add_child(mb)

	if _selected_extra_mat != "" and DataDB.materials.has(_selected_extra_mat):
		var af2: Dictionary = DataDB.affixes[DataDB.materials[_selected_extra_mat]["affix_id"]]
		_add_detail_text("附加效果【%s】：%s" % [af2["name"], af2["desc"]])

	var chk := GameState.can_forge(_selected_recipe_id, _selected_extra_mat)
	var forge_btn := Button.new()
	forge_btn.text = "锻造 %s" % r["name"] if chk["ok"] else "无法锻造（%s）" % chk["reason"]
	forge_btn.disabled = not chk["ok"]
	UIStyle.style_button(forge_btn, UIStyle.GOLD_BRIGHT)
	forge_btn.pressed.connect(func() -> void:
		var res := GameState.forge_weapon(_selected_recipe_id, _selected_extra_mat)
		if res["ok"]:
			var new_w: Dictionary = res["weapon"]
			_selected_weapon_uid = new_w["uid"]
			_status_lbl.text = "锻造成功：%s" % GameState.get_weapon_display_name(new_w)
		else:
			_status_lbl.text = res["reason"]
		refresh()
	)
	_detail_box.add_child(forge_btn)


func _render_weapon_list() -> void:
	for w in GameState.weapons:
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 44)
		var st := GameState.get_weapon_stats(w)
		btn.text = "%s   ATK %d / DUR %d/%d" % [GameState.get_weapon_display_name(w), int(st["atk"]), int(w["dur"]), int(st["max_dur"])]
		_apply_btn_icon(btn, _weapon_icon_path(w), 28)
		UIStyle.style_button(btn, UIStyle.GOLD_BRIGHT if w["uid"] == _selected_weapon_uid else Color.TRANSPARENT)
		var uid: String = w["uid"]
		btn.pressed.connect(func() -> void:
			_selected_weapon_uid = uid
			refresh()
		)
		_list_box.add_child(btn)


func _render_enhance_mode() -> void:
	_render_weapon_list()
	var w := GameState.get_weapon_by_uid(_selected_weapon_uid)
	if w.is_empty():
		return
	var st := GameState.get_weapon_stats(w)
	var wc: Dictionary = DataDB.weapon_classes.get(w["weapon_class"], {})
	_add_weapon_preview(_weapon_icon_path(w), GameState.get_weapon_display_name(w), "%s · 强化 +%d / +9" % [wc.get("name", ""), int(w["enhance_level"])])
	_add_detail_text("ATK %d   DEF %d   AGL %d   DUR %d/%d" % [
		int(st["atk"]), int(st["def"]), int(st["agl"]), int(w["dur"]), int(st["max_dur"])
	])
	var chk := GameState.can_enhance(_selected_weapon_uid)
	if chk.has("step"):
		var step: Dictionary = chk["step"]
		var mname: String = DataDB.materials[step["material_id"]]["name"]
		var have := int(GameState.materials.get(step["material_id"], 0))
		_add_detail_text("下一级 +%d 需求：%s %d/%d   费用 %dG" % [
			int(step["level"]), mname, have, int(step["material_qty"]), int(step["gold"])
		])
	var btn := Button.new()
	btn.text = "执行强化" if chk["ok"] else chk["reason"]
	btn.disabled = not chk["ok"]
	UIStyle.style_button(btn, UIStyle.GOLD_BRIGHT)
	btn.pressed.connect(func() -> void:
		var res := GameState.enhance_weapon(_selected_weapon_uid)
		if res["ok"]:
			_status_lbl.text = "强化成功：%s" % GameState.get_weapon_display_name(res["weapon"])
		refresh()
	)
	_detail_box.add_child(btn)

	var rep_btn := Button.new()
	rep_btn.text = "修整全部武器（恢复耐久）"
	UIStyle.style_button(rep_btn)
	rep_btn.pressed.connect(func() -> void:
		GameState.repair_all_weapons()
		_status_lbl.text = "全部武器已修整完毕。"
		refresh()
	)
	_detail_box.add_child(rep_btn)


func _render_dismantle_mode() -> void:
	_render_weapon_list()
	var w := GameState.get_weapon_by_uid(_selected_weapon_uid)
	if w.is_empty():
		return
	_add_weapon_preview(_weapon_icon_path(w), "解体：%s" % GameState.get_weapon_display_name(w), "回炉拆解可回收部分锻材与金币。")
	var btn := Button.new()
	btn.text = "确认解体" if GameState.weapons.size() > 1 else "至少保留一把武器"
	btn.disabled = GameState.weapons.size() <= 1
	UIStyle.style_button(btn, UIStyle.DANGER_RED)
	btn.pressed.connect(func() -> void:
		var res := GameState.dismantle_weapon(_selected_weapon_uid)
		if res["ok"]:
			var parts: Array[String] = ["%dG" % int(res["gold"])]
			for mid in res["materials"].keys():
				parts.append("%s ×%d" % [DataDB.materials[mid]["name"], int(res["materials"][mid])])
			_status_lbl.text = "解体完成，回收：" + "、".join(parts)
			if not GameState.weapons.is_empty():
				_selected_weapon_uid = GameState.weapons[0]["uid"]
		else:
			_status_lbl.text = res["reason"]
		refresh()
	)
	_detail_box.add_child(btn)


func _render_arts_mode() -> void:
	_render_weapon_list()
	var w := GameState.get_weapon_by_uid(_selected_weapon_uid)
	if w.is_empty():
		return
	var cur_art: Dictionary = DataDB.secret_arts.get(w["secret_art_id"], {})
	_add_weapon_preview(_weapon_icon_path(w), GameState.get_weapon_display_name(w), "当前秘传：%s" % cur_art.get("name", ""))
	_add_detail_text("消耗 %d DUR · 伤害 %.2fx · 破武 %.2fx" % [
		int(cur_art.get("dur_cost", 0)), float(cur_art.get("damage_mult", 1.0)), float(cur_art.get("break_mult", 1.0))
	])

	for aid in DataDB.secret_arts.keys():
		if not GameState.unlocked_secret_arts.get(aid, false):
			continue
		var art: Dictionary = DataDB.secret_arts[aid]
		if art["weapon_class"] != "any" and art["weapon_class"] != w["weapon_class"]:
			continue
		var ab := Button.new()
		ab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		ab.text = "%s — %s（%d DUR）" % [art["name"], art["desc"], int(art["dur_cost"])]
		UIStyle.style_button(ab, UIStyle.GOLD_BRIGHT if w["secret_art_id"] == aid else Color.TRANSPARENT)
		var captured_aid: String = aid
		ab.pressed.connect(func() -> void:
			if GameState.assign_secret_art(_selected_weapon_uid, captured_aid):
				_status_lbl.text = "已为 %s 装配秘传【%s】" % [w["name"], art["name"]]
				refresh()
		)
		_detail_box.add_child(ab)


func _add_detail_title(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	l.add_theme_font_size_override("font_size", 20)
	_detail_box.add_child(l)


func _add_detail_text(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", UIStyle.IVORY)
	_detail_box.add_child(l)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		closed.emit()
		get_viewport().set_input_as_handled()
