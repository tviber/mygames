extends RefCounted

var _host: Control
var _stage: Control
var _fx_layer: Control
var _flash_overlay: ColorRect
var _shake_tween: Tween = null
var _skill_texture_cache: Dictionary = {}

const SKILL_EFFECT_FRAMES := {
	"slash": [
		"res://assets/effects/slash/slash-0.png",
		"res://assets/effects/slash/slash-1.png",
		"res://assets/effects/slash/slash-2.png",
	],
	"dark": [
		"res://assets/effects/dark/dark-0.png",
		"res://assets/effects/dark/dark-1.png",
		"res://assets/effects/dark/dark-2.png",
	],
	"ice": [
		"res://assets/effects/ice/ice-0.png",
		"res://assets/effects/ice/ice-1.png",
		"res://assets/effects/ice/ice-2.png",
		"res://assets/effects/ice/ice-3.png",
	],
	"star": [
		"res://assets/effects/star/star-0.png",
		"res://assets/effects/star/star-1.png",
		"res://assets/effects/star/star-2.png",
	],
	"holy": [
		"res://assets/effects/holy/holy-0.png",
		"res://assets/effects/holy/holy-1.png",
		"res://assets/effects/holy/holy-2.png",
		"res://assets/effects/holy/holy-3.png",
	],
	"axe": [
		"res://assets/effects/axe/axe-0.png",
		"res://assets/effects/axe/axe-1.png",
		"res://assets/effects/axe/axe-2.png",
		"res://assets/effects/axe/axe-3.png",
	],
	"thrust": [
		"res://assets/effects/thrust/thrust-0.png",
		"res://assets/effects/thrust/thrust-1.png",
		"res://assets/effects/thrust/thrust-2.png",
		"res://assets/effects/thrust/thrust-3.png",
	],
}

const SKILL_EFFECT_SCALE := {
	"slash": 0.62,
	"dark": 0.72,
	"ice": 0.70,
	"star": 0.60,
	"holy": 0.62,
	"axe": 0.68,
	"thrust": 0.68,
}


func bind(host: Control, stage: Control, fx_layer: Control, flash_overlay: ColorRect) -> void:
	_host = host
	_stage = stage
	_fx_layer = fx_layer
	_flash_overlay = flash_overlay


func lunge_view(view: Control, target_view: Variant, pacing: float) -> void:
	if view == null or _host == null:
		return
	var direction := 1.0
	if target_view is Control:
		var target_control := target_view as Control
		direction = signf(target_control.global_position.x - view.global_position.x)
		if is_zero_approx(direction):
			direction = 1.0
	var tween: Tween = _host.create_tween()
	tween.tween_property(view, "body_offset", Vector2(direction * 42.0, -8.0), 0.11 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func return_view(view: Control, pacing: float) -> void:
	if view == null or _host == null:
		return
	var tween: Tween = _host.create_tween()
	tween.tween_property(view, "body_offset", Vector2.ZERO, 0.16 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


func spawn_sword_slash(
	attacker_view: Control,
	target_view: Control,
	color: Color,
	critical: bool,
	pacing: float
) -> void:
	if attacker_view == null or target_view == null or _fx_layer == null or _host == null:
		return
	var attacker_center := _impact_position(attacker_view)
	var target_center := _impact_position(target_view)
	var effect_scale := _effect_scale(target_view)
	var attack_direction := (target_center - attacker_center).normalized()
	if attack_direction.is_zero_approx():
		attack_direction = Vector2.RIGHT
	var slash_center := target_center - attack_direction * 8.0 * effect_scale
	var slash := Node2D.new()
	slash.position = slash_center - _fx_layer.global_position
	slash.rotation = attack_direction.angle()
	slash.scale = Vector2(0.36, 0.36) * effect_scale
	slash.modulate = Color(1.0, 1.0, 1.0, 0.0)
	slash.z_index = 24
	_fx_layer.add_child(slash)
	var arc_points := PackedVector2Array([
		Vector2(-35.0, 27.0),
		Vector2(-25.0, 15.0),
		Vector2(-12.0, 2.0),
		Vector2(3.0, -11.0),
		Vector2(19.0, -23.0),
		Vector2(34.0, -31.0),
	])
	var outer_arc := _create_slash_line(arc_points, 10.0 if critical else 8.0, Color(color.r, color.g, color.b, 0.5))
	var bright_arc := _create_slash_line(arc_points, 4.2 if critical else 3.0, Color(1.0, 0.97, 0.86, 1.0))
	slash.add_child(outer_arc)
	slash.add_child(bright_arc)
	if critical:
		var gleam_points := PackedVector2Array([
			Vector2(-22.0, 22.0),
			Vector2(-2.0, 3.0),
			Vector2(24.0, -20.0),
		])
		slash.add_child(_create_slash_line(gleam_points, 2.6, Color.WHITE))
	var tween: Tween = _host.create_tween()
	tween.set_parallel(true)
	tween.tween_property(slash, "scale", Vector2.ONE * effect_scale, 0.075 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(slash, "modulate", Color.WHITE, 0.025 * pacing)
	tween.tween_property(slash, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.095 * pacing).set_delay(0.045 * pacing)
	_schedule_fx_cleanup(slash, 0.18 * pacing)


func spawn_impact_particles(
	view: Control,
	color: Color,
	critical: bool,
	strength: float,
	pacing: float
) -> void:
	if view == null or _fx_layer == null or _host == null:
		return
	var center := _impact_position(view) - _fx_layer.global_position
	var effect_scale := _effect_scale(view)
	var burst := Node2D.new()
	burst.position = center
	burst.scale = Vector2.ONE * effect_scale
	burst.z_index = 23
	_fx_layer.add_child(burst)
	var particle_count := 8 if critical else 6
	var travel_distance := 38.0 * maxf(strength, 0.35)
	for index in range(particle_count):
		var angle := TAU * float(index) / float(particle_count) + randf_range(-0.2, 0.2)
		var direction := Vector2.RIGHT.rotated(angle)
		var shard := Polygon2D.new()
		shard.polygon = PackedVector2Array([
			Vector2(-3.5, -2.5),
			Vector2(10.0 if critical else 7.5, 0.0),
			Vector2(-3.5, 2.5),
		])
		shard.color = color.lightened(0.45 if index % 3 == 0 else 0.12)
		shard.position = direction * randf_range(2.0, 7.0)
		shard.rotation = angle
		shard.scale = Vector2(0.55, 0.55)
		burst.add_child(shard)
		var tween: Tween = _host.create_tween()
		tween.set_parallel(true)
		tween.tween_property(shard, "position", direction * randf_range(travel_distance * 0.72, travel_distance), 0.2 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(shard, "rotation", angle + randf_range(-1.1, 1.1), 0.2 * pacing)
		tween.tween_property(shard, "scale", Vector2.ZERO, 0.14 * pacing).set_delay(0.03 * pacing)
		tween.tween_property(shard, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.13 * pacing).set_delay(0.04 * pacing)
	_schedule_fx_cleanup(burst, 0.24 * pacing)


func spawn_critical_blood(view: Control, pacing: float) -> void:
	if view == null or _fx_layer == null or _host == null:
		return
	var center := _impact_position(view) - _fx_layer.global_position
	var effect_scale := _effect_scale(view)
	var blood := Node2D.new()
	blood.position = center
	blood.scale = Vector2.ONE * effect_scale
	blood.z_index = 27
	_fx_layer.add_child(blood)

	var dark_red := Color(0.42, 0.01, 0.04, 0.94)
	var bright_red := Color(0.92, 0.08, 0.12, 0.96)
	var splat_points := _star_points(34.0, 12.0, 11)
	for index in range(splat_points.size()):
		splat_points[index] *= randf_range(0.68, 1.24)
	var splat := Polygon2D.new()
	splat.polygon = splat_points
	splat.color = dark_red
	splat.scale = Vector2(0.16, 0.16)
	blood.add_child(splat)
	var splat_tween: Tween = _host.create_tween()
	splat_tween.set_parallel(true)
	splat_tween.tween_property(splat, "scale", Vector2(1.12, 1.12), 0.10 * pacing).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	splat_tween.tween_property(splat, "modulate:a", 0.0, 0.42 * pacing).set_delay(0.20 * pacing)

	for index in range(2):
		var ring := Line2D.new()
		ring.points = _ring_points(88.0 if index == 0 else 62.0, 40)
		ring.width = 5.0 if index == 0 else 2.2
		ring.default_color = Color(1.0, 1.0, 1.0, 0.96 if index == 0 else 0.72)
		ring.scale = Vector2(0.12, 0.12)
		blood.add_child(ring)
		var ring_tween: Tween = _host.create_tween()
		ring_tween.tween_property(ring, "scale", Vector2.ONE, 0.24 * pacing).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		ring_tween.tween_property(ring, "modulate:a", 0.0, 0.16 * pacing).set_delay(0.08 * pacing)

	for index in range(22):
		var angle := randf_range(-PI * 0.96, -PI * 0.04)
		var direction := Vector2.RIGHT.rotated(angle)
		var distance := randf_range(52.0, 118.0)
		var drop := Polygon2D.new()
		drop.polygon = PackedVector2Array([
			Vector2(0.0, -7.0),
			Vector2(3.8, 1.4),
			Vector2(0.0, 5.2),
			Vector2(-3.8, 1.4),
		])
		drop.color = bright_red if index % 4 == 0 else dark_red.lightened(randf_range(0.0, 0.24))
		drop.position = direction * randf_range(3.0, 11.0)
		drop.rotation = angle + PI * 0.5
		drop.scale = Vector2(randf_range(0.7, 1.5), randf_range(0.7, 1.5))
		blood.add_child(drop)
		var drop_tween: Tween = _host.create_tween()
		drop_tween.tween_property(drop, "position", direction * distance, 0.13 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		drop_tween.tween_property(drop, "position", direction * distance + Vector2(0.0, 38.0), 0.30 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		drop_tween.parallel().tween_property(drop, "modulate:a", 0.0, 0.20 * pacing).set_delay(0.21 * pacing)

	for index in range(5):
		var angle := randf_range(-PI * 0.88, -PI * 0.12)
		var direction := Vector2.RIGHT.rotated(angle)
		var spray := _create_slash_line(
			PackedVector2Array([direction * 8.0, direction * randf_range(64.0, 104.0)]),
			randf_range(1.8, 3.6),
			Color(0.86, 0.05, 0.10, 0.82)
		)
		blood.add_child(spray)
		var spray_tween: Tween = _host.create_tween()
		spray_tween.tween_property(spray, "modulate:a", 0.0, 0.20 * pacing).set_delay(0.07 * pacing)

	_schedule_fx_cleanup(blood, 0.66 * pacing)


func spawn_impact_streak(view: Control, color: Color, critical: bool, pacing: float) -> void:
	if view == null or _fx_layer == null or _host == null:
		return
	var streak := Node2D.new()
	streak.position = _impact_position(view) - _fx_layer.global_position
	streak.scale = Vector2.ONE * _effect_scale(view)
	streak.rotation = -0.24
	streak.z_index = 25
	_fx_layer.add_child(streak)
	var length := 54.0 if critical else 42.0
	var width := 6.0 if critical else 4.0
	var horizontal := PackedVector2Array([Vector2(-length, 0.0), Vector2(length, 0.0)])
	var vertical := PackedVector2Array([Vector2(0.0, -length * 0.45), Vector2(0.0, length * 0.45)])
	streak.add_child(_create_slash_line(horizontal, width * 2.4, Color(color, 0.42)))
	streak.add_child(_create_slash_line(horizontal, width, Color(1.0, 0.98, 0.91, 1.0)))
	streak.add_child(_create_slash_line(vertical, width * 0.65, Color(1.0, 0.98, 0.91, 0.9)))
	var tween: Tween = _host.create_tween()
	tween.set_parallel(true)
	tween.tween_property(streak, "scale", streak.scale * Vector2(1.45, 0.15), 0.085 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(streak, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.065 * pacing).set_delay(0.015 * pacing)
	_schedule_fx_cleanup(streak, 0.12 * pacing)


func spawn_damage_number(
	view: Control,
	amount: int,
	color: Color,
	prefix: String,
	critical: bool,
	font_size: int,
	pacing: float
) -> void:
	if view == null or _fx_layer == null or _host == null:
		return
	var center := _impact_position(view) - _fx_layer.global_position
	var label := Label.new()
	label.text = prefix + str(amount)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(1.0, 0.99, 0.93, 0.96))
	label.add_theme_constant_override("outline_size", 5 if critical else 3)
	label.size = Vector2(150.0, 44.0)
	label.position = center - Vector2(75.0, 26.0)
	label.scale = Vector2(0.75, 0.75)
	label.pivot_offset = label.size * 0.5
	label.z_index = 30
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(label)
	var tween: Tween = _host.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position", label.position + Vector2(randf_range(-8.0, 8.0), -52.0), 0.72 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "scale", Vector2(1.12, 1.12), 0.14 * pacing).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.35 * pacing).set_delay(0.35 * pacing)
	_host.get_tree().create_timer(0.86 * pacing).timeout.connect(label.queue_free)


func spawn_hit_fx(
	view: Control,
	color: Color,
	critical: bool,
	outer_radius: float,
	inner_radius: float,
	ring_radius: float,
	ring_width: float,
	pacing: float
) -> void:
	if view == null or _fx_layer == null or _host == null:
		return
	var center := _impact_position(view) - _fx_layer.global_position
	var star := Polygon2D.new()
	star.polygon = _star_points(outer_radius, inner_radius, 8)
	star.color = color
	star.position = center
	star.scale = Vector2(0.35, 0.35)
	star.z_index = 20
	_fx_layer.add_child(star)
	var ring := Line2D.new()
	ring.points = _ring_points(ring_radius, 28)
	ring.width = ring_width
	ring.default_color = Color(1.0, 0.98, 0.83, 0.9)
	ring.position = center
	ring.scale = Vector2(0.35, 0.35)
	ring.z_index = 19
	_fx_layer.add_child(ring)
	var star_tween: Tween = _host.create_tween()
	star_tween.set_parallel(true)
	star_tween.tween_property(star, "scale", Vector2(1.35 if critical else 1.1, 1.35 if critical else 1.1), 0.16 * pacing).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	star_tween.tween_property(star, "rotation", randf_range(-0.9, 0.9), 0.22 * pacing)
	star_tween.tween_property(star, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.18 * pacing).set_delay(0.12 * pacing)
	var ring_tween: Tween = _host.create_tween()
	ring_tween.set_parallel(true)
	ring_tween.tween_property(ring, "scale", Vector2(1.5, 1.5), 0.22 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	ring_tween.tween_property(ring, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.2 * pacing)
	_host.get_tree().create_timer(0.4 * pacing).timeout.connect(star.queue_free)
	_host.get_tree().create_timer(0.4 * pacing).timeout.connect(ring.queue_free)


func spawn_cast_aura(view: Variant, color: Color, ring_radius: float, ring_width: float, pacing: float) -> void:
	if not (view is Control) or _fx_layer == null or _host == null:
		return
	var view_control := view as Control
	var center := _impact_position(view_control) - _fx_layer.global_position
	var ring := Line2D.new()
	ring.points = _ring_points(ring_radius, 32)
	ring.width = ring_width
	ring.default_color = Color(color.r, color.g, color.b, 0.85)
	ring.position = center
	ring.scale = Vector2(0.55, 0.55)
	ring.z_index = 18
	_fx_layer.add_child(ring)
	var tween: Tween = _host.create_tween()
	tween.set_parallel(true)
	tween.tween_property(ring, "scale", Vector2(1.55, 1.55), 0.48 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(ring, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.48 * pacing)
	_host.get_tree().create_timer(0.55 * pacing).timeout.connect(ring.queue_free)


func spawn_skill_effect(kind: String, target_view: Variant, color: Color, pacing: float) -> void:
	if _fx_layer == null or _host == null:
		return
	var frame_paths: Array = SKILL_EFFECT_FRAMES.get(kind, [])
	if frame_paths.is_empty():
		return
	var textures: Array[Texture2D] = []
	for path_value in frame_paths:
		var path := str(path_value)
		if not _skill_texture_cache.has(path):
			_skill_texture_cache[path] = load(path) if ResourceLoader.exists(path) else null
		var texture: Variant = _skill_texture_cache.get(path)
		if texture is Texture2D:
			textures.append(texture)
	if textures.is_empty():
		return

	var center := Vector2.ZERO
	var effect_scale := 1.0
	if target_view is Control:
		var target_control := target_view as Control
		center = _impact_position(target_control) - _fx_layer.global_position
		effect_scale = _effect_scale(target_control)
	elif _stage != null:
		center = _stage.size * 0.5

	var sprite := Sprite2D.new()
	sprite.texture = textures[0]
	sprite.centered = true
	sprite.position = center
	sprite.rotation = -0.32 if kind == "slash" else 0.0
	var final_scale := float(SKILL_EFFECT_SCALE.get(kind, 0.75)) * effect_scale
	sprite.scale = Vector2(final_scale * 0.62, final_scale * 0.62)
	sprite.modulate = Color(1.0, 1.0, 1.0, 0.0)
	sprite.z_index = 22
	_fx_layer.add_child(sprite)

	var frame_delay := 0.052 * pacing
	var tween: Tween = _host.create_tween()
	tween.tween_property(sprite, "modulate:a", 1.0, 0.035 * pacing)
	tween.parallel().tween_property(sprite, "scale", Vector2(final_scale, final_scale), 0.11 * pacing).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for index in range(1, textures.size()):
		tween.tween_callback(_set_skill_frame.bind(sprite, textures[index]))
		tween.tween_interval(frame_delay)
	tween.tween_property(sprite, "modulate:a", 0.0, 0.13 * pacing)
	tween.tween_callback(sprite.queue_free)


func flash_screen(color: Color, duration: float, pacing: float) -> void:
	if _flash_overlay == null or _host == null:
		return
	_flash_overlay.color = color
	var tween: Tween = _host.create_tween()
	tween.tween_property(_flash_overlay, "color", Color(color.r, color.g, color.b, 0.0), maxf(0.05, duration * pacing))


func shake_stage(strength: float, pacing: float) -> void:
	if _stage == null or _host == null:
		return
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_stage.position = Vector2.ZERO
	_shake_tween = _host.create_tween()
	for _index in range(4):
		var offset := Vector2(randf_range(-strength, strength), randf_range(-strength * 0.55, strength * 0.55))
		_shake_tween.tween_property(_stage, "position", offset, 0.035 * pacing)
	_shake_tween.tween_property(_stage, "position", Vector2.ZERO, 0.06 * pacing)


func _star_points(outer_radius: float, inner_radius: float, points: int) -> PackedVector2Array:
	var result := PackedVector2Array()
	for index in range(points * 2):
		var radius := outer_radius if index % 2 == 0 else inner_radius
		var angle := -PI * 0.5 + float(index) * PI / float(points)
		result.append(Vector2(cos(angle) * radius, sin(angle) * radius))
	return result


func _ring_points(radius: float, segments: int) -> PackedVector2Array:
	var result := PackedVector2Array()
	for index in range(segments + 1):
		var angle := TAU * float(index) / float(segments)
		result.append(Vector2(cos(angle) * radius, sin(angle) * radius))
	return result


func _create_slash_line(points: PackedVector2Array, width: float, color: Color) -> Line2D:
	var line := Line2D.new()
	line.points = points
	line.width = width
	line.default_color = color
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	return line


func _set_skill_frame(sprite: Sprite2D, texture: Texture2D) -> void:
	if is_instance_valid(sprite):
		sprite.texture = texture


func _schedule_fx_cleanup(effect: Node2D, duration: float) -> void:
	if _host == null:
		return
	_host.get_tree().create_timer(maxf(duration, 0.01)).timeout.connect(effect.queue_free)


func _impact_position(view: Control) -> Vector2:
	if view.has_method("get_impact_position"):
		return view.call("get_impact_position")
	return view.global_position + view.size * 0.5


func _effect_scale(view: Control) -> float:
	if view.has_method("get_effect_scale"):
		return float(view.call("get_effect_scale"))
	return 1.0
