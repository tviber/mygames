extends CanvasLayer

const STRIPS := 20
const DURATION := 0.22
var coverage := 0.0:
	set(value):
		coverage = clampf(value, 0.0, 1.0)
		_layout()
var _strips: Array[ColorRect] = []
var _tween: Tween
var _revealing := false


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
	_revealing = target < coverage
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, "coverage", target, DURATION)
	await _tween.finished


func _layout() -> void:
	if not is_inside_tree():
		return
	var viewport_size := get_viewport().get_visible_rect().size
	# Each blade grows from its left edge. On reveal, uncover the same
	# edges first rather than playing the closing animation in reverse.
	var progress := 1.0 - coverage if _revealing else coverage
	for index in _strips.size():
		var rect := _strips[index]
		var left := ceilf(viewport_size.x * index / STRIPS)
		var right := ceilf(viewport_size.x * (index + 1) / STRIPS)
		var phase := clampf(1.5 * progress - 0.5 * index / (STRIPS - 1), 0.0, 1.0)
		var edge := roundf(lerpf(left, right, phase))
		rect.position = Vector2(edge if _revealing else left, 0.0)
		rect.size = Vector2(right - edge if _revealing else edge - left, ceilf(viewport_size.y))
