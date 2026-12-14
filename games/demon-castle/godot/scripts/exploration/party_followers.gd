extends Node2D

var _followers: Array[Sprite2D] = []
var _trail: Array[Dictionary] = []
var _move: Tween
var _ids: Array[String] = []


func sync(host: Node2D, reset_trail: bool = false) -> void:
	var other_ids: Array[String] = []
	for raw_id in GameState.active_party:
		var id := str(raw_id)
		if id != host._leader_id and GameState.party.has(id):
			other_ids.append(id)
	if other_ids == _ids and not reset_trail:
		return
	_ids = other_ids
	reset()
	for id in _ids:
		var entry: Dictionary = host._walk_entry_for_character(id)
		var path := str(entry.get("path", ""))
		var sprite := Sprite2D.new()
		if ResourceLoader.exists(path):
			sprite.texture = load(path)
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.hframes = maxi(int(entry.get("columns", 3)), 1)
		sprite.vframes = maxi(int(entry.get("rows", 4)), 1)
		sprite.offset.y = (float(host.tile_size) - float(entry.get("frame_height", host.tile_size))) * 0.5
		sprite.set_meta("rows", entry.get("row_order", ["up", "left", "down", "right"]))
		sprite.visible = false
		sprite.modulate.a = 0.87
		add_child(sprite)
		_followers.append(sprite)


func reset() -> void:
	if _move != null and _move.is_valid():
		_move.kill()
	_trail.clear()
	_followers.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()


func step_from(position_before: Vector2, direction_before: String, duration: float) -> void:
	if _followers.is_empty():
		return
	_trail.push_front({"position": position_before, "direction": direction_before})
	if _trail.size() > _followers.size():
		_trail.pop_back()
	if _move != null and _move.is_valid():
		_move.kill()
	_move = null
	for i in _trail.size():
		var sprite := _followers[i]
		var target: Vector2 = _trail[i]["position"]
		var rows: Array = sprite.get_meta("rows", [])
		var row := clampi(rows.find(_trail[i]["direction"]), 0, sprite.vframes - 1)
		sprite.frame = row * sprite.hframes + mini(1, sprite.hframes - 1)
		if sprite.visible:
			if _move == null:
				_move = create_tween().set_parallel()
			_move.tween_property(sprite, "position", target, duration)
		else:
			sprite.position = target
			sprite.visible = true


func set_movement_paused(paused: bool) -> void:
	if _move != null and _move.is_valid():
		if paused:
			_move.pause()
		else:
			_move.play()
