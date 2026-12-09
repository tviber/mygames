class_name GuardianContractOverlay
extends Control

signal guardian_chosen(guardian_id: String)

var _grid: GridContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build_ui()


func _build_ui() -> void:
	var bg := TextureRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists("res://assets/cg/night_moon_cg.png"):
		bg.texture = load("res://assets/cg/night_moon_cg.png")
	add_child(bg)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.04, 0.03, 0.08, 0.62)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(28, 22, 14, Color(0.075, 0.06, 0.11, 0.94)))
	card.custom_minimum_size = Vector2(920, 520)
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	card.add_child(v)

	var title := Label.new()
	title.text = "护卫兽契约"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	title.add_theme_font_size_override("font_size", 30)
	v.add_child(title)

	var sub := Label.new()
	sub.text = ""
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", UIStyle.IVORY)
	v.add_child(sub)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 14)
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_grid)

	for g in DataDB.guardians:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(14, 12, 10, UIStyle.BG_CARD))
		_grid.add_child(panel)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		panel.add_child(row)

		var tex_rect := TextureRect.new()
		tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex_rect.custom_minimum_size = Vector2(96, 96)
		if ResourceLoader.exists(g["portrait"]):
			tex_rect.texture = load(g["portrait"])
		row.add_child(tex_rect)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 6)
		row.add_child(info)

		var glbl := Label.new()
		glbl.text = "%s（%s · %s）" % [g["name"], g["title"], g["element"]]
		glbl.add_theme_color_override("font_color", Color(g["accent_color"]))
		glbl.add_theme_font_size_override("font_size", 20)
		info.add_child(glbl)

		var gdesc := Label.new()
		gdesc.text = "%s\n攻：%s   辅：%s" % [g["desc"], g["attack_spell"]["name"], g["support_spell"]["name"]]
		gdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gdesc.add_theme_color_override("font_color", UIStyle.IVORY)
		gdesc.add_theme_font_size_override("font_size", 15)
		info.add_child(gdesc)

		var btn := Button.new()
		btn.text = "与 %s 缔结契约" % g["name"]
		UIStyle.style_button(btn, Color(g["accent_color"]))
		var gid: String = g["id"]
		btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("magic")
			visible = false
			guardian_chosen.emit(gid)
		)
		info.add_child(btn)


func open() -> void:
	visible = true
