class_name DialogueOverlay
extends Control

signal line_changed(actor_id: String)
signal finished

var _lines: Array = []
var _idx: int = 0
var _cg_bg: TextureRect
var _bust_left: TextureRect
var _bust_right: TextureRect
var _card: PanelContainer
var _nameplate: PanelContainer
var _speaker_lbl: Label
var _counter_lbl: Label
var _body_rtl: RichTextLabel
var _scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build_ui()


func _build_ui() -> void:
	# Optional full-screen original CG backdrop (e.g. Night Moon CG / Ending CG)
	_cg_bg = TextureRect.new()
	_cg_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cg_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_cg_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cg_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_cg_bg.visible = false
	add_child(_cg_bg)

	# Click anywhere on backdrop advances dialogue cleanly
	var click_bg := Button.new()
	click_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	click_bg.flat = true
	click_bg.focus_mode = Control.FOCUS_NONE
	click_bg.pressed.connect(advance)
	add_child(click_bg)

	# Classic Summon Night on-screen Character Busts standing directly ABOVE the dialogue box!
	_bust_left = TextureRect.new()
	_bust_left.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bust_left.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bust_left.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_bust_left.position = Vector2(54, 254)
	_bust_left.size = Vector2(264, 264)
	_bust_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bust_left.visible = false
	add_child(_bust_left)

	_bust_right = TextureRect.new()
	_bust_right.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bust_right.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bust_right.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_bust_right.position = Vector2(962, 254)
	_bust_right.size = Vector2(264, 264)
	_bust_right.flip_h = true
	_bust_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bust_right.visible = false
	add_child(_bust_right)

	# Spacious full-width bottom dialogue box (borderless elevated frosted glass, NO portrait trapped inside)
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(28, 22, 18, UIStyle.BG_PANEL_DARK))
	_card.position = Vector2(70, 514)
	_card.size = Vector2(1140, 182)
	_card.custom_minimum_size = Vector2(1140, 182)
	add_child(_card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_card.add_child(v)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0, 86)
	UIStyle.enable_touch_scroll(_scroll)
	v.add_child(_scroll)

	_body_rtl = RichTextLabel.new()
	_body_rtl.fit_content = true
	_body_rtl.scroll_active = false
	_body_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_rtl.add_theme_color_override("default_color", UIStyle.IVORY)
	_body_rtl.add_theme_font_size_override("normal_font_size", 21)
	_body_rtl.add_theme_constant_override("line_separation", 4)
	_scroll.add_child(_body_rtl)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	v.add_child(footer)

	_counter_lbl = Label.new()
	_counter_lbl.add_theme_color_override("font_color", UIStyle.MUTED)
	_counter_lbl.add_theme_font_size_override("font_size", 16)
	footer.add_child(_counter_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(sp)

	var skip_btn := Button.new()
	skip_btn.text = "跳过"
	skip_btn.custom_minimum_size = Vector2(84, 38)
	skip_btn.focus_mode = Control.FOCUS_NONE
	UIStyle.style_button(skip_btn)
	skip_btn.pressed.connect(skip)
	footer.add_child(skip_btn)

	var next_btn := Button.new()
	next_btn.text = "继续"
	next_btn.custom_minimum_size = Vector2(104, 38)
	next_btn.focus_mode = Control.FOCUS_NONE
	UIStyle.style_button(next_btn, UIStyle.GOLD_BRIGHT)
	next_btn.pressed.connect(advance)
	footer.add_child(next_btn)

	# Floating Nameplate anchored cleanly along the top edge of the dialogue box
	_nameplate = PanelContainer.new()
	_nameplate.add_theme_stylebox_override("panel", UIStyle.make_hud_pill(18, 6, true))
	_nameplate.position = Vector2(94, 490)
	_nameplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_nameplate)

	_speaker_lbl = Label.new()
	_speaker_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	_speaker_lbl.add_theme_font_size_override("font_size", 20)
	_nameplate.add_child(_speaker_lbl)


func set_cg_backdrop(path: String) -> void:
	if path != "" and ResourceLoader.exists(path):
		_cg_bg.texture = load(path)
		_cg_bg.visible = true
	else:
		_cg_bg.texture = null
		_cg_bg.visible = false


func play_lines(lines: Array, cg_path: String = "") -> void:
	set_cg_backdrop(cg_path)
	_lines = lines
	_idx = 0
	if _lines.is_empty():
		visible = false
		finished.emit()
		return
	visible = true
	_show_current()


func _show_current() -> void:
	var line: Dictionary = _lines[_idx]
	var speaker: String = str(line.get("speaker", ""))
	_speaker_lbl.text = speaker
	_counter_lbl.text = "%d / %d" % [_idx + 1, _lines.size()]
	_body_rtl.text = str(line.get("text", ""))
	_scroll.scroll_vertical = 0

	var side: String = str(line.get("side", "left" if speaker == GameState.hero_name else "right"))
	var p_path: String = str(line.get("portrait", ""))
	var tex: Texture2D = load(p_path) if (p_path != "" and ResourceLoader.exists(p_path)) else null

	_nameplate.visible = not speaker.is_empty()
	_nameplate.reset_size()
	var np_w := _nameplate.get_combined_minimum_size().x

	if side == "left":
		_bust_left.texture = tex
		_bust_left.visible = (tex != null)
		_bust_left.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_bust_right.modulate = Color(0.55, 0.55, 0.62, 0.85)
		_nameplate.position = Vector2(94, 490)
	else:
		_bust_right.texture = tex
		_bust_right.visible = (tex != null)
		_bust_right.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_bust_left.modulate = Color(0.55, 0.55, 0.62, 0.85)
		_nameplate.position = Vector2(1186.0 - np_w, 490)

	line_changed.emit(str(line.get("actor_id", "")))


func advance() -> void:
	if not visible:
		return
	AudioManager.play_sfx("ui_click")
	_idx += 1
	if _idx >= _lines.size():
		_bust_left.visible = false
		_bust_right.visible = false
		set_cg_backdrop("")
		visible = false
		finished.emit()
	else:
		_show_current()


func skip() -> void:
	if not visible:
		return
	AudioManager.play_sfx("ui_click")
	_bust_left.visible = false
	_bust_right.visible = false
	set_cg_backdrop("")
	visible = false
	finished.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_ENTER]:
			advance()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE:
			skip()
			get_viewport().set_input_as_handled()
