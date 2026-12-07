extends PanelContainer

var _fill := Color(12 / 255.0, 10 / 255.0, 16 / 255.0, 0.84)
var _radius := 16
var _padding := 10.0
var _shadow := true


func configure(fill: Color, _border: Color, radius: int = 16, padding: float = 10.0, shadow: bool = true, _inner_border: Color = Color.TRANSPARENT) -> void:
	_fill = fill
	_radius = clampi(radius, 12, 18)
	_padding = padding
	_shadow = shadow
	var style := StyleBoxFlat.new()
	style.bg_color = _fill
	style.set_border_width_all(0)
	if fill.a > 0.01:
		style.border_width_top = 1
		style.border_color = Color(1, 1, 1, 0.065)
		style.border_blend = true
	style.set_corner_radius_all(_radius)
	style.corner_detail = 8
	style.content_margin_left = _padding
	style.content_margin_right = _padding
	style.content_margin_top = _padding
	style.content_margin_bottom = _padding
	if _shadow:
		style.shadow_color = Color(0, 0, 0, 0.38)
		style.shadow_size = maxi(8, _radius + 2)
		style.shadow_offset = Vector2(0.0, 5.0)
		style.anti_aliasing = true
	add_theme_stylebox_override("panel", style)
	queue_redraw()
