extends RefCounted

const COMPACT_MAX_HEIGHT := 640.0
const COMPACT_MAX_WIDTH := 1000.0
const MIN_TOUCH_SIZE := 44.0
const MIN_BODY_FONT := 17
const MIN_TITLE_FONT := 18
const MIN_UI_SCALE := 1.0
const MAX_UI_SCALE := 2.4


static func window_size(context: Node) -> Vector2:
	var window := context.get_window()
	if window != null:
		var size := Vector2(window.size)
		if size.x > 1.0 and size.y > 1.0:
			return size
	var display_size := Vector2(DisplayServer.window_get_size())
	if display_size.x > 1.0 and display_size.y > 1.0:
		return display_size
	var viewport := context.get_viewport()
	if viewport != null:
		return viewport.get_visible_rect().size
	return Vector2(1280.0, 720.0)


static func viewport_size(context: Node) -> Vector2:
	var viewport := context.get_viewport()
	if viewport == null:
		return Vector2(1280.0, 720.0)
	return viewport.get_visible_rect().size


static func window_to_viewport_scale(context: Node) -> float:
	var physical := window_size(context)
	var logical := viewport_size(context)
	if physical.x <= 1.0 or physical.y <= 1.0 or logical.x <= 1.0 or logical.y <= 1.0:
		return 1.0
	return minf(physical.x / logical.x, physical.y / logical.y)


static func is_compact(context: Node) -> bool:
	var physical := window_size(context)
	return physical.x < COMPACT_MAX_WIDTH or physical.y < COMPACT_MAX_HEIGHT


static func design_scale(context: Node) -> float:
	var stretch := window_to_viewport_scale(context)
	if stretch <= 0.001:
		return MIN_UI_SCALE
	return clampf(1.0 / stretch, MIN_UI_SCALE, MAX_UI_SCALE)


static func design_size(context: Node) -> Vector2:
	var logical := viewport_size(context)
	return logical / design_scale(context)


static func apply_design_canvas(canvas: Control, context: Node) -> void:
	var scale_value := design_scale(context)
	canvas.scale = Vector2(scale_value, scale_value)
	canvas.size = viewport_size(context) / scale_value
	canvas.pivot_offset = Vector2.ZERO


static func touch_size(compact: bool, compact_size: float = MIN_TOUCH_SIZE, desktop_size: float = MIN_TOUCH_SIZE) -> float:
	return maxf(MIN_TOUCH_SIZE, compact_size if compact else desktop_size)
