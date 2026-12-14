extends Node2D

const RENDERER := preload("res://scripts/exploration/room_renderer.gd")
const SHUTTER := preload("res://scripts/exploration/door_shutter.gd")

var _animated_props: Array[Dictionary] = []
var _failed := false


func _ready() -> void:
	var renderer := RENDERER.new(self)
	for art in [17, 18, 19, 20]:
		var anchor := Node2D.new()
		add_child(anchor)
		renderer._add_fairy(anchor, art, 0.0)
		var fairy := anchor.get_node_or_null("Fairy%d" % art) as Sprite2D
		_check(fairy != null and fairy.texture != null, "missing fairy %d" % art)
		if fairy == null or fairy.texture == null:
			continue
		_check(fairy.modulate == Color.WHITE and fairy.scale.x >= 2.7, "dark or undersized fairy %d" % art)
		var frames: Array = _animated_props.back().get("anim_frames", [])
		_check(frames.size() == 2 and frames[0] != frames[1], "missing wing cycle %d" % art)
		var image := fairy.texture.get_image()
		# The same wing on the two flapping frames must retain its role color.
		for point in [Vector2i(2, 70), Vector2i(21, 68)]:
			var wing := image.get_pixelv(point)
			_check(wing.a > 0.98 and wing.v >= 0.8, "unlit wing %d" % art)
			match art:
				17: _check(wing.b > wing.g and wing.g > wing.r, "blue guide")
				18: _check(wing.g > wing.r and wing.g > wing.b, "green healer")
				19: _check(wing.r > wing.g and wing.g > wing.b, "orange merchant")
				20: _check(wing.r > wing.b and wing.b > wing.g, "red quest fairy")

	var shutter := SHUTTER.new()
	add_child(shutter)
	var viewport_size := get_viewport_rect().size
	for revealing in [false, true]:
		shutter._revealing = revealing
		for amount in [0.0, 0.5, 1.0]:
			shutter.coverage = amount
			var previous_right := 0.0
			for i in shutter._strips.size():
				var strip: ColorRect = shutter._strips[i]
				var right := ceilf(viewport_size.x * (i + 1) / shutter.STRIPS)
				_check(strip.position.y == 0 and strip.size.y == ceilf(viewport_size.y), "slat not full height")
				if revealing:
					_check(strip.position.x + strip.size.x == right, "reveal must uncover from left")
				else:
					_check(strip.position.x == previous_right, "cover must start on left")
				if amount == 0.5:
					_check(strip.size.x > 0 and strip.size.x < right - previous_right, "no visible stripes")
				else:
					_check(strip.size.x == (right - previous_right) * amount, "seam at shutter endpoint")
				previous_right = right
			if amount == 0.5:
				var first := shutter._strips.front() as ColorRect
				var last := shutter._strips.back() as ColorRect
				_check(first.size.x < last.size.x if revealing else first.size.x > last.size.x, "wave must sweep left to right")
	if not _failed:
		print("FAIRY_SHUTTER_SMOKE_OK")
	get_tree().quit(1 if _failed else 0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
