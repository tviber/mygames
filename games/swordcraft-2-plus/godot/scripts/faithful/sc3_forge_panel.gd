class_name Sc3ForgePanel
extends Control

signal closed
signal operation_committed

const RUNTIME := preload("res://scripts/faithful/sc3_forge_runtime.gd")
const EMPTY := 255
const RULES := preload("res://scripts/faithful/sc3_forge_rules.gd")
const BRIDGE := preload("res://scripts/faithful/sc2_inventory_bridge.gd")
const STYLE := preload("res://scripts/faithful/sc3_ui_style.gd")
const CLASS_NAMES := ["", "", "剑", "斧", "枪", "拳", "钻", "弓"]
const STAT_NAMES := ["攻击", "防御", "敏捷", "耐久"]
const STAT_COLORS := [Color("a44732"), Color("315f9a"), Color("3f7651")]
var runtime: RefCounted
var is_trial := false
var _selected_key := ""
var _panel: PanelContainer
var _weapon_list: ItemList
var _details: VBoxContainer
var _detail_name: Label
var _detail_meta: Label
var _chip_values: Array[Label] = []
var _stat_box: BoxContainer
var _frame_art: Sc3UiStyle.FrameArt
var _panel_root: VBoxContainer
var _hero_card: PanelContainer
var _form_card: PanelContainer
var _compact := false
var _detail_values: Dictionary = {}
var _detail_grid: GridContainer
var _detail_row_labels: Array[Label] = []
var _form_labels: Array[Label] = []
var _slots_row: HBoxContainer
var _material_selectors: Array[OptionButton] = []
var _action_buttons: Dictionary = {}
var _mode_note: Label
var _status: Label
var _bottom: HFlowContainer
var _content: BoxContainer
var _empty_card: PanelContainer
var _right_column: VBoxContainer
var _scroll: ScrollContainer
var _scroll_root: VBoxContainer
var _empty_state := false
var _preview: Label
var _title_image: TextureRect
var _current_image: TextureRect
var _preview_arrow: Label
var _preview_frame: PanelContainer
var _recipe_icon: TextureRect
var _recipe_label: Label
var _art_select: OptionButton
var _effect_select: OptionButton
var _dialog: ConfirmationDialog
var _title_label: Label
var _textures: Dictionary = {}
var _material_records: Dictionary = {}
var _ore_records: Dictionary = {}
var _weapon_labels: Array = []


func _init(workshop: RefCounted = null) -> void:
	runtime = workshop if workshop != null else RUNTIME.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = STYLE.make_theme()
	_build()
	_refresh()
	if not runtime.changed.is_connected(_refresh):
		runtime.changed.connect(_refresh)


func _build() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0.018, 0.026, 0.043, 0.82)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(veil)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", STYLE.window_frame())
	_frame_art = STYLE.FrameArt.new(STYLE.PAD_WINDOW)
	_panel.add_child(_frame_art)
	add_child(_panel)

	var panel_root := VBoxContainer.new()
	_panel_root = panel_root
	panel_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel_root.add_theme_constant_override("separation", STYLE.GAP_M)
	_panel.add_child(panel_root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", STYLE.GAP_L)
	panel_root.add_child(header)
	_title_label = STYLE.title_label("锻冶工坊")
	header.add_child(_title_label)
	var close := Button.new()
	close.text = "返回"
	close.custom_minimum_size = Vector2(120, STYLE.ROW)
	close.pressed.connect(func() -> void: closed.emit(); queue_free())
	header.add_child(close)

	var divider := HSeparator.new()
	panel_root.add_child(divider)

	_mode_note = STYLE.caption_label("")
	_mode_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_note.visible = false
	panel_root.add_child(_mode_note)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel_root.add_child(_scroll)
	var root := VBoxContainer.new()
	_scroll_root = root
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.sort_children.connect(_fit_height)
	root.add_theme_constant_override("separation", STYLE.GAP_M)
	_scroll.add_child(root)

	var content := BoxContainer.new()
	_content = content
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", STYLE.GAP_L)
	root.add_child(content)

	_empty_card = PanelContainer.new()
	_empty_card.visible = false
	_empty_card.custom_minimum_size.y = 92
	_empty_card.add_theme_stylebox_override("panel", STYLE.card_frame())
	root.add_child(_empty_card)
	var empty_label := Label.new()
	empty_label.text = "尚未获得可锻造的武器。"
	empty_label.add_theme_font_size_override("font_size", 21)
	empty_label.add_theme_color_override("font_color", STYLE.INK)
	empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_card.add_child(empty_label)

	_weapon_list = ItemList.new()
	_weapon_list.custom_minimum_size.x = 200
	_weapon_list.fixed_icon_size = Vector2i(32, 32)
	_weapon_list.max_text_lines = 1
	_weapon_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_weapon_list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_weapon_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_weapon_list.size_flags_stretch_ratio = 0.32
	_weapon_list.item_selected.connect(_on_weapon_selected)
	content.add_child(_weapon_list)

	var right := VBoxContainer.new()
	_right_column = right
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.68
	right.add_theme_constant_override("separation", STYLE.GAP_M)
	content.add_child(right)

	var hero := PanelContainer.new()
	_hero_card = hero
	hero.add_theme_stylebox_override("panel", STYLE.card_frame())
	right.add_child(hero)
	var hero_row := HBoxContainer.new()
	hero_row.add_theme_constant_override("separation", STYLE.GAP_L)
	hero.add_child(hero_row)
	_preview_frame = PanelContainer.new()
	_preview_frame.custom_minimum_size = Vector2(296, 166)
	_preview_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_preview_frame.add_theme_stylebox_override("panel", STYLE.image_stage_box())
	hero_row.add_child(_preview_frame)
	var comparison := HBoxContainer.new()
	comparison.add_theme_constant_override("separation", STYLE.GAP_S)
	_preview_frame.add_child(comparison)
	var current_column := VBoxContainer.new()
	current_column.add_theme_constant_override("separation", 2)
	comparison.add_child(current_column)
	current_column.add_child(_stage_caption("当前", STYLE.INK_SOFT))
	_current_image = _stage_image()
	current_column.add_child(_current_image)
	_preview_arrow = Label.new()
	_preview_arrow.text = "→"
	_preview_arrow.add_theme_font_size_override("font_size", 22)
	_preview_arrow.add_theme_color_override("font_color", STYLE.GOLD_DARK)
	_preview_arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	comparison.add_child(_preview_arrow)
	var enhanced_column := VBoxContainer.new()
	enhanced_column.add_theme_constant_override("separation", 2)
	comparison.add_child(enhanced_column)
	enhanced_column.add_child(_stage_caption("强化后", STYLE.TEAL_DARK))
	_title_image = _stage_image()
	enhanced_column.add_child(_title_image)

	_details = VBoxContainer.new()
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_details.add_theme_constant_override("separation", 6)
	hero_row.add_child(_details)
	_detail_name = Label.new()
	_detail_name.add_theme_font_size_override("font_size", 24)
	_detail_name.add_theme_color_override("font_color", STYLE.INK)
	_detail_name.max_lines_visible = 1
	_detail_name.clip_text = true
	_detail_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_details.add_child(_detail_name)
	_detail_meta = STYLE.caption_label("", STYLE.INK_SOFT)
	_detail_meta.max_lines_visible = 1
	_detail_meta.clip_text = true
	_detail_meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_details.add_child(_detail_meta)
	var chips := BoxContainer.new()
	chips.add_theme_constant_override("separation", 6)
	_stat_box = chips
	_details.add_child(chips)
	for index in 3:
		var chip := STYLE.stat_chip(STAT_NAMES[index], "0", STAT_COLORS[index])
		chips.add_child(chip)
		_chip_values.append(chip.get_child(0).get_child(1) as Label)
	var grid := GridContainer.new()
	_detail_grid = grid
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", STYLE.GAP_S)
	grid.add_theme_constant_override("v_separation", 4)
	_details.add_child(grid)
	for pair in [["耐久", "dur"], ["TEC", "tec"], ["技能", "skill"], ["经验", "xp"]]:
		var name_label := STYLE.row_label(pair[0], 40)
		_detail_row_labels.append(name_label)
		grid.add_child(name_label)
		var value := STYLE.value_label("—")
		value.clip_text = true
		value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		grid.add_child(value)
		_detail_values[pair[1]] = value

	var form_card := PanelContainer.new()
	_form_card = form_card
	form_card.add_theme_stylebox_override("panel", STYLE.card_frame())
	right.add_child(form_card)
	var form_column := VBoxContainer.new()
	form_column.add_theme_constant_override("separation", STYLE.GAP_S)
	form_card.add_child(form_column)
	var form := GridContainer.new()
	form.columns = 2
	form.add_theme_constant_override("h_separation", STYLE.GAP_M)
	form.add_theme_constant_override("v_separation", STYLE.GAP_S)
	form_column.add_child(form)

	_form_labels.append(STYLE.row_label("矿石", 64))
	form.add_child(_form_labels[-1])
	var recipe_row := HBoxContainer.new()
	recipe_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recipe_row.add_theme_constant_override("separation", STYLE.GAP_S)
	form.add_child(recipe_row)
	_recipe_icon = TextureRect.new()
	_recipe_icon.custom_minimum_size = Vector2(32, 32)
	_recipe_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_recipe_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_recipe_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	recipe_row.add_child(_recipe_icon)
	_recipe_label = STYLE.value_label("")
	recipe_row.add_child(_recipe_label)

	var material_names: Array = runtime.rules.data.get("materials", [])
	for material in material_names:
		_material_records[int(material["id"])] = material
	for ore in runtime.rules.data.get("ores", []):
		_ore_records[int(ore["id"])] = ore

	_form_labels.append(STYLE.row_label("强化槽", 64))
	form.add_child(_form_labels[-1])
	var slots := HBoxContainer.new()
	_slots_row = slots
	slots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slots.add_theme_constant_override("separation", STYLE.GAP_S)
	form.add_child(slots)
	for slot in 3:
		var option := OptionButton.new()
		option.custom_minimum_size = Vector2(0, STYLE.ROW)
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.fit_to_longest_item = false
		option.clip_text = true
		option.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		option.add_theme_constant_override("icon_max_width", 32)
		option.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		option.add_item("空槽", EMPTY)
		for material in material_names:
			option.add_item(str(material.get("name", "素材")), int(material["id"]))
			var icon := _material_texture(int(material["id"]))
			if icon != null:
				option.set_item_icon(option.item_count - 1, icon)
		option.item_selected.connect(_on_slot_changed.bind(slot))
		slots.add_child(option)
		_material_selectors.append(option)

	_form_labels.append(STYLE.row_label("必杀技", 64))
	form.add_child(_form_labels[-1])
	var choices := HBoxContainer.new()
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choices.add_theme_constant_override("separation", STYLE.GAP_S)
	form.add_child(choices)
	_art_select = OptionButton.new()
	_effect_select = OptionButton.new()
	for option in [_art_select, _effect_select]:
		option.custom_minimum_size = Vector2(0, STYLE.ROW)
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.fit_to_longest_item = false
		option.clip_text = true
		option.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		option.add_theme_constant_override("icon_max_width", 110)
		option.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		choices.add_child(option)
	_art_select.item_selected.connect(func(_index: int) -> void: _update_candidates())

	_preview = Label.new()
	_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview.add_theme_font_size_override("font_size", STYLE.BODY_SIZE)
	_preview.add_theme_color_override("font_color", STYLE.TEAL_DARK)
	_preview.custom_minimum_size.y = 24
	form_column.add_child(_preview)

	_bottom = HFlowContainer.new()
	_bottom.add_theme_constant_override("h_separation", STYLE.GAP_S)
	_bottom.add_theme_constant_override("v_separation", STYLE.GAP_S)
	panel_root.add_child(_bottom)
	_action_buttons["enhance"] = _add_action("强化", _enhance)
	_action_buttons["remove"] = _add_action("解除强化", _remove)
	_action_buttons["sharpen"] = _add_action("强刃", _sharpen)
	_action_buttons["reforge"] = _add_action("再锻造", _reforge)
	_action_buttons["exchange"] = _add_action("购买素材", _exchange)
	_action_buttons["dismantle"] = _add_action("解体", _dismantle)
	_style_action(_action_buttons["enhance"], "primary")
	_style_action(_action_buttons["dismantle"], "danger")

	_status = STYLE.caption_label("", STYLE.CORAL)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.visible = false
	panel_root.add_child(_status)

	_layout()
	get_viewport().size_changed.connect(_layout)


func _stage_caption(text: String, color: Color) -> Label:
	var caption := Label.new()
	caption.text = text
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", STYLE.CAPTION_SIZE)
	caption.add_theme_color_override("font_color", color)
	return caption


func _stage_image() -> TextureRect:
	var image := TextureRect.new()
	image.custom_minimum_size = Vector2(128, 128)
	image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	image.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return image


func _add_action(label_text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = Vector2(96, 44)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	_bottom.add_child(button)
	return button


func _style_action(button: Button, kind: String) -> void:
	var border := STYLE.GOLD_DARK if kind == "primary" else STYLE.CORAL
	var background := STYLE.PAPER_SELECTED if kind == "primary" else STYLE.PAPER_LIGHT
	button.add_theme_stylebox_override("normal", STYLE.box(background, border, 2, STYLE.RADIUS_CONTROL, 8))
	button.add_theme_stylebox_override("hover", STYLE.box(
		Color("f0ca74") if kind == "primary" else Color("fff1df"),
		STYLE.TEAL_DARK if kind == "primary" else STYLE.CORAL,
		2,
		STYLE.RADIUS_CONTROL,
		7
	))
	button.add_theme_stylebox_override("pressed", STYLE.box(STYLE.PAPER_DEEP, STYLE.INK, 2, STYLE.RADIUS_CONTROL, 7))
	if kind == "danger":
		button.add_theme_color_override("font_color", STYLE.RED)
		button.add_theme_color_override("font_hover_color", STYLE.RED)


func _layout() -> void:
	if _panel == null:
		return
	var viewport := get_viewport_rect().size
	var available := viewport - Vector2(24, 24)
	var compact := available.x < 900.0
	if compact != _compact:
		_compact = compact
		_panel.add_theme_stylebox_override("panel", STYLE.window_frame(compact))
		_frame_art.panel_margin = STYLE.window_padding(compact)
		_frame_art.queue_redraw()
		_panel_root.add_theme_constant_override("separation", STYLE.GAP_S if compact else STYLE.GAP_M)
		_hero_card.add_theme_stylebox_override("panel", STYLE.card_frame(10 if compact else STYLE.PAD_CARD))
		_form_card.add_theme_stylebox_override("panel", STYLE.card_frame(10 if compact else STYLE.PAD_CARD))
		_preview_frame.add_theme_stylebox_override("panel", STYLE.image_stage_box(STYLE.GOLD, 6 if compact else STYLE.PAD_STAGE))
		_preview_frame.custom_minimum_size.x = 276.0 if compact else 296.0
		_preview_arrow.visible = not compact
		_detail_grid.add_theme_constant_override("h_separation", 6 if compact else STYLE.GAP_S)
		for name_label in _detail_row_labels:
			name_label.custom_minimum_size.x = 32.0 if compact else 40.0
		for name_label in _form_labels:
			name_label.custom_minimum_size.x = 56.0 if compact else 64.0
		for option in _material_selectors:
			option.add_theme_constant_override("icon_max_width", 24 if compact else 32)
		_slots_row.add_theme_constant_override("separation", 6 if compact else STYLE.GAP_S)
		for option in _material_selectors + [_art_select, _effect_select]:
			option.custom_minimum_size.y = 36 if compact else STYLE.ROW
		_weapon_list.size_flags_stretch_ratio = 0.22 if compact else 0.32
		_right_column.size_flags_stretch_ratio = 0.78 if compact else 0.68
		_relabel_weapons()
		var instance: Dictionary = runtime.get_instance(_selected_key)
		if not instance.is_empty():
			_render_details(instance, runtime.rules.weapon(int(instance["weapon_id"])))
			for slot in 3:
				_render_material_options(slot, instance)
	_content.vertical = available.x < 720.0
	_content.add_theme_constant_override("separation", STYLE.GAP_M if compact else STYLE.GAP_L)
	_stat_box.vertical = compact
	_details.add_theme_constant_override("separation", 4 if compact else 6)
	_weapon_list.custom_minimum_size.x = 0.0 if compact or _content.vertical else 200.0
	var desired := Vector2(560.0, 240.0) if _empty_state else Vector2(1120.0, 620.0)
	_panel.size = Vector2(minf(desired.x, available.x), minf(desired.y, available.y))
	_panel.position = (viewport - _panel.size) * 0.5
	_fit_height.call_deferred()


func _fit_height() -> void:
	if _panel == null or not is_inside_tree():
		return
	var viewport := get_viewport_rect().size
	var chrome := _panel.get_combined_minimum_size().y
	var height := minf(maxf(chrome + _scroll_root.size.y, 200.0), viewport.y - 24.0)
	if absf(height - _panel.size.y) < 2.0:
		return
	_panel.size.y = height
	_panel.position = (viewport - _panel.size) * 0.5


func _name_texture(path: String) -> Texture2D:
	if not _textures.has(path):
		var original := load(path) as Texture2D
		if original == null:
			return null
		var image := original.get_image()
		image.resize(image.get_width() * 2, image.get_height() * 2, Image.INTERPOLATE_NEAREST)
		_textures[path] = ImageTexture.create_from_image(image)
	return _textures[path]


func _weapon_icon_path(weapon_id: int, weapon_class: int) -> String:
	var source_id := weapon_id
	if source_id < 0 or source_id >= 240:
		source_id = maxi(0, (weapon_class - 2) * 40)
	return "res://assets/sc3_icons/weapons/sc3_w%03d.png" % source_id


func _material_icon_path(material_id: int) -> String:
	return "res://assets/sc3_icons/materials/sc3_mat_%02d.png" % clampi(material_id - 100, 0, 47)


func _ore_icon_path(ore_id: int) -> String:
	return "res://assets/sc3_icons/ores/sc3_ore_%02d.png" % clampi(ore_id - 50, 0, 39)


func _material_texture(material_id: int) -> Texture2D:
	if material_id == EMPTY:
		return null
	var path := _material_icon_path(material_id)
	var key := "material:" + path
	if not _textures.has(key):
		var texture := load(path) as Texture2D
		if texture == null:
			return null
		_textures[key] = texture
	return _textures[key]


func _ore_texture(ore_id: int) -> Texture2D:
	var path := _ore_icon_path(ore_id)
	var key := "ore:" + path
	if not _textures.has(key):
		var texture := load(path) as Texture2D
		if texture == null:
			return null
		_textures[key] = texture
	return _textures[key]


func _slot_tint(slots: Array) -> Color:
	var colors: Array[Color] = []
	for value in slots:
		var material_id := int(value)
		if material_id == EMPTY:
			continue
		if material_id <= 103:
			colors.append(Color("65d8ff"))
		elif material_id <= 107:
			colors.append(Color("ff8354"))
		elif material_id <= 111:
			colors.append(Color("6b9cff"))
		elif material_id <= 115:
			colors.append(Color("72e38d"))
		elif material_id <= 119:
			colors.append(Color("e9c85b"))
		else:
			colors.append(Color("d796ff"))
	if colors.is_empty():
		return Color.WHITE
	var result := colors[0]
	for index in range(1, colors.size()):
		result = result.lerp(colors[index], 0.48)
	return result


func _weapon_texture(instance: Dictionary, slots: Array, size: int = 128) -> Texture2D:
	var record: Dictionary = runtime.rules.weapon(int(instance.get("weapon_id", -1)))
	var path := _weapon_icon_path(int(instance.get("weapon_id", -1)), int(record.get("weapon_class", 2)))
	var tint := _slot_tint(slots)
	var key := "weapon:%s:%s:%d" % [path, tint.to_html(), size]
	if _textures.has(key):
		return _textures[key]
	var texture := load(path) as Texture2D
	if texture == null:
		return null
	var image := texture.get_image().duplicate()
	if tint != Color.WHITE:
		for y in image.get_height():
			for x in image.get_width():
				var pixel: Color = image.get_pixel(x, y)
				if pixel.a <= 0.0:
					continue
				var lit: Color = pixel.lerp(Color(tint.r, tint.g, tint.b, pixel.a), 0.54)
				if maxf(pixel.r, maxf(pixel.g, pixel.b)) > 0.72:
					lit = lit.lightened(0.12)
				lit.a = pixel.a
				image.set_pixel(x, y, lit)
	image.resize(size, size, Image.INTERPOLATE_NEAREST)
	_textures[key] = ImageTexture.create_from_image(image)
	return _textures[key]


func _update_preview_frame(slots: Array) -> void:
	if _preview_frame == null:
		return
	var style := _preview_frame.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	var tint := _slot_tint(slots)
	style.border_color = STYLE.GOLD if tint == Color.WHITE else tint.darkened(0.20)
	_preview_frame.add_theme_stylebox_override("panel", style)


func _weapon_text(weapon_name: String, level: int) -> String:
	return weapon_name if _compact else "%s    Lv.%d" % [weapon_name, level]


func _relabel_weapons() -> void:
	for index in mini(_weapon_list.item_count, _weapon_labels.size()):
		_weapon_list.set_item_text(index, _weapon_text(str(_weapon_labels[index][0]), int(_weapon_labels[index][1])))


func _refresh() -> void:
	if not is_node_ready():
		return
	_weapon_list.clear()
	_weapon_labels.clear()
	_title_label.text = "锻冶工坊"
	_mode_note.text = ""
	if not is_trial and runtime.native_link != null and (not runtime.native_link.write_gate.is_valid() or not runtime.native_link.write_gate.call()):
		_mode_note.text = "请返回地图后操作。"
	_mode_note.visible = not _mode_note.text.is_empty()
	for key in runtime.state.weapons:
		var entry: Dictionary = runtime.state.weapons[key]
		var instance: Dictionary = entry.get("instance", {})
		var record: Dictionary = runtime.rules.weapon(int(instance.get("weapon_id", -1)))
		var class_code := int(record.get("weapon_class", -1))
		var level := int(runtime.progress(class_code).get("level", 0))
		_weapon_list.add_item(_weapon_text(str(record.get("name", "武器")), level))
		_weapon_labels.append([str(record.get("name", "武器")), level])
		var icon := _weapon_texture(instance, instance.get("slots", []), 32)
		if icon != null:
			_weapon_list.set_item_icon(_weapon_list.item_count - 1, icon)
		var key_index := _weapon_list.item_count - 1
		_weapon_list.set_item_metadata(key_index, str(key))
	if _weapon_list.item_count == 0:
		_empty_state = true
		_selected_key = ""
		_content.visible = false
		_empty_card.visible = true
		_weapon_list.visible = false
		_right_column.visible = false
		_bottom.visible = false
		_preview.text = ""
		_title_image.texture = null
		_current_image.texture = null
		_recipe_icon.texture = null
		_recipe_label.text = ""
		_set_enabled(false)
		_layout()
		return
	_empty_state = false
	_content.visible = true
	_empty_card.visible = false
	_weapon_list.visible = true
	_right_column.visible = true
	_bottom.visible = true
	if _selected_key.is_empty() or not runtime.state.weapons.has(_selected_key):
		_selected_key = str(runtime.state.selected_weapon_id)
		if _selected_key.is_empty() or not runtime.state.weapons.has(_selected_key):
			_selected_key = str(_weapon_list.get_item_metadata(0))
	_weapon_list.select(_find_index(_selected_key))
	_set_enabled(true)
	_render_selection()
	_layout()


func _find_index(key: String) -> int:
	for index in _weapon_list.item_count:
		if str(_weapon_list.get_item_metadata(index)) == key:
			return index
	return 0


func _on_weapon_selected(index: int) -> void:
	_selected_key = str(_weapon_list.get_item_metadata(index))
	runtime.select_weapon(_selected_key)
	_render_selection()


func _render_selection() -> void:
	var instance: Dictionary = runtime.get_instance(_selected_key)
	if instance.is_empty():
		return
	var record: Dictionary = runtime.rules.weapon(int(instance["weapon_id"]))
	_render_details(instance, record)
	_title_image.texture = _weapon_texture(instance, instance["slots"])
	_current_image.texture = _weapon_texture(instance, instance["slots"])
	if not runtime.rules.is_blank(instance) and record.get("ore_item_id") != null:
		var ore_id := int(record["ore_item_id"])
		var ore: Dictionary = _ore_records.get(ore_id, {})
		_recipe_icon.texture = _ore_texture(ore_id)
		_recipe_label.text = "%s　持有 %d / 需要 1" % [str(ore.get("name", "矿石")), runtime.state.ore_count(ore_id)]
	elif runtime.rules.is_blank(instance):
		_recipe_icon.texture = _weapon_texture(instance, [], 32)
		_recipe_label.text = "模具　再锻造时选择矿石"
	for slot in 3:
		_render_material_options(slot, instance)
		_select_material_option(_material_selectors[slot], int(instance["slots"][slot]))
	_update_candidates()


func _render_material_options(slot: int, instance: Dictionary) -> void:
	var option := _material_selectors[slot]
	for index in range(1, option.item_count):
		var item_id := option.get_item_id(index)
		var count: int = runtime.state.material_count(item_id)
		var material: Dictionary = _material_records.get(item_id, {})
		var gap := " " if _compact else "  "
		option.set_item_text(index, "%s%s×%d" % [str(material.get("name", "素材")), gap, count])
		option.set_item_disabled(index, count <= 0 and int(instance["slots"][slot]) != item_id)


func _render_details(instance: Dictionary, record: Dictionary) -> void:
	var class_code := int(record["weapon_class"])
	var progress: Dictionary = runtime.progress(class_code)
	_detail_name.text = str(record.get("name", "武器"))
	_detail_meta.text = "%s · %s · Lv.%d" % [
		CLASS_NAMES[class_code],
		"模具" if runtime.rules.is_blank(instance) else "武器",
		int(progress["level"]),
	]
	for index in 3:
		_chip_values[index].text = str(int(instance["displayed"][index]))
	var separator := "/" if _compact else " / "
	(_detail_values["dur"] as Label).text = "%d%s%d" % [int(instance["current_dur"]), separator, int(instance["displayed"][3])]
	(_detail_values["tec"] as Label).text = str(int(instance["tec"]))
	(_detail_values["skill"] as Label).text = _skill_name("arts", int(instance["art_id"]))
	(_detail_values["xp"] as Label).text = "%d%s%d" % [int(progress["xp"]), separator, RULES.XP_THRESHOLDS[mini(9, int(progress["level"]) + 1)]]


func _skill_name(kind: String, id: int) -> String:
	if id == EMPTY:
		return "—"
	if kind == "effects":
		return "—"
	if kind == "arts" and not BRIDGE.supports_art_projection(id):
		return "—"
	var rows: Array = runtime.rules.data.get(kind, [])
	for row in rows:
		if int(row["id"]) == id:
			return str(row.get("name", "#%02d" % id))
	return str(id)


func _select_material_option(option: OptionButton, id: int) -> void:
	for index in option.item_count:
		if option.get_item_id(index) == id:
			option.select(index)
			return
	option.select(0)


func _on_slot_changed(_selected_index: int, _slot: int) -> void:
	_update_candidates()


func _update_candidates() -> void:
	var instance: Dictionary = runtime.get_instance(_selected_key)
	if instance.is_empty():
		return
	for pair in [["arts", _art_select, "art_id"], ["effects", _effect_select, "effect_id"]]:
		var option: OptionButton = pair[1]
		var candidates: Array = runtime.rules.candidates(instance, _chosen_slots(), pair[0])
		var selected_id := int(instance[pair[2]])
		if option.item_count > 0 and option.selected >= 0:
			selected_id = option.get_selected_id()
		_fill_skill_options(option, pair[0], candidates, selected_id)
	_effect_select.visible = false
	var preview: Dictionary = instance.duplicate(true)
	preview["slots"] = _chosen_slots()
	preview = runtime.rules.recalculate(preview)
	_update_preview_frame(_chosen_slots())
	var chosen_art := _art_select.get_selected_id()
	var changed_slots: bool = _chosen_slots() != instance["slots"]
	var changed_art: bool = chosen_art != int(instance["art_id"])
	var changed: bool = changed_slots or changed_art
	_action_buttons["enhance"].disabled = not changed
	_preview_arrow.modulate.a = 1.0 if changed else 0.38
	if not preview.is_empty() and not runtime.rules.is_blank(instance):
		var before: Array = instance["displayed"]
		var after: Array = preview["displayed"]
		var changes: Array[String] = []
		for index in 4:
			var delta := int(after[index]) - int(before[index])
			if delta != 0:
				changes.append("%s %d → %d（%s%d）" % [
					STAT_NAMES[index], int(before[index]), int(after[index]),
					"+" if delta > 0 else "", delta,
				])
		if changed_art:
			changes.append("必杀技 → %s" % _skill_name("arts", chosen_art))
		_preview.text = "强化后　" + "　".join(changes) if not changes.is_empty() else "选择素材或必杀技以预览变化"
		_title_image.texture = _weapon_texture(instance, _chosen_slots())
	else:
		_preview.text = ""
		_title_image.texture = _weapon_texture(instance, [])


func _fill_skill_options(option: OptionButton, kind: String, candidates: Array, selected_id: int) -> void:
	option.clear()
	option.add_item("无必杀技" if kind == "arts" else "无附加效果", EMPTY)
	for id in candidates:
		if int(id) == EMPTY:
			continue
		if kind == "arts" and not BRIDGE.supports_art_projection(int(id)):
			continue
		option.add_item(_skill_name(kind, int(id)), int(id))
	_select_material_option(option, selected_id)


func _chosen_slots() -> Array:
	var slots: Array = []
	for option in _material_selectors:
		slots.append(option.get_item_id(option.selected))
	return slots


func _enhance() -> void:
	_apply("enhance", {"slots": _chosen_slots(), "art_id": _art_select.get_selected_id(), "effect_id": _effect_select.get_selected_id()})


func _remove() -> void:
	var instance: Dictionary = runtime.get_instance(_selected_key)
	if instance.is_empty() or instance.get("slots", []).all(func(value: int) -> bool: return value == EMPTY):
		return
	var dialog := _new_dialog("解除强化", 460)
	dialog.dialog_text = "移除全部强化素材、必杀技与 TEC。\n已使用的素材会返还。"
	dialog.confirmed.connect(func() -> void: _apply("remove"))
	dialog.popup_centered()


func _new_dialog(title_text: String, min_width: int = 460) -> ConfirmationDialog:
	if is_instance_valid(_dialog):
		_dialog.hide()
		_dialog.queue_free()
	_dialog = ConfirmationDialog.new()
	_dialog.theme = STYLE.make_modal_theme()
	_dialog.title = title_text
	_dialog.ok_button_text = "确定"
	_dialog.cancel_button_text = "返回"
	_dialog.wrap_controls = true
	_dialog.min_size = Vector2i(min_width, 0)
	add_child(_dialog)
	var message := _dialog.get_label()
	message.add_theme_color_override("font_color", STYLE.WHITE)
	message.add_theme_font_size_override("font_size", 18)
	return _dialog


func _dialog_column(dialog: ConfirmationDialog, caption: String = "") -> VBoxContainer:
	dialog.dialog_text = ""
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", STYLE.GAP_S)
	dialog.add_child(column)
	if not caption.is_empty():
		var label := Label.new()
		label.text = caption
		label.add_theme_color_override("font_color", STYLE.WHITE)
		label.add_theme_font_size_override("font_size", 18)
		column.add_child(label)
	return column


func _dismantle() -> void:
	var dialog := _new_dialog("解体武器", 460)
	dialog.dialog_text = "武器会变为同类模具。\nTEC 达到 255、锻造等级 5 以上时保留技能与效果。"
	dialog.confirmed.connect(func() -> void: _apply("dismantle"))
	dialog.popup_centered()


func _sharpen() -> void:
	var instance: Dictionary = runtime.get_instance(_selected_key)
	var record: Dictionary = runtime.rules.weapon(int(instance.get("weapon_id", -1)))
	var points: int = RULES.sharpen_points(int(runtime.progress(int(record.get("weapon_class", -1))).get("level", 0)))
	var dialog := _new_dialog("强刃 · 分配 %d 点" % points, 420)
	var column := _dialog_column(dialog, "剩余点数会保留在 TEC 中。")
	var allocation: Array[SpinBox] = []
	for index in 4:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", STYLE.GAP_M)
		column.add_child(row)
		var label := Label.new()
		label.text = ["攻击  每点 +2", "防御  每点 +3", "敏捷  每点 +1", "耐久  每点 +5"][index]
		label.add_theme_color_override("font_color", STYLE.WHITE)
		label.custom_minimum_size.x = 200
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var spin := SpinBox.new()
		spin.max_value = points
		spin.step = 1
		spin.custom_minimum_size.x = 120
		row.add_child(spin)
		allocation.append(spin)
	dialog.confirmed.connect(func() -> void:
		var values: Array = []
		for spin in allocation:
			values.append(int(spin.value))
		_apply("sharpen", {"allocation": values}))
	dialog.popup_centered()


func _reforge() -> void:
	var blank: Dictionary = runtime.get_instance(_selected_key)
	if not runtime.rules.is_blank(blank):
		_set_status("先解体为同类模具，再选择矿石。")
		return
	var dialog := _new_dialog("再锻造 · 选择矿石配方", 460)
	var column := _dialog_column(dialog)
	var picker := OptionButton.new()
	picker.custom_minimum_size.y = STYLE.ROW
	picker.fit_to_longest_item = false
	picker.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	column.add_child(picker)
	var class_code: int = runtime.rules.weapon_class(blank)
	for row in runtime.rules.data.get("weapons", []):
		if int(row["weapon_class"]) != class_code or int(row["id"]) >= 240:
			continue
		var amount: int = runtime.state.ore_count(int(row["ore_item_id"]))
		if amount <= 0:
			continue
		var ore_id := int(row["ore_item_id"])
		var ore: Dictionary = _ore_records.get(ore_id, {})
		picker.add_item("  %s ×%d" % [str(ore.get("name", "矿石")), amount], int(row["id"]))
		picker.set_item_icon(picker.item_count - 1, _weapon_texture({"weapon_id": int(row["id"]), "slots": []}, [], 32))
	if picker.item_count == 0:
		dialog.queue_free()
		_set_status("没有可用矿石。")
		return
	var art := OptionButton.new()
	var effect := OptionButton.new()
	for option in [art, effect]:
		option.custom_minimum_size.y = STYLE.ROW
		option.fit_to_longest_item = false
		column.add_child(option)
	var update := func(_index: int = 0) -> void:
		var recipe: Dictionary = runtime.rules.weapon(picker.get_selected_id())
		_fill_skill_options(art, "arts", _unique_ids([blank["art_id"], recipe["default_art_id_30"]]), int(recipe["default_art_id_30"]))
		_fill_skill_options(effect, "effects", _unique_ids([blank["effect_id"], recipe["default_effect_id_2F"]]), int(recipe["default_effect_id_2F"]))
	picker.item_selected.connect(update)
	update.call()
	dialog.confirmed.connect(func() -> void: _apply("reforge", {"weapon_id": picker.get_selected_id(), "art_id": art.get_selected_id(), "effect_id": effect.get_selected_id()}))
	dialog.popup_centered()


func _unique_ids(values: Array) -> Array:
	var result: Array = []
	for value in values:
		if not result.has(int(value)):
			result.append(int(value))
	return result


func _apply(operation: String, arguments: Dictionary = {}) -> void:
	var result: Dictionary = runtime.perform(operation, _selected_key, arguments)
	if not result.get("ok", false):
		_set_status(str(result.get("error", "操作失败")))
		return
	_set_status("%s完成　锻造经验 +%d" % [{"enhance": "强化", "remove": "强化解除", "sharpen": "强刃", "dismantle": "解体", "reforge": "再锻造"}.get(operation, operation), int(result.get("xp_awarded", 0))])
	_refresh()
	operation_committed.emit()


func _exchange() -> void:
	if is_trial:
		_set_status("素材已备齐。")
		return
	var dialog := _new_dialog("补充强化素材", 420)
	var column := _dialog_column(dialog, "消耗金币补充强化素材。每种最多持有 99 个。")
	var picker := OptionButton.new()
	picker.custom_minimum_size.y = STYLE.ROW
	picker.fit_to_longest_item = false
	picker.add_theme_constant_override("icon_max_width", 32)
	picker.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	column.add_child(picker)
	for row in runtime.rules.data.get("materials", []):
		picker.add_item("  %s ×%d　%d 金币" % [str(row.get("name", "素材")), runtime.state.material_count(int(row["id"])), int(row["sell_price"])], int(row["id"]))
		picker.set_item_icon(picker.item_count - 1, _material_texture(int(row["id"])))
	var amount_row := HBoxContainer.new()
	amount_row.add_theme_constant_override("separation", STYLE.GAP_M)
	column.add_child(amount_row)
	var amount_label := Label.new()
	amount_label.text = "数量"
	amount_label.add_theme_color_override("font_color", STYLE.WHITE)
	amount_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amount_row.add_child(amount_label)
	var amount := SpinBox.new()
	amount.min_value = 1
	amount.max_value = 99
	amount.value = 1
	amount.custom_minimum_size.x = 120
	amount_row.add_child(amount)
	var total := Label.new()
	total.add_theme_color_override("font_color", STYLE.WHITE)
	total.add_theme_font_size_override("font_size", 18)
	column.add_child(total)
	var update := func(_value: float = 0.0) -> void:
		var material: Dictionary = runtime.rules.material(picker.get_selected_id())
		total.text = "合计 %d 金币" % (int(material["sell_price"]) * int(amount.value))
	picker.item_selected.connect(update)
	amount.value_changed.connect(update)
	update.call()
	dialog.confirmed.connect(func() -> void:
		var result: Dictionary = runtime.exchange_material(picker.get_selected_id(), int(amount.value))
		_set_status("获得 %d 个素材，支付 %d 金币。" % [int(amount.value), -int(result.get("gold_delta", 0))] if result.get("ok", false) else str(result.get("error", "兑换失败")))
		if result.get("ok", false):
			_refresh()
			operation_committed.emit())
	dialog.popup_centered()


func _set_status(value: String) -> void:
	_status.text = value
	_status.visible = not value.is_empty()


func _set_enabled(enabled: bool) -> void:
	for key in _action_buttons:
		(_action_buttons[key] as Button).disabled = not enabled
	for selector in _material_selectors:
		selector.disabled = not enabled
	if not enabled:
		return
	var instance: Dictionary = runtime.get_instance(_selected_key)
	if instance.is_empty():
		return
	var blank: bool = runtime.rules.is_blank(instance)
	var level := int(runtime.progress(runtime.rules.weapon_class(instance)).get("level", 0))
	_action_buttons["remove"].disabled = instance.get("slots", []).all(func(value: int) -> bool: return value == EMPTY)
	_action_buttons["reforge"].disabled = not blank
	_action_buttons["sharpen"].disabled = int(instance.get("tec", 0)) != 255 or level < 3
