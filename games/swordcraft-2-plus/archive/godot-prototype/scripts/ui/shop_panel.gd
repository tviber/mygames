class_name ShopPanel
extends Control

signal closed

var _list_box: VBoxContainer
var _gold_lbl: Label
var _status_lbl: Label
var _tab_buttons: Dictionary = {}
var _current_tab: String = "consumables"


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
	frame.offset_left = 120
	frame.offset_right = -120
	frame.offset_top = 54
	frame.offset_bottom = -54
	add_child(frame)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	frame.add_child(v)

	var top := HBoxContainer.new()
	v.add_child(top)

	var title := Label.new()
	title.text = "哥拉德道具店"
	title.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	title.add_theme_font_size_override("font_size", 24)
	top.add_child(title)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)

	_gold_lbl = Label.new()
	_gold_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	top.add_child(_gold_lbl)

	var close_btn := Button.new()
	close_btn.text = "返回"
	UIStyle.style_button(close_btn)
	close_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click")
		closed.emit()
	)
	top.add_child(close_btn)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	v.add_child(tabs)
	for entry in [
		["consumables", "消耗道具"],
		["accessories", "饰品"],
		["ores", "矿石"],
		["materials", "锻造素材"],
	]:
		var tid: String = entry[0]
		var btn := Button.new()
		btn.text = entry[1]
		btn.custom_minimum_size = Vector2(108, 36)
		UIStyle.style_button(btn)
		btn.pressed.connect(func() -> void:
			_current_tab = tid
			AudioManager.play_sfx("ui_click")
			refresh()
		)
		tabs.add_child(btn)
		_tab_buttons[tid] = btn

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIStyle.enable_touch_scroll(scroll)
	v.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_box)

	_status_lbl = Label.new()
	_status_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	v.add_child(_status_lbl)


func open() -> void:
	visible = true
	_status_lbl.text = ""
	refresh()


func _apply_icon(btn: Button, path: String) -> void:
	if path != "" and ResourceLoader.exists(path):
		btn.icon = load(path)
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", 26)
		btn.add_theme_constant_override("h_separation", 10)


func refresh() -> void:
	_gold_lbl.text = "%d G" % GameState.gold
	for tid in _tab_buttons.keys():
		UIStyle.style_button(_tab_buttons[tid], UIStyle.GOLD_BRIGHT if tid == _current_tab else Color.TRANSPARENT)

	for c in _list_box.get_children():
		c.queue_free()

	if _current_tab == "consumables":
		for cid in DataDB.consumables.keys():
			var item: Dictionary = DataDB.consumables[cid]
			var price := int(item["buy_price"])
			var row := Button.new()
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.custom_minimum_size = Vector2(0, 42)
			row.text = "%s（持有 %d）— %s   %dG" % [item["name"], int(GameState.consumables.get(cid, 0)), item["desc"], price]
			_apply_icon(row, str(item.get("icon", "")))
			row.disabled = GameState.gold < price
			UIStyle.style_button(row)
			var captured_cid: String = cid
			row.pressed.connect(func() -> void:
				GameState.gold -= price
				GameState.add_consumable(captured_cid, 1)
				AudioManager.play_sfx("ui_click")
				_status_lbl.text = "已购买 %s" % item["name"]
				refresh()
			)
			_list_box.add_child(row)
	elif _current_tab == "accessories":
		for aid in DataDB.accessories.keys():
			var acc: Dictionary = DataDB.accessories[aid]
			var owned: bool = GameState.owned_accessories.has(aid)
			var price := int(acc["buy_price"])
			var row := Button.new()
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.custom_minimum_size = Vector2(0, 42)
			row.text = "%s%s — %s   %dG" % [acc["name"], " (已持有)" if owned else "", acc["desc"], price]
			_apply_icon(row, str(acc.get("icon", "")))
			row.disabled = owned or GameState.gold < price
			UIStyle.style_button(row, UIStyle.GOLD_BRIGHT if not owned else Color.TRANSPARENT)
			var captured_aid: String = aid
			row.pressed.connect(func() -> void:
				if GameState.buy_accessory(captured_aid):
					AudioManager.play_sfx("forge")
					_status_lbl.text = "已购买饰品：%s" % acc["name"]
					refresh()
			)
			_list_box.add_child(row)
	else:
		var want_cat := "ore" if _current_tab == "ores" else "material"
		for mid in DataDB.materials.keys():
			var m: Dictionary = DataDB.materials[mid]
			if str(m.get("category", "material")) != want_cat:
				continue
			var price := int(m["buy_price"])
			if price <= 0:
				continue
			var row := Button.new()
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.custom_minimum_size = Vector2(0, 42)
			row.text = "%s（持有 %d）— %s   %dG" % [m["name"], int(GameState.materials.get(mid, 0)), m["desc"], price]
			_apply_icon(row, str(m.get("icon", "")))
			row.disabled = GameState.gold < price
			UIStyle.style_button(row)
			var captured_mid: String = mid
			row.pressed.connect(func() -> void:
				GameState.gold -= price
				GameState.add_material(captured_mid, 1)
				AudioManager.play_sfx("ui_click")
				_status_lbl.text = "已购买 %s" % m["name"]
				refresh()
			)
			_list_box.add_child(row)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		closed.emit()
		get_viewport().set_input_as_handled()
