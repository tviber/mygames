class_name TitleScreen
extends Control

signal start_new_requested(hero_gender: String)
signal continue_requested

var _title_layer: Control
var _select_layer: Control
var _continue_btn: Button

var _selected_gender: String = "male" # "male" or "female"
var _closeup_rect: TextureRect
var _front_rect: TextureRect
var _back_rect: TextureRect
var _confirm_btn: Button
var _tex_male: Texture2D
var _tex_female: Texture2D


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tex_male = _load_tex("res://assets/cg/hero_select_male.png")
	_tex_female = _load_tex("res://assets/cg/hero_select_female.png")
	_build_title_layer()
	_build_select_layer()


func _build_title_layer() -> void:
	_title_layer = Control.new()
	_title_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_title_layer)

	var bg_cg := TextureRect.new()
	bg_cg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_cg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg_cg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_cg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_cg.texture = _load_tex("res://assets/cg/title_cg.png")
	_title_layer.add_child(bg_cg)

	var tint := ColorRect.new()
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint.color = Color(0.04, 0.03, 0.07, 0.35)
	_title_layer.add_child(tint)

	# Clean title logo at upper center (zero AI-slop changelog text!)
	var title := Label.new()
	title.text = "召唤之夜 · 铸剑物语2"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(240, 128)
	title.size = Vector2(800, 72)
	title.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	title.add_theme_color_override("font_outline_color", Color(0.10, 0.06, 0.04, 0.98))
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_font_size_override("font_size", 52)
	_title_layer.add_child(title)

	# Clean floating menu buttons at lower center
	var menu_card := PanelContainer.new()
	menu_card.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(28, 20, 12, Color(0.06, 0.05, 0.09, 0.84)))
	menu_card.position = Vector2(460, 456)
	menu_card.size = Vector2(360, 148)
	_title_layer.add_child(menu_card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	menu_card.add_child(v)

	var new_btn := Button.new()
	new_btn.text = "新游戏"
	UIStyle.style_button(new_btn, UIStyle.GOLD_BRIGHT)
	new_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click")
		_open_hero_select()
	)
	v.add_child(new_btn)

	_continue_btn = Button.new()
	_continue_btn.text = "继续游戏"
	UIStyle.style_button(_continue_btn)
	_continue_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click")
		continue_requested.emit()
	)
	v.add_child(_continue_btn)


func _build_select_layer() -> void:
	# Faithful Summon Night: Swordcraft Story 2 Protagonist Select Screen!
	_select_layer = Control.new()
	_select_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_select_layer.visible = false
	_select_layer.draw.connect(_draw_select_bg)
	add_child(_select_layer)

	# Dimmed unselected hero behind on the right
	_back_rect = TextureRect.new()
	_back_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_back_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_back_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_back_rect.position = Vector2(820, 80)
	_back_rect.size = Vector2(480, 520)
	_back_rect.modulate = Color(0.62, 0.54, 0.44, 0.72)
	_back_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_layer.add_child(_back_rect)

	# Large close-up bust of selected hero on the left
	_closeup_rect = TextureRect.new()
	_closeup_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_closeup_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_closeup_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_closeup_rect.position = Vector2(-20, 86)
	_closeup_rect.size = Vector2(680, 540)
	_closeup_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_layer.add_child(_closeup_rect)

	# Active selected hero standing in front on the right
	_front_rect = TextureRect.new()
	_front_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_front_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_front_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_front_rect.position = Vector2(560, 74)
	_front_rect.size = Vector2(620, 560)
	_front_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_layer.add_child(_front_rect)

	# Top-left bold header: 主人公选择 (EXACTLY like original SC2!)
	var hdr := Label.new()
	hdr.text = "主人公选择"
	hdr.position = Vector2(44, 18)
	hdr.add_theme_font_size_override("font_size", 46)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.99, 0.95, 1.0))
	hdr.add_theme_color_override("font_outline_color", Color(0.36, 0.18, 0.04, 1.0))
	hdr.add_theme_constant_override("outline_size", 10)
	_select_layer.add_child(hdr)

	# Bottom bar: ◀ L / 艾奇 (or 艾尔) / R ▶ / 返回
	var bar := HBoxContainer.new()
	bar.position = Vector2(44, 636)
	bar.size = Vector2(1192, 62)
	bar.add_theme_constant_override("separation", 18)
	_select_layer.add_child(bar)

	var l_btn := Button.new()
	l_btn.text = "◀ L"
	l_btn.custom_minimum_size = Vector2(110, 54)
	UIStyle.style_button(l_btn, UIStyle.GOLD_BRIGHT)
	l_btn.pressed.connect(_toggle_gender)
	bar.add_child(l_btn)

	_confirm_btn = Button.new()
	_confirm_btn.custom_minimum_size = Vector2(220, 54)
	UIStyle.style_button(_confirm_btn, UIStyle.GOLD_BRIGHT)
	_confirm_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click")
		start_new_requested.emit(_selected_gender)
	)
	bar.add_child(_confirm_btn)

	var r_btn := Button.new()
	r_btn.text = "R ▶"
	r_btn.custom_minimum_size = Vector2(110, 54)
	UIStyle.style_button(r_btn, UIStyle.GOLD_BRIGHT)
	r_btn.pressed.connect(_toggle_gender)
	bar.add_child(r_btn)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp)

	var back_btn := Button.new()
	back_btn.text = "返回"
	back_btn.custom_minimum_size = Vector2(120, 54)
	UIStyle.style_button(back_btn)
	back_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click")
		_select_layer.visible = false
		_title_layer.visible = true
	)
	bar.add_child(back_btn)


func _draw_select_bg() -> void:
	# Authentic SC2 Protagonist Select sky-blue diamond plaid + warm orange zigzag header/footer!
	var w := 1280.0
	var h := 720.0
	_select_layer.draw_rect(Rect2(0, 0, w, h), Color(0.96, 0.98, 1.0, 1.0))
	var cell := 56.0
	var blue := Color(0.28, 0.66, 0.94, 1.0)
	for row in range(int(h / cell) + 2):
		for col in range(int(w / cell) + 2):
			var cx := col * cell + (cell * 0.5 if row % 2 == 1 else 0.0)
			var cy := row * cell
			var pts := PackedVector2Array([
				Vector2(cx, cy - cell * 0.42),
				Vector2(cx + cell * 0.42, cy),
				Vector2(cx, cy + cell * 0.42),
				Vector2(cx - cell * 0.42, cy),
			])
			_select_layer.draw_colored_polygon(pts, blue)
	# Top & bottom vibrant orange-gold banners
	_select_layer.draw_rect(Rect2(0, 0, w, 92), Color(0.96, 0.56, 0.04, 1.0))
	_select_layer.draw_rect(Rect2(0, 620, w, 100), Color(0.96, 0.60, 0.04, 1.0))
	# Crisp zigzag white-and-orange trim
	var zstep := 32.0
	for i in range(int(w / zstep) + 1):
		var x0 := i * zstep
		_select_layer.draw_line(Vector2(x0, 92), Vector2(x0 + zstep * 0.5, 110), Color.WHITE, 5.0)
		_select_layer.draw_line(Vector2(x0 + zstep * 0.5, 110), Vector2(x0 + zstep, 92), Color.WHITE, 5.0)
		_select_layer.draw_line(Vector2(x0, 620), Vector2(x0 + zstep * 0.5, 602), Color.WHITE, 5.0)
		_select_layer.draw_line(Vector2(x0 + zstep * 0.5, 602), Vector2(x0 + zstep, 620), Color.WHITE, 5.0)


func _open_hero_select() -> void:
	_title_layer.visible = false
	_select_layer.visible = true
	_refresh_hero_select()


func _toggle_gender() -> void:
	AudioManager.play_sfx("ui_click")
	_selected_gender = "female" if _selected_gender == "male" else "male"
	_refresh_hero_select()


func _refresh_hero_select() -> void:
	if _selected_gender == "male":
		_closeup_rect.texture = _tex_male
		_front_rect.texture = _tex_male
		_back_rect.texture = _tex_female
		_confirm_btn.text = "艾奇 · 决定"
	else:
		_closeup_rect.texture = _tex_female
		_front_rect.texture = _tex_female
		_back_rect.texture = _tex_male
		_confirm_btn.text = "艾尔 · 决定"
	_select_layer.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _select_layer.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_A, KEY_D, KEY_Q, KEY_E]:
			_toggle_gender()
			get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_ENTER, KEY_SPACE]:
			AudioManager.play_sfx("ui_click")
			start_new_requested.emit(_selected_gender)
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE:
			_select_layer.visible = false
			_title_layer.visible = true
			get_viewport().set_input_as_handled()


func open() -> void:
	visible = true
	_title_layer.visible = true
	_select_layer.visible = false
	_continue_btn.disabled = not GameState.has_save()


func _load_tex(path: String) -> Texture2D:
	return load(path) if ResourceLoader.exists(path) else null
