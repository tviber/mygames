extends Control

const BattleFighterScript := preload("res://scripts/battle/battle_fighter.gd")
const BattleFxScript := preload("res://scripts/battle/battle_fx.gd")

const VIEWPORT_SIZE := Vector2(1280.0, 720.0)
const FEEDBACK_COLOR := Color("#e85b4d")

var _failures: Array[String] = []
var _stage: Control
var _fighter_layer: Control
var _fx_layer: Control
var _fx: Variant


func _ready() -> void:
	_build_test_stage()
	await get_tree().process_frame
	await _run_feedback_checks()
	if _failures.is_empty():
		print("BATTLE_FEEDBACK_OK")
		get_tree().quit(0)
	else:
		for failure in _failures:
			push_error("BATTLE_FEEDBACK_FAIL: " + failure)
		get_tree().quit(1)


func _build_test_stage() -> void:
	theme = load("res://themes/jrpg_theme.tres")
	var background := ColorRect.new()
	background.color = Color("#211a20")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	_stage = Control.new()
	_stage.name = "Stage"
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	var ground := ColorRect.new()
	ground.color = Color("#493a39")
	ground.anchor_top = 0.58
	ground.anchor_bottom = 1.0
	ground.anchor_right = 1.0
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(ground)

	_fighter_layer = Control.new()
	_fighter_layer.name = "Fighters"
	_fighter_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fighter_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_fighter_layer)

	_fx_layer = Control.new()
	_fx_layer.name = "Effects"
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_fx_layer)

	var flash_overlay := ColorRect.new()
	flash_overlay.name = "Flash"
	flash_overlay.color = Color(1.0, 0.92, 0.72, 0.0)
	flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(flash_overlay)

	_fx = BattleFxScript.new()
	_fx.bind(self, _stage, _fx_layer, flash_overlay)


func _run_feedback_checks() -> void:
	var attacker: Variant = _create_fighter(
		"kong",
		DataDB.character_battle_frames("kong"),
		Vector2(170.0, 238.0),
		false,
		false
	)
	var target: Variant = _create_fighter(
		"bone-knight",
		DataDB.enemy_battle_frames("bone-knight"),
		Vector2(795.0, 220.0),
		true,
		true
	)
	await get_tree().process_frame

	_check(attacker._has_frames, "hero battle animation sheet loaded")
	_check(target._has_frames, "enemy battle animation sheet loaded")
	_check(attacker._sprite != null, "hero AnimatedSprite2D exists")
	_check(target._sprite != null, "enemy AnimatedSprite2D exists")
	if attacker._sprite == null or target._sprite == null:
		return

	var impact_position: Vector2 = target.get_impact_position()
	var plate_center: Vector2 = target._plate.get_global_rect().get_center()
	_check(
		plate_center.y - impact_position.y > target._plate.size.y,
		"enemy impact anchor excludes the nameplate"
	)
	_check(target.get_effect_scale() > 0.0, "enemy impact scale is positive")

	_play_attack(attacker)
	_check(attacker._sprite.animation == "attack", "attack call selects attack animation")
	_check(attacker._sprite.is_playing(), "attack animation starts playing")

	_fx.spawn_sword_slash(attacker, target, FEEDBACK_COLOR, true, 1.0)
	_fx.spawn_impact_particles(target, FEEDBACK_COLOR, true, 1.3, 1.0)
	_fx.spawn_impact_streak(target, FEEDBACK_COLOR, true, 1.0)
	_fx.spawn_critical_blood(target, 1.0)
	_fx.spawn_hit_fx(target, FEEDBACK_COLOR, true, 32.0, 12.0, 38.0, 2.5, 1.0)
	target.play_hurt(true)
	target.apply_hitstop(0.12)
	_check(_fx_layer.get_child_count() >= 5, "slash, blood spray and particles are added to the Effects layer")
	var has_blood_spray := false
	var has_white_ring := false
	for effect in _fx_layer.get_children():
		if effect is Node2D and (effect as Node2D).get_child_count() > 20:
			has_blood_spray = true
			for child in (effect as Node2D).get_children():
				if child is Line2D and (child as Line2D).default_color.r > 0.9 and (child as Line2D).width >= 5.0:
					has_white_ring = true
	_check(has_blood_spray, "critical blood spray emits droplets")
	_check(has_white_ring, "critical hit expands a white ring")
	var particle_burst: Node2D = _fx_layer.get_child(1)
	if DisplayServer.get_name() != "headless":
		await get_tree().create_timer(0.03).timeout
		_check(
			float(target._hit_material.get_shader_parameter("hit_flash")) > 0.1,
			"hurt flash reaches the visible character sprite"
		)
		_check(not target._sprite.is_playing(), "target animation pauses while impact effects play")
		_check(_fx_layer.get_child_count() >= 3, "slash, particles and streak remain visible during their lifetime")
		for effect in _fx_layer.get_children():
			_check(effect is Node2D, "impact effects are separate visual nodes")
		await RenderingServer.frame_post_draw
		_capture_feedback_if_requested()
	else:
		await get_tree().process_frame
		_check(_fx_layer.get_child_count() >= 3, "slash, particles and streak remain visible during their lifetime")
		for effect in _fx_layer.get_children():
			_check(effect is Node2D, "impact effects are separate visual nodes")
	await get_tree().create_timer(0.12).timeout

	attacker.play_idle()
	await get_tree().process_frame
	var idle_frame: int = attacker._sprite.frame
	attacker.apply_hitstop(0.12)
	await get_tree().create_timer(0.045).timeout
	_check(not attacker._sprite.is_playing(), "hitstop pauses the current animation")
	_check(attacker._sprite.frame == idle_frame, "sprite frame stays fixed during hitstop")

	attacker.apply_hitstop(0.18)
	await get_tree().create_timer(0.12).timeout
	_check(not attacker._sprite.is_playing(), "overlapping hitstop extends the pause")
	await get_tree().create_timer(0.11).timeout
	_check(attacker._sprite.is_playing(), "animation resumes after the extended hitstop")
	_check(attacker._sprite.animation == "idle", "hitstop resume preserves the current animation")

	target.apply_hitstop(0.16)
	target.play_enemy_defeat()
	var defeated_frame: int = target._sprite.frame
	await get_tree().create_timer(0.22).timeout
	_check(target._defeated, "defeat marks the fighter before hitstop expires")
	_check(not target._sprite.is_playing(), "defeated fighter remains stopped after hitstop")
	_check(target._sprite.frame == defeated_frame, "hitstop completion does not advance the defeated fighter")

	await get_tree().create_timer(0.35).timeout
	_check(_fx_layer.get_child_count() == 0, "temporary impact effects clean themselves up")


func _create_fighter(
	unit_id: String,
	manifest: Dictionary,
	position_value: Vector2,
	show_plate: bool,
	is_boss: bool
) -> Variant:
	var fighter: Control = BattleFighterScript.new()
	fighter.name = unit_id.capitalize()
	fighter.position = position_value
	fighter.size = Vector2(300.0, 390.0)
	fighter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fighter_layer.add_child(fighter)
	fighter.call("setup", {
		"uid": unit_id,
		"kind": "enemy" if show_plate else "ally",
		"name": "骨骑士" if show_plate else "康",
		"level": 9,
		"character_id": "kong" if not show_plate else "",
		"enemy_id": "bone-knight" if show_plate else "",
		"boss": is_boss,
		"color": "#d99a35",
		"manifest": manifest,
		"show_plate": show_plate,
	})
	return fighter


func _play_attack(fighter: Variant) -> void:
	fighter.call("play_attack", 1.0)


func _capture_feedback_if_requested() -> void:
	var capture_dir := OS.get_environment("FEEDBACK_CAPTURE_DIR")
	if capture_dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(capture_dir))
	var image := get_viewport().get_texture().get_image()
	var output_path := capture_dir.path_join("battle-feedback-impact.png")
	var error := image.save_png(output_path)
	_check(error == OK, "impact screenshot saved to " + output_path)
	if error == OK:
		print("BATTLE_FEEDBACK_CAPTURE=" + output_path)


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)
	else:
		print("BATTLE_FEEDBACK_CHECK=" + description)
