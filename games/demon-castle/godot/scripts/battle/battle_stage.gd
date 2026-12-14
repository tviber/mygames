extends Control

const SKY_TOP := Color("#17131f")
const SKY_MID := Color("#2a1e2b")
const HORIZON := Color("#4b2d32")
const MEADOW := Color("#202722")
const MEADOW_DARK := Color("#131916")
const HONEY := Color("#8c6b45")
const IVORY := Color("#f1e7d5")

var area_id := "gate"
var stage_texture: Texture2D = null
var _stage_path := ""
var _time := 0.0
var _is_original_map := false


func setup(area: String, background_path: String = "") -> void:
	area_id = area
	if area_id.is_empty():
		area_id = "gate"
	if not background_path.is_empty() and ResourceLoader.exists(background_path):
		var loaded: Resource = load(background_path)
		if loaded is Texture2D:
			stage_texture = loaded as Texture2D
			_stage_path = background_path
			_is_original_map = background_path.get_file().begins_with("battle-")
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var view_size: Vector2 = size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return

	if _is_original_map and stage_texture != null:
		var native := stage_texture.get_size()
		var cover_scale := maxf(view_size.x / native.x, view_size.y / native.y)
		var cover := native * cover_scale
		draw_texture_rect(stage_texture, Rect2((view_size - cover) * 0.5, cover), false)
		return

	var accent := _area_accent()
	var bands := 28
	for index in range(bands):
		var t := float(index) / float(bands - 1)
		var color: Color
		if t < 0.62:
			color = SKY_TOP.lerp(SKY_MID, t / 0.62)
		else:
			color = SKY_MID.lerp(HORIZON, (t - 0.62) / 0.38)
		var band_height := ceilf(view_size.y / float(bands)) + 1.0
		draw_rect(Rect2(0.0, t * view_size.y, view_size.x, band_height), color)

	draw_circle(Vector2(view_size.x * 0.77, view_size.y * 0.2), minf(view_size.x, view_size.y) * 0.085, Color(1.0, 0.88, 0.48, 0.28))
	draw_circle(Vector2(view_size.x * 0.77, view_size.y * 0.2), minf(view_size.x, view_size.y) * 0.052, Color(1.0, 0.94, 0.67, 0.82))

	_draw_cloud(Vector2(fmod(_time * 6.0, view_size.x + 220.0) - 110.0, view_size.y * 0.2), view_size.x * 0.065)
	_draw_cloud(Vector2(fmod(_time * 3.0 + view_size.x * 0.5, view_size.x + 260.0) - 130.0, view_size.y * 0.34), view_size.x * 0.052)

	var hill_y := view_size.y * 0.61
	var back_hill := PackedVector2Array([
		Vector2(0.0, hill_y),
		Vector2(view_size.x * 0.16, hill_y - view_size.y * 0.08),
		Vector2(view_size.x * 0.34, hill_y - view_size.y * 0.02),
		Vector2(view_size.x * 0.54, hill_y - view_size.y * 0.11),
		Vector2(view_size.x * 0.73, hill_y - view_size.y * 0.03),
		Vector2(view_size.x, hill_y - view_size.y * 0.09),
		Vector2(view_size.x, view_size.y),
		Vector2(0.0, view_size.y),
	])
	draw_colored_polygon(back_hill, Color("#2d352c"))

	var front_hill := PackedVector2Array([
		Vector2(0.0, hill_y + view_size.y * 0.08),
		Vector2(view_size.x * 0.2, hill_y + view_size.y * 0.04),
		Vector2(view_size.x * 0.42, hill_y + view_size.y * 0.1),
		Vector2(view_size.x * 0.67, hill_y + view_size.y * 0.025),
		Vector2(view_size.x, hill_y + view_size.y * 0.07),
		Vector2(view_size.x, view_size.y),
		Vector2(0.0, view_size.y),
	])
	draw_colored_polygon(front_hill, MEADOW)
	draw_rect(Rect2(0.0, view_size.y * 0.84, view_size.x, view_size.y * 0.16), MEADOW_DARK)

	if stage_texture != null:
		draw_texture_rect(stage_texture, Rect2(Vector2.ZERO, view_size), false, Color(1.0, 1.0, 1.0, 0.34))

	var arena_center := Vector2(view_size.x * 0.55, view_size.y * 0.77)
	var arena_radius := Vector2(view_size.x * 0.35, view_size.y * 0.15)
	draw_colored_polygon(_ellipse_points(arena_center, arena_radius.x * 1.1, arena_radius.y * 1.15), Color(1.0, 0.97, 0.82, 0.34))
	draw_colored_polygon(_ellipse_points(arena_center, arena_radius.x, arena_radius.y), Color("#2a332b"))
	draw_polyline(_closed(_ellipse_points(arena_center, arena_radius.x, arena_radius.y)), Color(1.0, 0.92, 0.66, 0.95), maxf(2.0, view_size.y * 0.005), true)
	draw_polyline(_closed(_ellipse_points(arena_center, arena_radius.x * 0.88, arena_radius.y * 0.82)), Color(accent, 0.38), maxf(1.0, view_size.y * 0.003), true)

	_draw_scenery(accent, view_size)

	if area_id == "throne" or area_id == "clocktower":
		draw_circle(Vector2(view_size.x * 0.89, view_size.y * 0.12), view_size.y * 0.12, Color(accent, 0.09))
		draw_arc(Vector2(view_size.x * 0.89, view_size.y * 0.12), view_size.y * 0.09, 0.0, TAU, 48, Color(accent, 0.24), 2.0, true)


func _draw_cloud(center: Vector2, radius: float) -> void:
	var cloud := Color(1.0, 1.0, 1.0, 0.5)
	draw_circle(center + Vector2(-radius * 0.7, radius * 0.05), radius * 0.55, cloud)
	draw_circle(center, radius * 0.8, cloud)
	draw_circle(center + Vector2(radius * 0.8, radius * 0.12), radius * 0.52, cloud)
	draw_colored_polygon(_ellipse_points(center + Vector2(0.0, radius * 0.26), radius * 1.5, radius * 0.3), cloud)


func _draw_scenery(accent: Color, view_size: Vector2) -> void:
	var horizon_y := view_size.y * 0.65
	var columns := 5
	for index in range(columns):
		var x := view_size.x * (0.08 + float(index) * 0.21)
		var height := view_size.y * (0.08 + float((index * 7) % 4) * 0.012)
		draw_line(Vector2(x, horizon_y), Vector2(x, horizon_y - height), Color(1.0, 0.96, 0.8, 0.4), 2.0, true)
		draw_circle(Vector2(x, horizon_y - height), maxf(2.0, view_size.y * 0.006), Color(accent, 0.34))

	var petals := 18
	for index in range(petals):
		var px := fmod(float(index) * 97.0 + 31.0, view_size.x)
		var py := view_size.y * (0.69 + fmod(float(index) * 0.047, 0.2))
		var petal_color := Color(1.0, 0.75, 0.78, 0.46)
		if index % 3 == 0:
			petal_color = Color(1.0, 0.94, 0.68, 0.52)
		draw_circle(Vector2(px, py + sin(_time * 0.7 + float(index)) * 2.0), maxf(1.5, view_size.y * 0.0035), petal_color)

	draw_line(Vector2(0.0, view_size.y * 0.838), Vector2(view_size.x, view_size.y * 0.838), Color(HONEY, 0.22), 1.0, true)


func _area_accent() -> Color:
	match area_id:
		"catacomb":
			return Color("#58abc4")
		"clocktower":
			return Color("#dc8d46")
		"gallery":
			return Color("#c982b7")
		"library":
			return Color("#af914e")
		"throne":
			return Color("#dd6576")
		_:
			return Color("#6ab5df")


func _ellipse_points(center: Vector2, radius_x: float, radius_y: float, segments: int = 32) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in range(segments):
		var angle := TAU * float(index) / float(segments)
		points.append(center + Vector2(cos(angle) * radius_x, sin(angle) * radius_y))
	return points


func _closed(points: PackedVector2Array) -> PackedVector2Array:
	var result := points.duplicate()
	if not result.is_empty():
		result.append(result[0])
	return result
