extends CanvasLayer

const STRIPS := 10
const DURATION := 0.18
var coverage := 0.0:
	set(value):
		coverage = clampf(value, 0.0, 1.0)
		_layout()
var _strips: Array[ColorRect] = []
var _tween: Tween


func _ready() -> void:
	layer = 45
	for index in STRIPS:
		var rect := ColorRect.new()
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.color = Color(0.018, 0.012, 0.027)
		add_child(rect)
		_strips.append(rect)
	get_viewport().size_changed.connect(_layout)
	_layout()


func move_to(target: float) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, "coverage", target, DURATION)
	await _tween.finished


func _layout() -> void:
	if not is_inside_tree():
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var height := viewport_size.y / STRIPS
	for index in _strips.size():
		var rect := _strips[index]
		rect.position = Vector2(0, floorf(height * index))
		rect.size = Vector2(viewport_size.x, ceilf(height * coverage))
