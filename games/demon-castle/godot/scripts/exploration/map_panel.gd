extends Control

signal closed

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const FLOOR_NAMES := {-4: "地下四层", -3: "地下三层", -2: "地下二层", -1: "地下一层", 0: "外围", 1: "一层", 2: "二层", 3: "三层", 4: "四层", 5: "五层", 6: "最终迷宫", 7: "时空之门"}
const AREA_FLOORS := {"gate": 1, "graveyard": 1, "castle": 1, "catacomb": 2, "clocktower": 3,
	"gallery": 4, "library": 5, "throne": 6}
const GRID_COLUMNS := 9
const GRID_ROWS := 8

var room_id := ""
var _floor := 1
var _positions: Dictionary = {}
var _selected := ""
var _floors: OptionButton
var _map: Control
var _legend: Label
var _pulse := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UIStyle.make_scrim(0.76))
	_layout_positions()
	_floor = int(_positions.get(room_id, {}).get("floor", 1))
	_selected = room_id
	var margin := MarginContainer.new()
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 14)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(margin)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(18, UIStyle.GLASS_ELEVATED, true))
	margin.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	panel.add_child(body)
	var heading := HBoxContainer.new()
	body.add_child(heading)
	var title := UIStyle.make_heading("恶魔城地图", 24, UIStyle.GOLD_BRIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_floors = OptionButton.new()
	_floors.custom_minimum_size = Vector2(132, 44)
	heading.add_child(_floors)
	var close := UIStyle.make_button("返回", Callable(self, "handle_back"), 16)
	close.custom_minimum_size = Vector2(82, 44)
	heading.add_child(close)
	var floors: Array = []
	for record: Dictionary in _positions.values():
		var level := int(record["floor"])
		if not floors.has(level):
			floors.append(level)
	floors.sort()
	for level: int in floors:
		var label := str(FLOOR_NAMES.get(level, "%d 层" % level))
		_floors.add_item(label, level)
		if level == _floor:
			_floors.select(_floors.item_count - 1)
	_floors.item_selected.connect(_select_floor)
	_map = Control.new()
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.custom_minimum_size = Vector2(0, 135)
	_map.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_map.draw.connect(_draw_map)
	_map.resized.connect(_map.queue_redraw)
	_map.gui_input.connect(_map_input)
	body.add_child(_map)
	_legend = UIStyle.make_body_label("", 15, UIStyle.TEXT_MUTED)
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_legend)
	_update_legend()


func handle_back() -> bool:
	closed.emit()
	return true


func _select_floor(index: int) -> void:
	_floor = _floors.get_item_id(index)
	_selected = room_id if int(_positions.get(room_id, {}).get("floor", -1)) == _floor else ""
	_update_legend()
	_map.queue_redraw()


func _update_legend() -> void:
	var here := DataDB.room_display_name(room_id)
	var selected := ""
	if not _selected.is_empty() and _selected != room_id:
		selected = "   ·   查看：%s" % DataDB.room_display_name(_selected)
	_legend.text = "红色：当前位置 %s   ·   金色：已探索   ·   灰色：未探索%s" % [here, selected]


func _layout_positions() -> void:
	var used: Dictionary = {}
	var room_ids := DataDB.rooms_walk.keys()
	room_ids.sort_custom(func(a, b): return _room_number(str(a)) < _room_number(str(b)))
	# The verified 26 original UI anchors keep their coordinates.
	for id: String in room_ids:
		var room := DataDB.room(id)
		var raw: Variant = room.get("world_map", {})
		if raw is Dictionary and raw.has("x") and raw.has("y"):
			var level := int(raw.get("floor", 1))
			var point := Vector2(float(raw["x"]), float(raw["y"])) / 100.0
			if not used.has(level):
				used[level] = []
			# Legacy anchor tables repeat a few coordinates on the same floor.
			# Give each of these rooms its own selectable marker.
			while used[level].has(point):
				point = Vector2(fmod(point.x + 0.065, 0.90) + 0.05, point.y)
			_positions[id] = {"floor": level, "point": point}
			used[level].append(point)
	# Lay the remaining physical maps out on a collision-free per-floor grid;
	# no synthetic or story-only scene is introduced as a map node.
	for id: String in room_ids:
		if _positions.has(id):
			continue
		var room := DataDB.room(id)
		var level := _infer_floor(room, id)
		if not used.has(level):
			used[level] = []
		var point := Vector2(0.5, 0.5)
		var best_spacing := -1.0
		for index in GRID_COLUMNS * GRID_ROWS:
			var col := index % GRID_COLUMNS
			var row := (index - col) / GRID_COLUMNS
			var candidate := Vector2(
				0.07 + 0.86 * float(col) / (GRID_COLUMNS - 1),
				0.08 + 0.84 * float(row) / (GRID_ROWS - 1))
			var clearance := 1.0
			for occupied: Vector2 in used[level]:
				clearance = minf(clearance, occupied.distance_to(candidate))
			if clearance > best_spacing:
				point = candidate
				best_spacing = clearance
		used[level].append(point)
		_positions[id] = {"floor": level, "point": point}


func _room_number(id: String) -> int:
	var origins: Array = DataDB.room(id).get("source_scenes", [])
	return int(origins[0]) if not origins.is_empty() else 9999


func _infer_floor(room: Dictionary, id: String) -> int:
	if room.has("display_floor"):
		return int(room["display_floor"])
	var name := DataDB.room_display_name(id)
	if "小屋" in name or "祈祷场" in name:
		return 0
	var area := str(room.get("area", ""))
	return int(AREA_FLOORS.get(area, 0))


func _point(id: String) -> Vector2:
	var record: Dictionary = _positions[id]
	return Vector2(13, 13) + Vector2(record["point"]) * (_map.size - Vector2(26, 26))


func _draw_map() -> void:
	_map.draw_rect(Rect2(Vector2.ZERO, _map.size), Color(0.055, 0.043, 0.075, 0.93))
	var drawn: Dictionary = {}
	for id: String in _positions:
		if _positions[id]["floor"] != _floor:
			continue
		for exit: Dictionary in DataDB.room(id).get("exits", []):
			var other := str(exit.get("room", ""))
			if not _positions.has(other) or _positions[other]["floor"] != _floor:
				continue
			var edge := [id, other]
			edge.sort()
			var key := "|".join(edge)
			if drawn.has(key):
				continue
			drawn[key] = true
			var connected := bool(GameState.visited.get(id, false)) and bool(GameState.visited.get(other, false))
			_map.draw_line(_point(id), _point(other), Color(0.58, 0.45, 0.34, 0.64) if connected else Color(0.30, 0.29, 0.37, 0.45), 1.7, true)
	for id: String in _positions:
		if _positions[id]["floor"] != _floor:
			continue
		var is_here := id == room_id
		var color := UIStyle.GOLD if GameState.visited.get(id, false) else Color(0.42, 0.42, 0.50)
		if is_here:
			color = Color(1.0, 0.22, 0.28, 0.69 + 0.30 * (0.5 + 0.5 * sin(_pulse * 5.0)))
			_map.draw_arc(_point(id), 12.0, 0.0, TAU, 24, color, 2, true)
		_map.draw_circle(_point(id), 6.0 if is_here or id == _selected else 4.2, color, true, -1, true)
		if id == _selected and not is_here:
			_map.draw_arc(_point(id), 9.0, 0.0, TAU, 24, Color.WHITE, 1, true)


func _map_input(event: InputEvent) -> void:
	var local: Vector2
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		local = event.position
	elif event is InputEventScreenTouch and event.pressed:
		local = event.position
	else:
		return
	var closest := ""
	var distance := 23.0
	for id: String in _positions:
		if _positions[id]["floor"] != _floor:
			continue
		var next := _point(id).distance_to(local)
		if next < distance:
			distance = next
			closest = id
	if not closest.is_empty():
		_selected = closest
		_update_legend()
		_map.queue_redraw()
		_map.accept_event()


func _process(delta: float) -> void:
	_pulse += delta
	if _map != null and int(_positions.get(room_id, {}).get("floor", -1)) == _floor:
		_map.queue_redraw()
