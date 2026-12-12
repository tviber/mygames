extends Control

signal clicked(uid: String)

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const UIStyle = preload("res://scripts/exploration/ui_style.gd")

const IVORY := UIStyle.TEXT
const HONEY := UIStyle.GOLD
const SKY := UIStyle.STEEL
const LEAF := UIStyle.SAGE
const ROSE := UIStyle.BLOOD
const INK := UIStyle.TEXT
const SKIN := Color("#d8b89b")

const STATUS_NAMES := BattleRules.STATUS_NAMES

var uid := ""
var kind := "ally"
var display_name := "冒险者"
var level := 1
var character_id := ""
var enemy_id := ""
var is_boss := false
var accent := UIStyle.GOLD

var body_offset: Vector2 = Vector2.ZERO:
	set(value):
		body_offset = value
		_update_content_positions()
		queue_redraw()
var shake_offset: Vector2 = Vector2.ZERO:
	set(value):
		shake_offset = value
		_update_content_positions()
		queue_redraw()
var idle_y: float = 0.0:
	set(value):
		idle_y = value
		_update_content_positions()
		queue_redraw()

var _sprite: AnimatedSprite2D = null
var _art_rect: TextureRect = null
var _has_frames := false
var _has_art := false
var _plate: PanelContainer = null
var _plate_name: Label = null
var _plate_hp: ProgressBar = null
var _plate_mp: ProgressBar = null
var _plate_status: Label = null
var _hit_material: ShaderMaterial = null
var _hit_flash_tween: Tween = null
var _show_plate := false
var _compact := false
var _active := false
var _targetable := false
var _targeted := false
var _defeated := false
var _idle_tween: Tween = null
var _hitstop_generation := 0
var _hitstop_deadline_msec := 0
var _frame_width := 512
var _frame_height := 512
var _ui_scale := 1.0
var _plate_scale := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	gui_input.connect(_on_gui_input)
	resized.connect(_update_content_positions)
	_update_content_positions()
	_start_idle_loop()


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func setup(data: Dictionary) -> void:
	uid = str(data.get("uid", ""))
	kind = str(data.get("kind", "ally"))
	display_name = str(data.get("name", "冒险者"))
	level = int(data.get("level", 1))
	character_id = str(data.get("character_id", ""))
	enemy_id = str(data.get("enemy_id", ""))
	is_boss = bool(data.get("boss", false))
	accent = Color.from_string(str(data.get("color", "#dfbd82")), UIStyle.GOLD)
	_show_plate = bool(data.get("show_plate", kind == "enemy"))
	var visual_data := data.duplicate()
	var supplied_manifest: Dictionary = data.get("manifest", {})
	if kind == "enemy" and supplied_manifest.is_empty() and not enemy_id.is_empty():
		supplied_manifest = DataDB.enemy_battle_frames(enemy_id)
	visual_data["manifest"] = supplied_manifest
	_build_visual(visual_data)
	if _show_plate:
		_build_plate()
	queue_redraw()
	if is_node_ready():
		_update_content_positions()
		_start_idle_loop()


func set_compact(value: bool, scale_factor: float = 1.0) -> void:
	_compact = value
	_ui_scale = scale_factor if value else 1.0
	_apply_plate_fonts()
	_update_content_positions()


func set_plate_scale(value: float) -> void:
	var clamped := clampf(value, 0.55, 1.0)
	if is_equal_approx(clamped, _plate_scale):
		return
	_plate_scale = clamped
	_apply_plate_fonts()
	_update_content_positions()
	queue_redraw()


func set_active(value: bool) -> void:
	_active = value
	queue_redraw()


func set_targetable(value: bool) -> void:
	_targetable = value
	if not value:
		_targeted = false
	queue_redraw()


func set_targeted(value: bool) -> void:
	_targeted = value and _targetable
	queue_redraw()


func update_status(hp: int, max_hp: int, mp: int = 0, max_mp: int = 0, statuses: Dictionary = {}, alive: bool = true) -> void:
	if _plate_hp != null:
		_plate_hp.max_value = maxi(1, max_hp)
		_plate_hp.value = clampi(hp, 0, maxi(1, max_hp))
	if _plate_mp != null:
		_plate_mp.visible = kind == "ally" and max_mp > 0
		_plate_mp.max_value = maxi(1, max_mp)
		_plate_mp.value = clampi(mp, 0, maxi(1, max_mp))
	if _plate_name != null:
		var boss_tag := "强敌 " if is_boss else ""
		if kind == "ally":
			_plate_name.text = "Lv.%d %s  %d/%d" % [level, display_name, hp, maxi(1, max_hp)]
		else:
			_plate_name.text = "%sLv.%d %s" % [boss_tag, level, display_name]
	if _plate_status != null:
		var status_parts: Array[String] = []
		for id in statuses.keys():
			var turns := int(statuses[id])
			if turns > 0:
				var label := str(STATUS_NAMES.get(id, id))
				status_parts.append("%s%d" % [label, turns])
		if not alive:
			status_parts.append("倒下")
		elif hp <= 0:
			status_parts.append("倒下")
		_plate_status.text = " · ".join(status_parts)
		_plate_status.visible = not _plate_status.text.is_empty()
	self_modulate = Color(1.0, 1.0, 1.0, 1.0) if alive else Color(0.82, 0.78, 0.76, 0.68)
	if _plate_hp != null:
		_plate_hp.modulate = Color.WHITE


func play_attack(pacing: float = 1.0) -> void:
	if _defeated:
		return
	if _has_frames and _sprite != null and _sprite.sprite_frames.has_animation("attack"):
		_sprite.play("attack", clampf(1.55 / maxf(0.05, pacing), 0.75, 4.0))


func play_idle() -> void:
	if _defeated:
		return
	if _has_frames and _sprite != null and _sprite.sprite_frames.has_animation("idle"):
		_sprite.speed_scale = 1.0
		_sprite.play("idle")


func play_victory() -> void:
	if _defeated:
		return
	if _has_frames and _sprite != null and _sprite.sprite_frames.has_animation("victory"):
		_sprite.play("victory")
	var tween: Tween = create_tween()
	for index in range(2):
		tween.tween_property(self, "idle_y", -12.0, 0.22).set_trans(Tween.TRANS_SINE)
		tween.tween_property(self, "idle_y", 2.0, 0.22).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "idle_y", 0.0, 0.2)


func play_hurt(critical: bool = false) -> void:
	if _defeated:
		return
	if _has_frames and _sprite != null and _sprite.sprite_frames.has_animation("hurt"):
		_sprite.play("hurt", 1.0, true)
	if _hit_flash_tween != null and _hit_flash_tween.is_valid():
		_hit_flash_tween.kill()
	var flash_strength := 0.96 if critical else 0.82
	_set_hit_flash(flash_strength)
	_hit_flash_tween = create_tween()
	_hit_flash_tween.tween_method(_set_hit_flash, flash_strength, 0.0, 0.16)
	var shake: Tween = create_tween()
	for index in range(4):
		var direction := -1.0 if index % 2 == 0 else 1.0
		shake.tween_property(self, "shake_offset", Vector2(direction * 5.0, -2.0), 0.035)
	shake.tween_property(self, "shake_offset", Vector2.ZERO, 0.055)


func apply_hitstop(duration: float) -> void:
	if _defeated or duration <= 0.0:
		return
	var now := Time.get_ticks_msec()
	_hitstop_deadline_msec = maxi(_hitstop_deadline_msec, now + roundi(duration * 1000.0))
	_hitstop_generation += 1
	var generation := _hitstop_generation
	if _sprite != null:
		_sprite.pause()
	if _idle_tween != null and _idle_tween.is_valid():
		_idle_tween.pause()
	var timer := get_tree().create_timer(duration)
	timer.timeout.connect(_finish_hitstop.bind(generation))


func get_impact_position() -> Vector2:
	if _sprite != null:
		return _sprite.global_position
	if _art_rect != null:
		return _art_rect.get_global_rect().get_center()
	var body_height := maxf(1.0, size.y - _plate_height())
	return global_position + Vector2(size.x * 0.5, body_height * 0.5)


func get_effect_scale() -> float:
	if _sprite != null:
		var displayed_width := float(_frame_width) * absf(_sprite.scale.x)
		return clampf(displayed_width / 220.0, 0.65, 1.25)
	if _art_rect != null:
		return clampf(minf(_art_rect.size.x, _art_rect.size.y) / 220.0, 0.65, 1.25)
	return 1.0


func _finish_hitstop(generation: int) -> void:
	if generation != _hitstop_generation or _defeated:
		return
	var remaining := float(_hitstop_deadline_msec - Time.get_ticks_msec()) / 1000.0
	if remaining > 0.0:
		var timer := get_tree().create_timer(remaining)
		timer.timeout.connect(_finish_hitstop.bind(generation))
		return
	_hitstop_deadline_msec = 0
	if _sprite != null:
		_sprite.play()
	if _idle_tween != null and _idle_tween.is_valid():
		_idle_tween.play()


func _set_hit_flash(amount: float) -> void:
	if _hit_material != null:
		_hit_material.set_shader_parameter("hit_flash", clampf(amount, 0.0, 1.0))


func play_enemy_defeat() -> void:
	if _defeated:
		return
	_defeated = true
	_hitstop_generation += 1
	_stop_idle_loop()
	pivot_offset = size * 0.5
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.48)
	tween.tween_property(self, "scale", Vector2(0.82, 0.82), 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tween.finished
	visible = false


func play_hero_defeat() -> void:
	if _defeated:
		return
	_defeated = true
	_hitstop_generation += 1
	_stop_idle_loop()
	pivot_offset = size * 0.5
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "modulate", Color(0.7, 0.65, 0.65, 0.36), 0.35)
	tween.tween_property(self, "rotation", 0.08, 0.35).set_trans(Tween.TRANS_SINE)


func restore_from_defeat() -> void:
	_defeated = false
	rotation = 0.0
	scale = Vector2.ONE
	modulate = Color.WHITE
	self_modulate = Color.WHITE
	visible = true
	_hitstop_generation += 1
	_hitstop_deadline_msec = 0
	_set_hit_flash(0.0)
	_start_idle_loop()
	play_idle()


func _build_visual(data: Dictionary) -> void:
	var manifest: Dictionary = data.get("manifest", {})
	if not manifest.is_empty():
		var sheet_path := str(manifest.get("sheet", ""))
		if not sheet_path.is_empty() and ResourceLoader.exists(sheet_path):
			var loaded: Resource = load(sheet_path)
			if loaded is Texture2D:
				_build_sprite_frames(manifest, loaded as Texture2D)

	if not _has_frames:
		var portrait_path := str(data.get("portrait_path", ""))
		if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
			var portrait_resource: Resource = load(portrait_path)
			if portrait_resource is Texture2D:
				_art_rect = TextureRect.new()
				_art_rect.texture = portrait_resource as Texture2D
				_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				_art_rect.flip_h = false
				_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_art_rect.material = _create_hit_material()
				add_child(_art_rect)
				_has_art = true
	if _has_frames:
		_has_art = true


func _build_sprite_frames(manifest: Dictionary, sheet: Texture2D) -> void:
	_frame_width = maxi(1, int(manifest.get("frame_width", 512)))
	_frame_height = maxi(1, int(manifest.get("frame_height", 512)))
	var fps := maxf(1.0, float(manifest.get("fps", 9.0)))
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	var added_any := false
	for animation_name in ["idle", "attack", "victory", "hurt"]:
		var indices: Array = manifest.get(animation_name, [])
		if indices.is_empty():
			continue
		frames.add_animation(animation_name)
		frames.set_animation_speed(animation_name, fps)
		frames.set_animation_loop(animation_name, animation_name in ["idle", "victory"])
		for raw_index in indices:
			var frame_index := maxi(0, int(raw_index))
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = Rect2(float(frame_index * _frame_width), 0.0, float(_frame_width), float(_frame_height))
			frames.add_frame(animation_name, atlas)
			added_any = true
	if not added_any:
		return
	_sprite = AnimatedSprite2D.new()
	_sprite.sprite_frames = frames
	_sprite.centered = true
	_sprite.flip_h = false
	_sprite.material = _create_hit_material()
	if frames.has_animation("idle"):
		_sprite.animation = "idle"
	_sprite.play()
	_sprite.animation_finished.connect(_on_sprite_animation_finished)
	add_child(_sprite)
	_has_frames = true


func _on_sprite_animation_finished() -> void:
	if _sprite != null and _sprite.animation == "hurt" and not _defeated:
		play_idle()


func _create_hit_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 texel = texture(TEXTURE, UV) * COLOR;
	texel.rgb = mix(texel.rgb, vec3(1.0), hit_flash);
	COLOR = texel;
}
"""
	_hit_material = ShaderMaterial.new()
	_hit_material.shader = shader
	_hit_material.set_shader_parameter("hit_flash", 0.0)
	return _hit_material


func _build_plate() -> void:
	_plate = PanelContainer.new()
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxEmpty.new()
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	_plate.add_theme_stylebox_override("panel", style)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 1)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.add_child(body)

	_plate_name = Label.new()
	_plate_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_plate_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_plate_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_plate_name.max_lines_visible = 2
	_plate_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_plate_name.add_theme_color_override("font_color", INK)
	_plate_name.add_theme_font_override("font", UIStyle.get_heading_font())
	_plate_name.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_plate_name.add_theme_constant_override("shadow_offset_x", 0)
	_plate_name.add_theme_constant_override("shadow_offset_y", 2)
	_plate_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_plate_name)

	_plate_hp = ProgressBar.new()
	_plate_hp.show_percentage = false
	_plate_hp.max_value = 1.0
	_plate_hp.value = 1.0
	_plate_hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hp_bg := StyleBoxFlat.new()
	hp_bg.bg_color = Color(1, 1, 1, 0.10)
	hp_bg.set_corner_radius_all(4)
	var hp_fill := StyleBoxFlat.new()
	hp_fill.bg_color = ROSE if is_boss else LEAF
	hp_fill.set_corner_radius_all(4)
	_plate_hp.add_theme_stylebox_override("background", hp_bg)
	_plate_hp.add_theme_stylebox_override("fill", hp_fill)
	body.add_child(_plate_hp)

	_plate_mp = ProgressBar.new()
	_plate_mp.show_percentage = false
	_plate_mp.max_value = 1.0
	_plate_mp.value = 1.0
	_plate_mp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate_mp.visible = kind == "ally"
	var mp_bg := StyleBoxFlat.new()
	mp_bg.bg_color = Color(1, 1, 1, 0.08)
	mp_bg.set_corner_radius_all(3)
	var mp_fill := StyleBoxFlat.new()
	mp_fill.bg_color = SKY
	mp_fill.set_corner_radius_all(3)
	_plate_mp.add_theme_stylebox_override("background", mp_bg)
	_plate_mp.add_theme_stylebox_override("fill", mp_fill)
	body.add_child(_plate_mp)

	_plate_status = Label.new()
	_plate_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_plate_status.add_theme_color_override("font_color", UIStyle.BLOOD_SOFT)
	_plate_status.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_plate_status.add_theme_constant_override("shadow_offset_y", 1)
	_plate_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate_status.visible = false
	body.add_child(_plate_status)

	add_child(_plate)
	_apply_plate_fonts()


func _apply_plate_fonts() -> void:
	if _plate_name == null:
		return
	var name_size := roundi(17.0 * _ui_scale * _plate_scale) if _compact else roundi(18.0 * _plate_scale)
	if is_boss:
		name_size += 2
	_plate_name.add_theme_font_size_override("font_size", maxi(11, name_size))
	_plate_hp.custom_minimum_size = Vector2(0.0, maxf(3.0, (6.0 * _ui_scale if _compact else 6.0) * _plate_scale))
	if _plate_mp != null:
		_plate_mp.custom_minimum_size = Vector2(0.0, maxf(2.0, (4.0 * _ui_scale if _compact else 4.0) * _plate_scale))
	var status_size := roundi(15.0 * _ui_scale * _plate_scale) if _compact else roundi(14.0 * _plate_scale)
	_plate_status.add_theme_font_size_override("font_size", maxi(11, status_size))


func _update_content_positions() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var plate_height := _plate_height()
	var total_offset := body_offset + shake_offset + Vector2(0.0, idle_y)
	if _sprite != null:
		var visual_height := maxf(30.0, size.y - plate_height - 8.0)
		var fit_scale := minf(size.x * 0.92 / float(_frame_width), visual_height / float(_frame_height))
		_sprite.scale = Vector2(fit_scale, fit_scale)
		var base_y := size.y - plate_height - 4.0
		_sprite.position = Vector2(size.x * 0.5, base_y) + total_offset - Vector2(0.0, float(_frame_height) * fit_scale * 0.5)
	if _art_rect != null:
		_art_rect.position = Vector2(4.0, 2.0) + total_offset
		_art_rect.size = Vector2(maxf(1.0, size.x - 8.0), maxf(1.0, size.y - plate_height - 6.0))
	if _plate != null:
		_plate.position = Vector2(0.0, size.y - plate_height)
		_plate.size = Vector2(size.x, plate_height)


func _plate_height() -> float:
	if not _show_plate:
		return 0.0
	var base_height := 52.0 if is_boss else (54.0 if kind == "ally" else 47.0)
	if display_name.length() >= 6:
		base_height = 62.0 if is_boss else 58.0
	elif display_name.length() >= 4:
		base_height = 58.0 if is_boss else 55.0
	if _compact:
		return base_height * _ui_scale * _plate_scale
	return base_height * _plate_scale


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var plate_height := _plate_height()
	var total_offset := body_offset + shake_offset + Vector2(0.0, idle_y)
	var base := Vector2(size.x * 0.5, size.y - plate_height - 4.0) + total_offset
	var visual_height := maxf(20.0, size.y - plate_height - 8.0)
	var scale_factor := minf(size.x * 0.74, visual_height * 0.72) / 100.0
	scale_factor = maxf(0.36, scale_factor)

	if is_boss:
		var pulse := 1.0 + sin(Time.get_ticks_msec() * 0.004) * 0.08
		draw_circle(base + Vector2(0.0, -54.0 * scale_factor), 58.0 * scale_factor * pulse, Color(ROSE, 0.09))
		draw_arc(base + Vector2(0.0, -54.0 * scale_factor), 52.0 * scale_factor * pulse, 0.0, TAU, 48, Color(ROSE, 0.28), 2.0, true)
		for index in range(6):
			var angle := TAU * float(index) / 6.0 + Time.get_ticks_msec() * 0.0005
			var sparkle := base + Vector2(cos(angle) * 58.0, sin(angle) * 34.0 - 42.0) * scale_factor
			draw_circle(sparkle, 2.2 * scale_factor, Color(1.0, 0.82, 0.45, 0.7))

	draw_colored_polygon(_ellipse_points(base + Vector2(0.0, 2.0), 51.0 * scale_factor, 13.0 * scale_factor), Color(0.31, 0.22, 0.15, 0.19))
	if _active or _targeted:
		var ring_color := HONEY if _targeted else SKY
		draw_polyline(_closed(_ellipse_points(base + Vector2(0.0, 2.0), 56.0 * scale_factor, 16.0 * scale_factor)), Color(ring_color, 0.9), 3.0, true)
		draw_polyline(_closed(_ellipse_points(base + Vector2(0.0, 2.0), 48.0 * scale_factor, 13.0 * scale_factor)), Color(1.0, 1.0, 1.0, 0.65), 1.2, true)

	if not _has_frames and not _has_art:
		if kind == "enemy":
			_draw_enemy_silhouette(base, scale_factor)
		else:
			_draw_hero_silhouette(base, scale_factor)

	if _targeted:
		var bob := sin(Time.get_ticks_msec() * 0.008) * 4.0
		var arrow_center := Vector2(base.x, base.y - visual_height + 4.0 + bob)
		var arrow := PackedVector2Array([
			arrow_center + Vector2(-11.0, -14.0),
			arrow_center + Vector2(11.0, -14.0),
			arrow_center + Vector2(0.0, 2.0),
		])
		draw_colored_polygon(arrow, UIStyle.GOLD_BRIGHT)
		draw_polyline(_closed(arrow), UIStyle.GOLD_DIM, 2.0, true)


func _draw_hero_silhouette(base: Vector2, scale_factor: float) -> void:
	var lean := sin(Time.get_ticks_msec() * 0.002 + float(uid.hash() % 100)) * 0.02
	var body_color := accent
	var dark := accent.darkened(0.25)
	var light := accent.lightened(0.3)
	var head_center := base + Vector2(0.0, -68.0 * scale_factor)
	var cape := PackedVector2Array([
		head_center + Vector2(-13.0, 15.0) * scale_factor,
		head_center + Vector2(-26.0, 66.0) * scale_factor,
		head_center + Vector2(4.0, 56.0) * scale_factor,
		head_center + Vector2(18.0, 22.0) * scale_factor,
	])
	draw_colored_polygon(cape, dark)
	_draw_outlined_polygon(cape, Color(1.0, 0.98, 0.9, 0.8), 1.2)

	draw_line(head_center + Vector2(-9.0, 44.0) * scale_factor, head_center + Vector2(-15.0, 72.0) * scale_factor, dark, 9.0 * scale_factor, true)
	draw_line(head_center + Vector2(9.0, 44.0) * scale_factor, head_center + Vector2(15.0, 72.0) * scale_factor, dark, 9.0 * scale_factor, true)
	draw_line(head_center + Vector2(-13.0, 72.0) * scale_factor, head_center + Vector2(-18.0, 77.0) * scale_factor, INK, 5.0 * scale_factor, true)
	draw_line(head_center + Vector2(13.0, 72.0) * scale_factor, head_center + Vector2(18.0, 77.0) * scale_factor, INK, 5.0 * scale_factor, true)

	var torso := PackedVector2Array([
		head_center + Vector2(-14.0, 17.0) * scale_factor,
		head_center + Vector2(14.0, 17.0) * scale_factor,
		head_center + Vector2(20.0, 54.0) * scale_factor,
		head_center + Vector2(-20.0, 54.0) * scale_factor,
	])
	draw_colored_polygon(torso, body_color)
	_draw_outlined_polygon(torso, Color(1.0, 0.98, 0.9, 0.86), 1.5)
	draw_rect(Rect2(head_center + Vector2(-15.0, 36.0) * scale_factor, Vector2(30.0, 5.0) * scale_factor), HONEY)

	draw_line(head_center + Vector2(-13.0, 22.0) * scale_factor, head_center + Vector2(-28.0, 47.0) * scale_factor, body_color.lightened(0.08), 8.0 * scale_factor, true)
	draw_line(head_center + Vector2(13.0, 22.0) * scale_factor, head_center + Vector2(27.0, 44.0) * scale_factor, body_color.lightened(0.08), 8.0 * scale_factor, true)
	draw_circle(head_center + Vector2(-29.0, 49.0) * scale_factor, 4.5 * scale_factor, SKIN)
	draw_circle(head_center + Vector2(28.0, 46.0) * scale_factor, 4.5 * scale_factor, SKIN)

	draw_circle(head_center, 16.0 * scale_factor, SKIN)
	draw_arc(head_center, 16.0 * scale_factor, PI, TAU, 18, dark, 7.0 * scale_factor, true)
	draw_colored_polygon(PackedVector2Array([
		head_center + Vector2(-15.0, -10.0) * scale_factor,
		head_center + Vector2(-24.0, -17.0) * scale_factor,
		head_center + Vector2(-8.0, -14.0) * scale_factor,
	]), dark)
	draw_circle(head_center + Vector2(-5.0, 1.0), 1.5 * scale_factor, INK)
	draw_circle(head_center + Vector2(5.0, 1.0), 1.5 * scale_factor, INK)
	draw_line(head_center + Vector2(-4.0, 8.0) * scale_factor, head_center + Vector2(4.0, 8.0) * scale_factor, Color(0.62, 0.42, 0.40, 1.0), 1.2 * scale_factor, true)

	var weapon_angle := 0.32 + lean
	var hand := head_center + Vector2(27.0, 44.0) * scale_factor
	var blade_end := hand + Vector2(cos(-weapon_angle), sin(-weapon_angle)) * 58.0 * scale_factor
	draw_line(hand, blade_end, Color("#f9f1d3"), 4.0 * scale_factor, true)
	draw_line(hand + Vector2(-5.0, 3.0) * scale_factor, hand + Vector2(5.0, -3.0) * scale_factor, HONEY, 4.0 * scale_factor, true)
	draw_circle(blade_end, 2.5 * scale_factor, Color("#fffdf1"))


func _draw_enemy_silhouette(base: Vector2, scale_factor: float) -> void:
	var wobble := sin(Time.get_ticks_msec() * 0.0025 + float(uid.hash() % 80)) * 2.0
	var center := base + Vector2(wobble, -47.0 * scale_factor)
	var shade := accent.darkened(0.24)
	var glow := accent.lightened(0.17)
	var body_radius := 37.0 * scale_factor
	if is_boss:
		body_radius *= 1.18
	draw_circle(center + Vector2(0.0, 2.0), body_radius, shade)
	draw_circle(center + Vector2(-10.0, -4.0) * scale_factor, body_radius * 0.82, accent)
	draw_circle(center + Vector2(12.0, 5.0) * scale_factor, body_radius * 0.68, accent)
	var horn_height := 23.0 * scale_factor * (1.2 if is_boss else 1.0)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-24.0, -20.0) * scale_factor,
		center + Vector2(-40.0, -20.0 - horn_height) * scale_factor,
		center + Vector2(-8.0, -31.0) * scale_factor,
	]), glow)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(23.0, -21.0) * scale_factor,
		center + Vector2(40.0, -18.0 - horn_height) * scale_factor,
		center + Vector2(8.0, -31.0) * scale_factor,
	]), glow)
	draw_circle(center + Vector2(-12.0, -5.0), 4.0 * scale_factor, Color("#fff6cf"))
	draw_circle(center + Vector2(12.0, -5.0), 4.0 * scale_factor, Color("#fff6cf"))
	draw_circle(center + Vector2(-11.0, -5.0), 1.8 * scale_factor, ROSE)
	draw_circle(center + Vector2(13.0, -5.0), 1.8 * scale_factor, ROSE)
	draw_line(center + Vector2(-13.0, 15.0) * scale_factor, center + Vector2(14.0, 18.0) * scale_factor, shade, 3.0 * scale_factor, true)
	draw_line(center + Vector2(-31.0, 9.0) * scale_factor, center + Vector2(-45.0, 31.0) * scale_factor, shade, 7.0 * scale_factor, true)
	draw_line(center + Vector2(30.0, 10.0) * scale_factor, center + Vector2(45.0, 28.0) * scale_factor, shade, 7.0 * scale_factor, true)
	if is_boss:
		draw_arc(center, body_radius + 9.0, 0.0, TAU, 48, Color(HONEY, 0.5), 2.0, true)


func _draw_outlined_polygon(points: PackedVector2Array, outline: Color, width: float) -> void:
	var closed := _closed(points)
	if closed.size() >= 3:
		draw_polyline(closed, outline, width, true)


func _ellipse_points(center: Vector2, radius_x: float, radius_y: float, segments: int = 28) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in range(segments):
		var angle := TAU * float(index) / float(segments)
		points.append(center + Vector2(cos(angle) * radius_x, sin(angle) * radius_y))
	return points


func _closed(points: PackedVector2Array) -> PackedVector2Array:
	var result: PackedVector2Array = points.duplicate()
	if not result.is_empty():
		result.append(result[0])
	return result


func _start_idle_loop() -> void:
	_stop_idle_loop()
	if _defeated:
		return
	var amplitude := 4.0 if kind == "enemy" else 2.2
	if is_boss:
		amplitude = 5.0
	_idle_tween = create_tween()
	_idle_tween.set_loops()
	_idle_tween.tween_property(self, "idle_y", amplitude, 0.86 + float(uid.hash() % 23) * 0.01).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_idle_tween.tween_property(self, "idle_y", -amplitude * 0.55, 0.86 + float(uid.hash() % 19) * 0.01).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _stop_idle_loop() -> void:
	if _idle_tween != null and _idle_tween.is_valid():
		_idle_tween.kill()
	_idle_tween = null


func _on_gui_input(event: InputEvent) -> void:
	if _defeated and not _targetable:
		return
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			clicked.emit(uid)
			accept_event()
	elif event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		if touch_event.pressed:
			clicked.emit(uid)
			accept_event()
