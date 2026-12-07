extends PanelContainer

const INK := Color("#4a3529")

var _fill := Color("#fff9e9")
var _border := Color("#dca33a")
var _inner_border := Color("#f0ca77")
var _radius := 14
var _padding := 10.0
var _shadow := true


func configure(fill: Color, border: Color, radius: int = 14, padding: float = 10.0, shadow: bool = true, inner_border: Color = Color.TRANSPARENT) -> void:
	_fill = fill
	_border = border
	_radius = radius
	_padding = padding
	_shadow = shadow
	_inner_border = border.lightened(0.28) if inner_border.a <= 0.0 else inner_border
	var style := StyleBoxFlat.new()
	style.bg_color = _fill
	style.border_color = _border
	style.set_border_width_all(3)
	style.set_corner_radius_all(_radius)
	style.content_margin_left = _padding
	style.content_margin_right = _padding
	style.content_margin_top = _padding
	style.content_margin_bottom = _padding
	if _shadow:
		style.shadow_color = Color(0.28, 0.19, 0.12, 0.2)
		style.shadow_size = 8
		style.shadow_offset = Vector2(0.0, 4.0)
	add_theme_stylebox_override("panel", style)
	queue_redraw()


func _draw() -> void:
	if size.x < 14.0 or size.y < 14.0:
		return
	var inset := Rect2(Vector2(5.0, 5.0), size - Vector2(10.0, 10.0))
	var inner := StyleBoxFlat.new()
	inner.bg_color = Color(1.0, 1.0, 1.0, 0.04)
	inner.border_color = _inner_border
	inner.set_border_width_all(1)
	inner.set_corner_radius_all(maxi(2, _radius - 5))
	inner.content_margin_left = 1.0
	inner.content_margin_right = 1.0
	inner.content_margin_top = 1.0
	inner.content_margin_bottom = 1.0
	draw_style_box(inner, inset)

	draw_circle(Vector2(10.0, 10.0), 2.0, Color(_border, 0.8))
	draw_circle(Vector2(size.x - 10.0, 10.0), 2.0, Color(_border, 0.8))
