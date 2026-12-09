extends Node2D

signal encounter_requested(encounter_id: String)
signal boss_requested(event_data: Dictionary)
signal room_entered(room_data: Dictionary)
signal cutscene_requested(cutscene_id: String)

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const EXPLORATION_HUD = preload("res://scripts/exploration/exploration_hud.gd")
const PARTY_MENU = preload("res://scripts/exploration/party_menu.gd")
const SHOP_OVERLAY = preload("res://scripts/exploration/shop_overlay.gd")
const PRAYER_OVERLAY = preload("res://scripts/exploration/prayer_overlay.gd")

const WALK_MANIFEST_PATH := "res://assets/characters/walk/walk_frames.json"
const STEP_DURATION := 0.15
const WALK_FRAME_TIME := 0.09
const STICK_DEADZONE := 18.0
const TAP_MAX_DRAG := 12.0
const ENCOUNTER_CHANCE_CAP := 0.74
const DIRECTION_ORDER := ["up", "left", "down", "right"]

var current_room_id := ""
var room: Dictionary = {}
var tile_size := 64
var player_tile := Vector2i.ZERO
var player_direction := "down"

var _ready_complete := false
var _pending_room_id := ""
var _pending_tile := Vector2i(-1, -1)
var _pending_direction := ""

var _walk_manifest: Dictionary = {}
var _walk_rows: Array[String] = ["up", "left", "down", "right"]
var _walk_row := 2
var _leader_id := ""

var _room_sprite: Sprite2D
var _backdrop_fill: ColorRect
var _map_frame: Line2D
var _fallback_map: ColorRect
var _marker_layer: Node2D
var _boss_marker: Node2D
var _boss_sprite: Sprite2D
var _boss_aura: Polygon2D
var _boss_marker_base_position := Vector2.ZERO
var _animated_props: Array[Dictionary] = []
var _roam_layer: Node2D
var _roam_monsters: Array[Dictionary] = []
var _roam_grace_timer := 0.0
var _last_triggered_roam_id := -1
var _next_roam_id := 1
var _player: Node2D
var _player_sprite: Sprite2D
var _player_fallback: Label
var _camera: Camera2D
var _hud: CanvasLayer

var _paused := false
var _moving := false
var _transitioning := false
var _overlay_open := false
var _active_overlay: Control
var _encounter_locked := false
var _encounter_emitted := false
var _step_tween: Tween
var _walk_clock := 0.0
var _step_parity := 0
var _clock := 0.0
var _stick_touch_index := -1
var _stick_mouse_active := false
var _stick_origin := Vector2.ZERO
var _stick_direction := ""
var _stick_moved := false
var _continuous_step := false


func _ready() -> void:
	_walk_manifest = _load_walk_manifest()
	_build_world()
	GameState.state_changed.connect(_on_game_state_changed)
	_ready_complete = true
	if not _pending_room_id.is_empty():
		setup(_pending_room_id, _pending_tile, _pending_direction)
	else:
		call_deferred("_ensure_initial_room")


func setup(room_id: String, tile: Vector2i, direction: String) -> void:
	if not _ready_complete:
		_pending_room_id = room_id
		_pending_tile = tile
		_pending_direction = direction
		return
	var chosen_room_id := room_id
	if DataDB.room(chosen_room_id).is_empty():
		chosen_room_id = "gate-approach"
	if DataDB.room(chosen_room_id).is_empty():
		push_error("Exploration setup received an unknown room: " + room_id)
		return
	var chosen_direction := player_direction
	if not direction.is_empty():
		chosen_direction = _normalize_direction(direction)
	else:
		chosen_direction = _normalize_direction(GameState.player_direction)
	var previous_room := GameState.current_room
	var chosen_tile := _resolve_setup_tile(chosen_room_id, tile, previous_room)
	_transitioning = true
	_activate_room(chosen_room_id, chosen_tile, chosen_direction, true, true, true)


func handle_back_request() -> void:
	if _hud != null and _hud.is_message_open():
		_hud.close_message(true)
		return
	if _overlay_open:
		if _active_overlay != null and is_instance_valid(_active_overlay) and _active_overlay.has_method("handle_back"):
			_active_overlay.call("handle_back")
		else:
			_close_overlay()


func set_world_paused(value: bool) -> void:
	_paused = value
	if value:
		_cancel_virtual_stick()
	if _step_tween != null and _step_tween.is_valid():
		if value:
			_step_tween.pause()
		else:
			_step_tween.resume()
	_refresh_control_state()
	_hud.set_world_hud_visible(not value)
	if value:
		_hud.set_context("")
	else:
		_update_context_prompt()


func refresh_room() -> void:
	if not _ready_complete:
		return
	_cancel_virtual_stick()
	if _hud.is_message_open():
		_hud.close_message(false)
	if _active_overlay != null:
		_close_overlay()
	if _step_tween != null and _step_tween.is_valid():
		_step_tween.kill()
	_moving = false
	_continuous_step = false
	_transitioning = false
	_encounter_locked = false
	_encounter_emitted = false
	var target_room_id := GameState.current_room
	if DataDB.room(target_room_id).is_empty():
		target_room_id = current_room_id if not current_room_id.is_empty() else "gate-approach"
	var target_tile := GameState.player_tile
	var target_direction := _normalize_direction(GameState.player_direction)
	var room_data: Dictionary = DataDB.room(target_room_id)
	if not _is_tile_walkable_in(room_data, target_tile):
		target_tile = _default_spawn_for_room(room_data)
	var same_room := target_room_id == current_room_id
	_roam_grace_timer = 2.2
	_rebuild_room(target_room_id, target_tile, target_direction, same_room)
	_refresh_control_state()
	_update_context_prompt()


func _process(delta: float) -> void:
	_clock += delta
	if _can_accept_world_input():
		var held := _held_move_direction()
		if not held.is_empty():
			_try_step(held, true)
	if _player != null and _camera != null:
		_camera.position = _player.position
	if _moving and _player_sprite != null:
		_walk_clock += delta
		# Natural JRPG stride: alternate left-step (col 0) and right-step (col 2) per tile, returning to neutral (col 1) at landing
		var stride_col := 0 if (_step_parity % 2 == 0) else 2
		_set_walk_column(stride_col if _walk_clock < STEP_DURATION * 0.68 else 1)
	if _boss_marker != null and _boss_marker.visible:
		var bob := sin(_clock * 2.6) * 2.6
		if _boss_sprite != null:
			_boss_sprite.position = Vector2(0.0, -24.0 + bob)
		if _boss_aura != null:
			var pulse := 1.0 + sin(_clock * 3.4) * 0.08
			_boss_aura.scale = Vector2(pulse, pulse)
			_boss_aura.modulate.a = 0.55 + sin(_clock * 3.4) * 0.18
	for prop in _animated_props:
		var node: Node2D = prop.get("node")
		if node == null or not is_instance_valid(node):
			continue
		var base_y: float = float(prop.get("base_y", 0.0))
		var amp: float = float(prop.get("amp", 3.0))
		var speed: float = float(prop.get("speed", 3.0))
		var phase: float = float(prop.get("phase", 0.0))
		node.position.y = base_y + sin(_clock * speed + phase) * amp
		var anim_frames: Variant = prop.get("anim_frames", null)
		if anim_frames is Array and not (anim_frames as Array).is_empty() and node is Sprite2D:
			var frames_arr: Array = anim_frames
			var fps: float = float(prop.get("anim_fps", 4.0))
			var idx := int(floor((_clock + phase) * fps)) % frames_arr.size()
			(node as Sprite2D).region_rect = frames_arr[idx]
	_update_roam_monsters(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not _ready_complete or _hud == null:
		return
	if _hud.is_message_open():
		if (
			event.is_action_pressed("cancel")
			or event.is_action_pressed("interact")
			or event.is_action_pressed("confirm")
		):
			_hud.close_message(true)
			get_viewport().set_input_as_handled()
		return
	if _overlay_open:
		if event.is_action_pressed("cancel"):
			handle_back_request()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("menu"):
			_close_overlay()
			get_viewport().set_input_as_handled()
		return
	if _paused or _transitioning:
		return
	if event.is_action_pressed("menu"):
		_open_menu()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact"):
		_try_interact()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("move_up"):
		_try_step("up", true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("move_down"):
		_try_step("down", true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("move_left"):
		_try_step("left", true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("move_right"):
		_try_step("right", true)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		if touch_event.index != 0:
			return
		if touch_event.pressed:
			_stick_touch_index = 0
			_stick_mouse_active = false
			_stick_origin = touch_event.position
			_stick_direction = ""
			_stick_moved = false
			_hud.set_virtual_stick(_stick_origin, Vector2.ZERO, true)
		elif _stick_touch_index == 0:
			var was_moved := _stick_moved
			var drag := touch_event.position - _stick_origin
			_cancel_virtual_stick()
			if not was_moved and drag.length() <= TAP_MAX_DRAG:
				_try_tap_to_move(touch_event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag_event := event as InputEventScreenDrag
		if drag_event.index != 0 or _stick_touch_index != 0:
			return
		var drag := drag_event.position - _stick_origin
		_hud.set_virtual_stick(_stick_origin, drag, true)
		if drag.length() >= STICK_DEADZONE:
			_stick_moved = true
			_stick_direction = _direction_from_delta(drag)
		else:
			_stick_direction = ""
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and _stick_touch_index < 0:
			if mouse_event.pressed:
				_stick_mouse_active = true
				_stick_origin = mouse_event.position
				_stick_direction = ""
				_stick_moved = false
				_hud.set_virtual_stick(_stick_origin, Vector2.ZERO, true)
			elif _stick_mouse_active:
				var was_moved := _stick_moved
				var drag := mouse_event.position - _stick_origin
				_cancel_virtual_stick()
				if not was_moved and drag.length() <= 8.0:
					_try_tap_to_move(mouse_event.position)
	elif event is InputEventMouseMotion:
		if _stick_mouse_active and _stick_touch_index < 0:
			var motion_event := event as InputEventMouseMotion
			var drag := motion_event.position - _stick_origin
			_hud.set_virtual_stick(_stick_origin, drag, true)
			if drag.length() >= STICK_DEADZONE:
				_stick_moved = true
				_stick_direction = _direction_from_delta(drag)
			else:
				_stick_direction = ""


func _cancel_virtual_stick() -> void:
	_stick_touch_index = -1
	_stick_mouse_active = false
	_stick_direction = ""
	_stick_moved = false
	if _hud != null:
		_hud.set_virtual_stick(Vector2.ZERO, Vector2.ZERO, false)


func _held_move_direction() -> String:
	if not _stick_direction.is_empty():
		return _stick_direction
	if Input.is_action_pressed("move_up"):
		return "up"
	if Input.is_action_pressed("move_down"):
		return "down"
	if Input.is_action_pressed("move_left"):
		return "left"
	if Input.is_action_pressed("move_right"):
		return "right"
	return ""


func _direction_from_delta(delta: Vector2) -> String:
	if absf(delta.x) >= absf(delta.y):
		return "right" if delta.x > 0.0 else "left"
	return "down" if delta.y > 0.0 else "up"


func _try_tap_to_move(screen_position: Vector2) -> void:
	if not _can_accept_world_input():
		return
	var world_position: Vector2 = get_canvas_transform().affine_inverse() * screen_position
	var target_tile := Vector2i(
		floori(world_position.x / float(tile_size)),
		floori(world_position.y / float(tile_size))
	)
	var tapped_interaction := _find_interaction_near_tile(target_tile)
	if not tapped_interaction.is_empty():
		var obj_tile: Vector2i = tapped_interaction.get("tile", target_tile)
		var dist := absi(obj_tile.x - player_tile.x) + absi(obj_tile.y - player_tile.y)
		if dist <= 2:
			_execute_interaction(tapped_interaction)
			return
		var approach_dir := _direction_from_delta(Vector2(obj_tile - player_tile))
		if _is_tile_walkable_in(room, player_tile + _direction_vector(approach_dir)):
			_try_step(approach_dir)
		return
	var delta := target_tile - player_tile
	if delta == Vector2i.ZERO:
		_try_interact()
		return
	if absi(delta.x) + absi(delta.y) == 1:
		_try_step(_direction_from_delta(Vector2(delta)))
		return
	var direction := _direction_from_delta(Vector2(delta))
	if _is_tile_walkable_in(room, player_tile + _direction_vector(direction)):
		_try_step(direction)


func _build_world() -> void:
	_backdrop_fill = ColorRect.new()
	_backdrop_fill.name = "StageBackdrop"
	_backdrop_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop_fill.color = Color(0.035, 0.032, 0.055, 1.0)
	_backdrop_fill.position = Vector2(-2400.0, -2400.0)
	_backdrop_fill.size = Vector2(9600.0, 9600.0)
	_backdrop_fill.z_index = -30
	add_child(_backdrop_fill)

	_fallback_map = ColorRect.new()
	_fallback_map.name = "MapFallback"
	_fallback_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fallback_map.color = UIStyle.PARCHMENT
	_fallback_map.z_index = -20
	add_child(_fallback_map)

	_map_frame = Line2D.new()
	_map_frame.name = "MapFrame"
	_map_frame.width = 3.0
	_map_frame.default_color = Color(UIStyle.GOLD, 0.42)
	_map_frame.closed = true
	_map_frame.z_index = -5
	add_child(_map_frame)

	_room_sprite = Sprite2D.new()
	_room_sprite.name = "RoomBackground"
	_room_sprite.centered = false
	_room_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_room_sprite.z_index = -10
	add_child(_room_sprite)

	_marker_layer = Node2D.new()
	_marker_layer.name = "RoomMarkers"
	_marker_layer.z_index = 4
	add_child(_marker_layer)

	_roam_layer = Node2D.new()
	_roam_layer.name = "RoamMonsters"
	_roam_layer.z_index = 5
	add_child(_roam_layer)

	_boss_marker = Node2D.new()
	_boss_marker.name = "BossMarker"
	_boss_marker.visible = false
	_boss_marker.z_index = 5
	_marker_layer.add_child(_boss_marker)
	_boss_aura = _make_ellipse(30.0, 12.0, Color(0.75, 0.14, 0.22, 0.42))
	_boss_aura.position = Vector2(0.0, 18.0)
	_boss_marker.add_child(_boss_aura)
	var boss_shadow := _make_ellipse(24.0, 9.0, Color(0.0, 0.0, 0.0, 0.52))
	boss_shadow.position = Vector2(0.0, 18.0)
	_boss_marker.add_child(boss_shadow)
	_boss_sprite = Sprite2D.new()
	_boss_sprite.name = "BossSprite"
	_boss_sprite.centered = true
	_boss_sprite.position = Vector2(0.0, -24.0)
	_boss_marker.add_child(_boss_sprite)

	_player = Node2D.new()
	_player.name = "Player"
	_player.z_index = 6
	add_child(_player)

	var shadow := Polygon2D.new()
	shadow.name = "PlayerShadow"
	shadow.color = Color(0, 0, 0, 0.38)
	var shadow_points := PackedVector2Array()
	for index in range(24):
		var angle := TAU * float(index) / 24.0
		shadow_points.append(Vector2(cos(angle) * 22.0, 21.0 + sin(angle) * 7.0))
	shadow.polygon = shadow_points
	_player.add_child(shadow)

	_player_sprite = Sprite2D.new()
	_player_sprite.name = "WalkSheet"
	_player_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_player_sprite.hframes = 3
	_player_sprite.vframes = 4
	_player_sprite.frame = 7
	_player.add_child(_player_sprite)

	_player_fallback = UIStyle.make_label("旅人", 16, UIStyle.TEXT)
	_player_fallback.position = Vector2(-34, -72)
	_player_fallback.size = Vector2(68, 56)
	_player_fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_player_fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_player_fallback.add_theme_font_override("font", UIStyle.get_ui_font())
	_player_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_fallback.visible = false
	_player.add_child(_player_fallback)

	_camera = Camera2D.new()
	_camera.name = "FollowCamera"
	_camera.enabled = true
	_camera.position_smoothing_enabled = true
	_camera.position_smoothing_speed = 9.0
	_camera.limit_smoothed = true
	add_child(_camera)
	_camera.make_current()

	_hud = EXPLORATION_HUD.new()
	_hud.name = "ExplorationHUD"
	add_child(_hud)
	_hud.move_pressed.connect(_try_step)
	_hud.interact_pressed.connect(_try_interact)
	_hud.menu_pressed.connect(_open_menu)
	_hud.message_closed.connect(_on_message_closed)
	_hud.virtual_stick_cancelled.connect(_cancel_virtual_stick)


func _ensure_initial_room() -> void:
	if not current_room_id.is_empty() or not _ready_complete:
		return
	var room_id := GameState.current_room
	if DataDB.room(room_id).is_empty():
		room_id = "gate-approach"
	var tile := GameState.player_tile
	var direction := _normalize_direction(GameState.player_direction)
	setup(room_id, tile, direction)


func _activate_room(
	room_id: String,
	tile: Vector2i,
	direction: String,
	announce: bool,
	autosave: bool,
	trigger_on_enter: bool
) -> void:
	_cancel_virtual_stick()
	var room_data: Dictionary = DataDB.room(room_id)
	if room_data.is_empty():
		push_error("Cannot activate unknown room: " + room_id)
		_transitioning = false
		return
	var resolved_tile := _resolve_arrival_tile(room_id, tile, current_room_id)
	var normalized_direction := _normalize_direction(direction)
	GameState.enter_room(room_id, resolved_tile)
	GameState.player_direction = normalized_direction
	_rebuild_room(room_id, resolved_tile, normalized_direction)
	_refresh_control_state()
	_update_context_prompt()
	if announce:
		call_deferred(
			"_announce_room_entry",
			room_data.duplicate(true),
			autosave,
			trigger_on_enter
		)
	else:
		_transitioning = false


func _announce_room_entry(
	room_snapshot: Dictionary,
	autosave: bool,
	trigger_on_enter: bool
) -> void:
	if not is_inside_tree():
		return
	_gameState_autosave_if_needed(autosave)
	_hud.show_room_banner(room_snapshot)
	room_entered.emit(room_snapshot)
	if not is_inside_tree():
		return
	if trigger_on_enter:
		_emit_on_enter_cutscene_if_needed()
	_transitioning = false
	_refresh_control_state()
	_update_context_prompt()


func _gameState_autosave_if_needed(enabled: bool) -> void:
	if not enabled:
		return
	if GameState.party.is_empty():
		return
	GameState.save_game()


func _emit_on_enter_cutscene_if_needed() -> void:
	var cutscene_id := str(room.get("onEnter", ""))
	if cutscene_id.is_empty():
		return
	var flag := str(room.get("onEnterFlag", "cutscene_" + cutscene_id))
	if bool(GameState.flags.get(flag, false)):
		return
	GameState.flags[flag] = true
	_gameState_autosave_if_needed(true)
	cutscene_requested.emit(cutscene_id)


func _rebuild_room(room_id: String, target_tile: Vector2i, direction: String, preserve_roamers: bool = false) -> void:
	var room_data: Dictionary = DataDB.room(room_id)
	if room_data.is_empty():
		return
	room = room_data
	current_room_id = room_id
	tile_size = maxi(int(room.get("tile_size", 64)), 1)
	player_tile = _resolve_arrival_tile(room_id, target_tile, "")
	player_direction = _normalize_direction(direction)
	var map_width := maxi(int(room.get("width", 1)), 1) * tile_size
	var map_height := maxi(int(room.get("height", 1)), 1) * tile_size
	var map_size := Vector2(float(map_width), float(map_height))

	var area: Dictionary = DataDB.areas.get(str(room.get("area", "")), {})
	var accent_value := str(area.get("accent", "#d9b36a"))
	var accent := Color.from_string(accent_value, UIStyle.GOLD_BRIGHT)
	_fallback_map.position = Vector2.ZERO
	_fallback_map.size = map_size
	_fallback_map.color = UIStyle.PARCHMENT_LIGHT.lerp(accent, 0.16)

	var background_path := str(room.get("background", ""))
	var background_texture: Texture2D = null
	if not background_path.is_empty() and ResourceLoader.exists(background_path):
		var loaded: Resource = load(background_path)
		if loaded is Texture2D:
			background_texture = loaded
	_room_sprite.texture = background_texture
	_room_sprite.position = Vector2.ZERO
	_room_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	_rebuild_markers()
	if preserve_roamers:
		_remove_triggered_roam_monster()
	else:
		_spawn_roam_monsters()
	_update_player_texture()
	_player.position = _tile_center(player_tile)
	_walk_row = _walk_row_for_direction(player_direction)
	_set_walk_column(1)
	_configure_camera(map_width, map_height)
	_hud.refresh_world_hud(room)


func _configure_camera(map_width: int, map_height: int) -> void:
	var viewport_size := get_viewport_rect().size
	_camera.zoom = Vector2.ONE
	if float(map_width) < viewport_size.x:
		var pad_x := int(round((viewport_size.x - float(map_width)) * 0.5))
		_camera.limit_left = -pad_x
		_camera.limit_right = map_width + pad_x
	else:
		_camera.limit_left = 0
		_camera.limit_right = map_width
	if float(map_height) < viewport_size.y:
		var pad_y := int(round((viewport_size.y - float(map_height)) * 0.5))
		_camera.limit_top = -pad_y
		_camera.limit_bottom = map_height + pad_y
	else:
		_camera.limit_top = 0
		_camera.limit_bottom = map_height
	if _map_frame != null:
		_map_frame.points = PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(float(map_width), 0.0),
			Vector2(float(map_width), float(map_height)),
			Vector2(0.0, float(map_height)),
		])
	_camera.position = _player.position
	_camera.reset_smoothing()


func _make_ellipse(rx: float, ry: float, fill: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = fill
	var pts := PackedVector2Array()
	for i in range(24):
		var a := TAU * float(i) / 24.0
		pts.append(Vector2(cos(a) * rx, sin(a) * ry))
	poly.polygon = pts
	return poly


func _make_diamond(radius: float, fill: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = fill
	poly.polygon = PackedVector2Array([
		Vector2(0.0, -radius),
		Vector2(radius * 0.72, 0.0),
		Vector2(0.0, radius),
		Vector2(-radius * 0.72, 0.0),
	])
	return poly


func _rebuild_markers() -> void:
	_animated_props.clear()
	for child in _marker_layer.get_children():
		if child == _boss_marker:
			continue
		child.queue_free()
	var interactables_value: Variant = room.get("interactables", [])
	if interactables_value is Array:
		var interactables: Array = interactables_value
		for idx in range(interactables.size()):
			var raw_interactable: Variant = interactables[idx]
			if not (raw_interactable is Dictionary):
				continue
			var interactable: Dictionary = raw_interactable
			var type_value := str(interactable.get("type", ""))
			if type_value == "search":
				var search_value: Variant = interactable.get("search", room.get("search", {}))
				if search_value is Dictionary:
					var search_data: Dictionary = search_value
					var search_id := str(search_data.get("id", ""))
					if not search_id.is_empty() and bool(GameState.flags.get("searched_" + search_id, false)):
						continue
			var marker_tile := _tile_from_array(interactable.get("tile", []), Vector2i(-1, -1))
			if marker_tile.x < 0:
				continue
			_add_world_prop(marker_tile, type_value, interactable, float(idx) * 1.1)
	_update_boss_marker()


func _add_world_prop(tile: Vector2i, type_value: String, data: Dictionary, phase: float) -> void:
	var prop_root := Node2D.new()
	prop_root.position = _tile_center(tile)
	_marker_layer.add_child(prop_root)
	match type_value:
		"heal_npc":
			var aura := _make_ellipse(28.0, 11.0, Color(0.55, 0.96, 0.78, 0.42))
			aura.position = Vector2(0.0, 18.0)
			prop_root.add_child(aura)
			var shadow := _make_ellipse(18.0, 7.0, Color(0.0, 0.0, 0.0, 0.44))
			shadow.position = Vector2(0.0, 18.0)
			prop_root.add_child(shadow)
			var sprite_key := str(data.get("sprite", "fairy_heal"))
			var sprite_path := "res://assets/characters/npc/%s.png" % sprite_key
			if not ResourceLoader.exists(sprite_path):
				sprite_path = "res://assets/characters/npc/fairy_heal.png"
			if ResourceLoader.exists(sprite_path):
				var fairy := Sprite2D.new()
				fairy.texture = load(sprite_path)
				fairy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				fairy.centered = true
				fairy.region_enabled = true
				# fairy sheets are 36x120 (2 cols x 4 rows => 18x30 per frame; row 2 y=60 faces down/front)
				fairy.region_rect = Rect2(0, 60, 18, 30)
				fairy.scale = Vector2(2.8, 2.8)
				fairy.position = Vector2(0.0, -22.0)
				prop_root.add_child(fairy)
				_animated_props.append({
					"node": fairy,
					"base_y": -22.0,
					"amp": 4.5,
					"speed": 3.6,
					"phase": phase,
					"anim_frames": [Rect2(0, 60, 18, 30), Rect2(18, 60, 18, 30)],
					"anim_fps": 4.5,
				})
			else:
				var orb := _make_diamond(18.0, UIStyle.SAGE_SOFT)
				orb.position = Vector2(0.0, -16.0)
				prop_root.add_child(orb)
				_animated_props.append({"node": orb, "base_y": -16.0, "amp": 4.0, "speed": 3.4, "phase": phase})
		"prayer":
			var visual_kind := str(data.get("visual", "shrine"))
			if visual_kind == "mirror":
				# Subtle sacred shimmer over the original glowing blue mirror in Memory Hut
				var m_off_y := float(data.get("visual_offset_y", 0.0))
				var mirror_glow := _make_ellipse(30.0, 14.0, Color(0.55, 0.86, 1.0, 0.34))
				mirror_glow.position = Vector2(0.0, m_off_y + 6.0)
				prop_root.add_child(mirror_glow)
				var spark := _make_diamond(10.0, Color(0.86, 0.97, 1.0, 0.92))
				spark.position = Vector2(0.0, m_off_y - 10.0)
				prop_root.add_child(spark)
				_animated_props.append({"node": spark, "base_y": m_off_y - 10.0, "amp": 3.5, "speed": 2.8, "phase": phase})
			else:
				var halo := _make_ellipse(30.0, 12.0, Color(0.54, 0.78, 0.96, 0.42))
				halo.position = Vector2(0.0, 18.0)
				prop_root.add_child(halo)
				var shadow := _make_ellipse(22.0, 8.0, Color(0.0, 0.0, 0.0, 0.45))
				shadow.position = Vector2(0.0, 18.0)
				prop_root.add_child(shadow)
				var shrine_path := "res://assets/characters/npc/prayer_shrine.png"
				if ResourceLoader.exists(shrine_path):
					var shrine_sprite := Sprite2D.new()
					shrine_sprite.texture = load(shrine_path)
					shrine_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
					shrine_sprite.centered = true
					shrine_sprite.scale = Vector2(2.2, 2.2)
					shrine_sprite.position = Vector2(0.0, -24.0)
					prop_root.add_child(shrine_sprite)
					_animated_props.append({"node": shrine_sprite, "base_y": -24.0, "amp": 2.5, "speed": 2.4, "phase": phase})
				else:
					var crystal := _make_diamond(20.0, UIStyle.STEEL_SOFT)
					crystal.position = Vector2(0.0, -14.0)
					prop_root.add_child(crystal)
					_animated_props.append({"node": crystal, "base_y": -14.0, "amp": 3.5, "speed": 2.8, "phase": phase})
		"shop":
			var tint_str := str(data.get("tint", ""))
			var tint_col := Color.from_string(tint_str, Color(1.0, 1.0, 1.0, 1.0)) if not tint_str.is_empty() else Color(1.0, 1.0, 1.0, 1.0)
			var shop_sprite_key := str(data.get("sprite", ""))
			var shop_sprite_path := "res://assets/characters/npc/%s.png" % shop_sprite_key if not shop_sprite_key.is_empty() else ""
			if not shop_sprite_path.is_empty() and ResourceLoader.exists(shop_sprite_path):
				var visual_offset := Vector2(0.0, float(data.get("visual_offset_y", -22.0)))
				var aura := _make_ellipse(26.0, 10.0, Color(tint_col, 0.36))
				aura.position = Vector2(0.0, visual_offset.y + 38.0)
				prop_root.add_child(aura)
				var shop_fairy := Sprite2D.new()
				shop_fairy.texture = load(shop_sprite_path)
				shop_fairy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				shop_fairy.centered = true
				shop_fairy.region_enabled = true
				shop_fairy.region_rect = Rect2(0, 60, 18, 30)
				shop_fairy.scale = Vector2(2.7, 2.7)
				shop_fairy.position = visual_offset
				shop_fairy.modulate = tint_col
				prop_root.add_child(shop_fairy)
				_animated_props.append({
					"node": shop_fairy,
					"base_y": visual_offset.y,
					"amp": 4.0,
					"speed": 3.4,
					"phase": phase,
					"anim_frames": [Rect2(0, 60, 18, 30), Rect2(18, 60, 18, 30)],
					"anim_fps": 4.5,
				})
			else:
				var glow := _make_ellipse(26.0, 10.0, Color(0.92, 0.76, 0.42, 0.36))
				glow.position = Vector2(0.0, 17.0)
				prop_root.add_child(glow)
				var lantern := Node2D.new()
				lantern.position = Vector2(0.0, -14.0)
				prop_root.add_child(lantern)
				lantern.add_child(_make_diamond(16.0, Color(0.95, 0.78, 0.38, 0.92)))
				lantern.add_child(_make_diamond(9.0, Color(1.0, 0.96, 0.80, 0.98)))
				_animated_props.append({"node": lantern, "base_y": -14.0, "amp": 3.0, "speed": 2.4, "phase": phase})
		"maze_switch":
			var switch_flag := str(data.get("flag", ""))
			var triggered := not switch_flag.is_empty() and bool(GameState.flags.get(switch_flag, false))
			var ring_color := Color(0.55, 0.58, 0.65, 0.45) if triggered else Color(0.90, 0.70, 0.32, 0.58)
			var outer_ring := _make_ellipse(24.0, 12.0, ring_color)
			outer_ring.position = Vector2(0.0, 8.0)
			prop_root.add_child(outer_ring)
			var core := _make_diamond(11.0, UIStyle.TEXT_MUTED if triggered else UIStyle.GOLD_BRIGHT)
			core.position = Vector2(0.0, -4.0)
			prop_root.add_child(core)
			if not triggered:
				_animated_props.append({"node": core, "base_y": -4.0, "amp": 2.5, "speed": 3.2, "phase": phase})
		_:
			var chest_glow := _make_ellipse(28.0, 11.0, Color(0.98, 0.82, 0.36, 0.38))
			chest_glow.position = Vector2(0.0, 16.0)
			prop_root.add_child(chest_glow)
			var chest_shadow := _make_ellipse(24.0, 8.0, Color(0.0, 0.0, 0.0, 0.48))
			chest_shadow.position = Vector2(0.0, 16.0)
			prop_root.add_child(chest_shadow)
			var chest := Node2D.new()
			chest.position = Vector2(0.0, -4.0)
			prop_root.add_child(chest)
			var frame := Polygon2D.new()
			frame.color = Color(0.16, 0.10, 0.06, 1.0)
			frame.polygon = PackedVector2Array([Vector2(-24, -18), Vector2(24, -18), Vector2(24, 18), Vector2(-24, 18)])
			chest.add_child(frame)
			var base := Polygon2D.new()
			base.color = Color(0.56, 0.31, 0.14, 1.0)
			base.polygon = PackedVector2Array([Vector2(-21, -2), Vector2(21, -2), Vector2(21, 15), Vector2(-21, 15)])
			chest.add_child(base)
			var lid := Polygon2D.new()
			lid.color = Color(0.74, 0.44, 0.20, 1.0)
			lid.polygon = PackedVector2Array([Vector2(-21, -15), Vector2(21, -15), Vector2(21, -3), Vector2(-21, -3)])
			chest.add_child(lid)
			var band := Polygon2D.new()
			band.color = Color(0.95, 0.78, 0.34, 1.0)
			band.polygon = PackedVector2Array([Vector2(-21, -5), Vector2(21, -5), Vector2(21, -1), Vector2(-21, -1)])
			chest.add_child(band)
			var clasp := Polygon2D.new()
			clasp.color = Color(1.0, 0.90, 0.48, 1.0)
			clasp.polygon = PackedVector2Array([Vector2(-5, -8), Vector2(5, -8), Vector2(5, 4), Vector2(-5, 4)])
			chest.add_child(clasp)
			_animated_props.append({"node": chest, "base_y": -4.0, "amp": 2.0, "speed": 2.8, "phase": phase})


func _update_boss_marker() -> void:
	var event_value: Variant = room.get("event", {})
	if not (event_value is Dictionary):
		_boss_marker.visible = false
		return
	var event_data: Dictionary = event_value
	if event_data.is_empty():
		_boss_marker.visible = false
		return
	var event_flag := str(event_data.get("flag", ""))
	if not event_flag.is_empty() and bool(GameState.flags.get(event_flag, false)):
		_boss_marker.visible = false
		return
	var event_tile := _tile_from_array(room.get("event_tile", []), Vector2i(-1, -1))
	if event_tile.x < 0:
		_boss_marker.visible = false
		return
	var encounter_id := str(event_data.get("encounter", ""))
	var encounter_def: Dictionary = DataDB.encounters.get(encounter_id, {})
	var boss_enemy_id := ""
	var enemies_list: Variant = encounter_def.get("enemies", [])
	if enemies_list is Array and not (enemies_list as Array).is_empty():
		boss_enemy_id = str((enemies_list as Array)[0])
	var art_path := DataDB.enemy_art(boss_enemy_id) if not boss_enemy_id.is_empty() else "res://assets/enemies/boss-bone-sentinel.png"
	if ResourceLoader.exists(art_path):
		var tex: Texture2D = load(art_path)
		if tex != null:
			_boss_sprite.texture = tex
			var h := float(maxi(tex.get_height(), 1))
			var scale_factor := clampf(88.0 / h, 0.14, 1.4)
			_boss_sprite.scale = Vector2(scale_factor, scale_factor)
	_boss_marker_base_position = _tile_center(event_tile)
	_boss_marker.position = _boss_marker_base_position
	_boss_marker.visible = true


func _update_player_texture() -> void:
	_leader_id = _select_leader_id()
	var entry := _walk_entry_for_character(_leader_id)
	var texture_path := str(entry.get("path", "res://assets/characters/walk/%s.png" % _leader_id))
	var texture: Texture2D = null
	if ResourceLoader.exists(texture_path):
		var loaded: Resource = load(texture_path)
		if loaded is Texture2D:
			texture = loaded
	if texture == null and _leader_id != "kong":
		var fallback_path := "res://assets/characters/walk/kong.png"
		if ResourceLoader.exists(fallback_path):
			var fallback_loaded: Resource = load(fallback_path)
			if fallback_loaded is Texture2D:
				texture = fallback_loaded
				entry = _walk_entry_for_character("kong")
	if texture == null:
		_player_sprite.visible = false
		_player_fallback.visible = true
		_player_fallback.text = str(DataDB.characters.get(_leader_id, {}).get("name", "旅人"))
		return
	_player_fallback.visible = false
	_player_sprite.visible = true
	_player_sprite.texture = texture
	_player_sprite.hframes = maxi(int(entry.get("columns", 3)), 1)
	_player_sprite.vframes = maxi(int(entry.get("rows", 4)), 1)
	var frame_width := int(entry.get("frame_width", texture.get_width() / _player_sprite.hframes))
	var frame_height := int(entry.get("frame_height", texture.get_height() / _player_sprite.vframes))
	_player_sprite.offset = Vector2(0.0, -float(frame_height) * 0.5 + float(tile_size) * 0.5)
	var raw_rows: Variant = entry.get("row_order", DIRECTION_ORDER)
	var rows: Array[String] = []
	if raw_rows is Array:
		var row_values: Array = raw_rows
		for raw_row in row_values:
			rows.append(str(raw_row))
	if rows.is_empty():
		rows.assign(DIRECTION_ORDER)
	_walk_rows = rows
	_walk_row = _walk_row_for_direction(player_direction)
	_set_walk_column(1)


func _select_leader_id() -> String:
	for raw_id in GameState.active_party:
		var character_id := str(raw_id)
		if GameState.party.has(character_id):
			return character_id
	var heroes: Array = GameState.party_heroes()
	if not heroes.is_empty():
		return str(heroes[0])
	return "kong"


func _walk_entry_for_character(character_id: String) -> Dictionary:
	var entry_value: Variant = _walk_manifest.get(character_id, {})
	if entry_value is Dictionary:
		var entry: Dictionary = entry_value
		if not entry.is_empty():
			return entry
	if character_id != "kong":
		var kong_value: Variant = _walk_manifest.get("kong", {})
		if kong_value is Dictionary:
			var kong_entry: Dictionary = kong_value
			return kong_entry
	return {}


func _walk_row_for_direction(direction: String) -> int:
	var normalized := _normalize_direction(direction)
	for index in range(_walk_rows.size()):
		if _walk_rows[index] == normalized:
			return index
	match normalized:
		"up":
			return 0
		"left":
			return 1
		"down":
			return 2
		_:
			return 3


func _set_walk_column(column: int) -> void:
	if _player_sprite == null:
		return
	var clamped_column := clampi(column, 0, 2)
	_player_sprite.frame = _walk_row * 3 + clamped_column


func _try_step(direction: String, continuous: bool = false) -> void:
	if not _can_accept_world_input():
		return
	var normalized := _normalize_direction(direction)
	player_direction = normalized
	GameState.player_direction = normalized
	_walk_row = _walk_row_for_direction(normalized)
	var vector := _direction_vector(normalized)
	var target := player_tile + vector
	if not _is_tile_walkable_in(room, target):
		_continuous_step = false
		_set_walk_column(1)
		_update_context_prompt()
		return
	_moving = true
	_continuous_step = continuous
	_step_parity = (_step_parity + 1) % 2
	_walk_clock = 0.0
	_set_walk_column(0 if (_step_parity % 2 == 0) else 2)
	_step_tween = create_tween()
	if continuous:
		_step_tween.set_trans(Tween.TRANS_LINEAR)
	else:
		_step_tween.set_trans(Tween.TRANS_SINE)
		_step_tween.set_ease(Tween.EASE_IN_OUT)
	_step_tween.tween_property(_player, "position", _tile_center(target), STEP_DURATION)
	_step_tween.tween_callback(_finish_step.bind(target, normalized))


func _finish_step(target: Vector2i, direction: String) -> void:
	if not is_inside_tree():
		return
	_moving = false
	player_tile = target
	player_direction = direction
	GameState.player_tile = target
	GameState.player_direction = direction
	GameState.steps_taken += 1
	_player.position = _tile_center(target)
	_update_context_prompt()
	if _handle_exit_at(target):
		_continuous_step = false
		_set_walk_column(1)
		return
	_try_random_encounter()
	if _can_accept_world_input():
		var next_dir := _held_move_direction()
		if not next_dir.is_empty() and _is_tile_walkable_in(room, player_tile + _direction_vector(next_dir)):
			_try_step(next_dir, true)
			return
	_continuous_step = false
	_set_walk_column(1)


func _exit_matches_tile(exit_data: Dictionary, tile: Vector2i) -> bool:
	var exit_tile := _tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
	if exit_tile == tile:
		return true
	var tiles_val: Variant = exit_data.get("tiles", [])
	if tiles_val is Array:
		for raw_t in (tiles_val as Array):
			if _tile_from_array(raw_t, Vector2i(-1, -1)) == tile:
				return true
	return false


func _handle_exit_at(tile: Vector2i) -> bool:
	var exits_value: Variant = room.get("exits", [])
	if not (exits_value is Array):
		return false
	var exits: Array = exits_value
	var matching: Array = []
	for raw_exit in exits:
		if not (raw_exit is Dictionary):
			continue
		var exit_data: Dictionary = raw_exit
		if _exit_matches_tile(exit_data, tile):
			matching.append(exit_data)
	if matching.is_empty():
		return false
	var chosen_exit: Dictionary = matching[0]
	if matching.size() > 1:
		for raw_exit in matching:
			var candidate: Dictionary = raw_exit
			if _normalize_direction(str(candidate.get("direction", ""))) == player_direction:
				chosen_exit = candidate
				break
	var requirement := _dictionary_value(chosen_exit.get("requires", {}))
	var requirement_result: Dictionary = GameState.meets_requirement(requirement)
	if not bool(requirement_result.get("ok", false)):
		var locked_message := str(
			chosen_exit.get(
				"lockedMessage",
				requirement_result.get("message", "道路被神圣的封印挡住了。")
			)
		)
		_hud.show_toast(locked_message, "rose", 2.8)
		return false
	var target_room_id := str(chosen_exit.get("room", ""))
	if target_room_id.is_empty() or DataDB.room(target_room_id).is_empty():
		_hud.show_toast("这条道路暂时无法通行。", "rose", 2.2)
		return false
	var from_room := current_room_id
	var arrival_tile := _tile_from_array(
		chosen_exit.get("arrival_tile", []),
		Vector2i(-1, -1)
	)
	if arrival_tile.x < 0:
		arrival_tile = _reciprocal_arrival_tile(from_room, target_room_id)
	var travel_direction := _normalize_direction(str(chosen_exit.get("direction", player_direction)))
	_transitioning = true
	_activate_room(target_room_id, arrival_tile, travel_direction, true, true, true)
	return true


func _try_random_encounter() -> void:
	# Normal gameplay uses visible roaming monsters (明雷); keep meter>=999 hook for smoke_test compatibility.
	if _encounter_locked or _transitioning or bool(room.get("safe", false)):
		return
	if int(GameState.encounter_meter) < 999:
		return
	_trigger_room_encounter(-1)


func _trigger_room_encounter(roam_id: int) -> void:
	if _encounter_locked or _transitioning:
		return
	var encounters_value: Variant = room.get("encounters", [])
	if not (encounters_value is Array) or (encounters_value as Array).is_empty():
		return
	var encounters: Array = encounters_value
	_last_triggered_roam_id = roam_id
	GameState.encounter_meter = 0
	_cancel_virtual_stick()
	_encounter_locked = true
	_encounter_emitted = false
	_transitioning = true
	_hud.set_controls_enabled(false)
	var encounter_index := randi_range(0, encounters.size() - 1)
	var encounter_id := str(encounters[encounter_index])
	_hud.play_encounter_flash(Color("f0c762"), func() -> void:
		if not is_inside_tree() or _encounter_emitted:
			return
		_encounter_emitted = true
		encounter_requested.emit(encounter_id)
	)


func _clear_roam_monsters() -> void:
	for m in _roam_monsters:
		var n: Node2D = m.get("node")
		if n != null and is_instance_valid(n):
			n.queue_free()
	_roam_monsters.clear()
	_last_triggered_roam_id = -1


func _remove_triggered_roam_monster() -> void:
	if _last_triggered_roam_id < 0:
		return
	for i in range(_roam_monsters.size() - 1, -1, -1):
		if int(_roam_monsters[i].get("id", -1)) == _last_triggered_roam_id:
			var n: Node2D = _roam_monsters[i].get("node")
			if n != null and is_instance_valid(n):
				n.queue_free()
			_roam_monsters.remove_at(i)
			break
	_last_triggered_roam_id = -1


func _room_encounter_level() -> int:
	var encounters_val: Variant = room.get("encounters", [])
	if not (encounters_val is Array) or (encounters_val as Array).is_empty():
		return 1
	var total := 0
	var count := 0
	for raw_enc_id in (encounters_val as Array):
		var enc: Dictionary = DataDB.encounters.get(str(raw_enc_id), {})
		for raw_eid in enc.get("enemies", []):
			var edef: Dictionary = DataDB.enemies.get(str(raw_eid), {})
			if not edef.is_empty():
				total += maxi(1, int(edef.get("level", 1)))
				count += 1
	if count <= 0:
		return 1
	return roundi(float(total) / float(count))


func _roam_tier_visuals(room_level: int) -> Dictionary:
	# Distinct roaming monster appearance every 10 levels: Lv.1-9 / Lv.10-19 / Lv.20+
	# Sized just slightly smaller than Kong (120px tall)
	var tier := clampi(room_level / 10, 0, 2)
	match tier:
		0:
			return {
				"art": "res://assets/enemies/bone-knight.png",
				"aura": Color(0.45, 0.58, 0.88, 0.44),
				"height": 98.0,
			}
		1:
			return {
				"art": "res://assets/enemies/ember-gargoyle.png",
				"aura": Color(0.92, 0.46, 0.18, 0.50),
				"height": 104.0,
			}
		_:
			return {
				"art": "res://assets/enemies/gargoyle.png",
				"aura": Color(0.86, 0.16, 0.28, 0.56),
				"height": 110.0,
			}


func _load_roam_texture(art_path: String = "res://assets/enemies/roam_monster.png") -> Texture2D:
	if ResourceLoader.exists(art_path):
		var loaded: Resource = load(art_path)
		if loaded is Texture2D:
			return loaded as Texture2D
	var fallback := "res://assets/enemies/roam_monster.png"
	if ResourceLoader.exists(fallback):
		var loaded_fb: Resource = load(fallback)
		if loaded_fb is Texture2D:
			return loaded_fb as Texture2D
	return null


func _collect_reachable_tiles(origin: Vector2i) -> Array[Vector2i]:
	var visited: Dictionary = {}
	var result: Array[Vector2i] = []
	if not _is_tile_walkable_in(room, origin):
		return result
	var queue: Array[Vector2i] = [origin]
	visited[origin] = true
	var head := 0
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		result.append(cur)
		for d in dirs:
			var nxt := cur + d
			if visited.has(nxt):
				continue
			if _is_tile_walkable_in(room, nxt):
				visited[nxt] = true
				queue.append(nxt)
	return result


func _spawn_roam_monsters() -> void:
	_clear_roam_monsters()
	if _roam_layer == null:
		return
	# Rely on original per-map encounters list (safe maps like map 1/2 already have encounters: [])
	var encounters_val: Variant = room.get("encounters", [])
	if not (encounters_val is Array) or (encounters_val as Array).is_empty():
		return
	var blocked: Dictionary = {}
	for ex in room.get("exits", []):
		if ex is Dictionary:
			blocked[_tile_from_array(ex.get("tile", []), Vector2i(-1, -1))] = true
			var tiles_val: Variant = ex.get("tiles", [])
			if tiles_val is Array:
				for rt in (tiles_val as Array):
					blocked[_tile_from_array(rt, Vector2i(-1, -1))] = true
	for it in room.get("interactables", []):
		if it is Dictionary:
			var it_tile := _tile_from_array(it.get("tile", []), Vector2i(-1, -1))
			blocked[it_tile] = true
			var it_type := str(it.get("type", ""))
			if it_type == "prayer" or it_type == "heal_npc" or it_type == "shop":
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						if absi(dx) + absi(dy) <= 2:
							blocked[it_tile + Vector2i(dx, dy)] = true
	if _boss_event_active():
		blocked[_tile_from_array(room.get("event_tile", []), Vector2i(-1, -1))] = true
	var reachable := _collect_reachable_tiles(player_tile)
	if reachable.size() < 8:
		var fallback_origin := _default_spawn_for_room(room)
		if fallback_origin != player_tile:
			reachable = _collect_reachable_tiles(fallback_origin)
	var candidates: Array[Vector2i] = []
	for t in reachable:
		if blocked.has(t):
			continue
		if absi(t.x - player_tile.x) + absi(t.y - player_tile.y) < 3:
			continue
		candidates.append(t)
	if candidates.is_empty():
		return
	var cap := clampi(candidates.size() / 36 + 1, 2, 4)
	candidates.shuffle()
	var tier_vis := _roam_tier_visuals(_room_encounter_level())
	var tex := _load_roam_texture(str(tier_vis.get("art", "")))
	var aura_color: Color = tier_vis.get("aura", Color(0.52, 0.22, 0.72, 0.42))
	var target_h := float(tier_vis.get("height", 68.0))
	var chosen: Array[Vector2i] = []
	for t in candidates:
		if chosen.size() >= cap:
			break
		var too_close := false
		for other in chosen:
			if absi(t.x - other.x) + absi(t.y - other.y) < 4:
				too_close = true
				break
		if too_close:
			continue
		chosen.append(t)
		var holder := Node2D.new()
		holder.position = _tile_center(t)
		_roam_layer.add_child(holder)
		var mist := _make_ellipse(28.0, 11.0, aura_color)
		mist.position = Vector2(0.0, 19.0)
		holder.add_child(mist)
		var shadow := _make_ellipse(22.0, 8.0, Color(0.0, 0.0, 0.0, 0.48))
		shadow.position = Vector2(0.0, 19.0)
		holder.add_child(shadow)
		var sprite := Sprite2D.new()
		if tex != null:
			sprite.texture = tex
			var h := float(maxi(tex.get_height(), 1))
			var sf := clampf(target_h / h, 0.05, 1.8)
			sprite.scale = Vector2(sf, sf)
			sprite.position = Vector2(0.0, -24.0)
		holder.add_child(sprite)
		var rid := _next_roam_id
		_next_roam_id += 1
		_roam_monsters.append({
			"id": rid,
			"node": holder,
			"sprite": sprite,
			"tile": t,
			"home": t,
			"moving": false,
			"cooldown": randf_range(0.8, 2.2),
			"phase": randf_range(0.0, TAU),
		})


func _update_roam_monsters(delta: float) -> void:
	if _roam_grace_timer > 0.0:
		_roam_grace_timer = maxf(0.0, _roam_grace_timer - delta)
	if _roam_monsters.is_empty():
		return
	var active_world: bool = not _paused and not _transitioning and not _overlay_open and not _encounter_locked and (_hud == null or not bool(_hud.is_message_open()))
	for m in _roam_monsters:
		var holder: Node2D = m.get("node")
		var sprite: Sprite2D = m.get("sprite")
		if holder == null or not is_instance_valid(holder):
			continue
		if sprite != null:
			sprite.position.y = -24.0 + sin(_clock * 3.0 + float(m.get("phase", 0.0))) * 3.5
		if not active_world:
			continue
		if _roam_grace_timer <= 0.0 and _player != null:
			if holder.position.distance_to(_player.position) <= float(tile_size) * 0.72:
				_trigger_room_encounter(int(m.get("id", -1)))
				return
		if bool(m.get("moving", false)):
			continue
		m["cooldown"] = float(m.get("cooldown", 1.5)) - delta
		if float(m["cooldown"]) > 0.0:
			continue
		m["cooldown"] = randf_range(1.4, 2.4)
		var cur: Vector2i = m["tile"]
		var home: Vector2i = m["home"]
		var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
		dirs.shuffle()
		for d in dirs:
			var nxt := cur + d
			if absi(nxt.x - home.x) + absi(nxt.y - home.y) > 4:
				continue
			if not _is_tile_walkable_in(room, nxt):
				continue
			if _is_exit_tile(nxt):
				continue
			m["moving"] = true
			m["tile"] = nxt
			var tw := create_tween()
			tw.tween_property(holder, "position", _tile_center(nxt), 0.42).set_trans(Tween.TRANS_SINE)
			tw.tween_callback(func() -> void: m["moving"] = false)
			break


func _is_exit_tile(tile: Vector2i) -> bool:
	for ex in room.get("exits", []):
		if ex is Dictionary and _exit_matches_tile(ex, tile):
			return true
	return false


func _try_interact() -> void:
	if not _can_accept_world_input():
		return
	var interaction := _find_nearby_interaction()
	if interaction.is_empty():
		_hud.show_toast("附近没有可以互动的东西。", "sky", 1.4)
		return
	_execute_interaction(interaction)


func _execute_interaction(interaction: Dictionary) -> void:
	var type_value := str(interaction.get("type", ""))
	match type_value:
		"boss":
			_trigger_boss(interaction)
		"search":
			_interact_search(interaction)
		"shop":
			_open_shop(interaction)
		"prayer":
			_open_prayer()
		"heal_npc":
			_interact_heal_npc(interaction)
		"maze_switch":
			_interact_maze_switch(interaction)
		_:
			_hud.show_toast("这里没有反应。", "sky", 1.2)


func _find_interaction_near_tile(tile: Vector2i) -> Dictionary:
	var check_tiles := [
		tile,
		tile + Vector2i.UP,
		tile + Vector2i.DOWN,
		tile + Vector2i.LEFT,
		tile + Vector2i.RIGHT,
	]
	if _boss_event_active():
		var event_tile := _tile_from_array(room.get("event_tile", []), Vector2i(-1, -1))
		if check_tiles.has(event_tile):
			var event_value: Variant = room.get("event", {})
			if event_value is Dictionary:
				return {"type": "boss", "event": event_value, "tile": event_tile}
	var interactables_value: Variant = room.get("interactables", [])
	if interactables_value is Array:
		for raw_interactable in (interactables_value as Array):
			if not (raw_interactable is Dictionary):
				continue
			var interactable: Dictionary = raw_interactable
			var it_tile := _tile_from_array(interactable.get("tile", []), Vector2i(-1, -1))
			if not check_tiles.has(it_tile):
				continue
			var type_value := str(interactable.get("type", ""))
			if type_value == "search":
				var s_val: Variant = interactable.get("search", room.get("search", {}))
				if s_val is Dictionary:
					var sid := str((s_val as Dictionary).get("id", ""))
					if not sid.is_empty() and bool(GameState.flags.get("searched_" + sid, false)):
						continue
			return {"type": type_value, "data": interactable, "tile": it_tile}
	return {}


func _find_nearby_interaction() -> Dictionary:
	var search_tiles := [
		player_tile,
		player_tile + Vector2i.UP,
		player_tile + Vector2i.DOWN,
		player_tile + Vector2i.LEFT,
		player_tile + Vector2i.RIGHT,
	]
	if _boss_event_active():
		var event_tile := _tile_from_array(room.get("event_tile", []), Vector2i(-1, -1))
		if search_tiles.has(event_tile):
			var event_value: Variant = room.get("event", {})
			if event_value is Dictionary:
				var event_data: Dictionary = event_value
				return {
					"type": "boss",
					"event": event_data,
					"tile": event_tile,
				}
	var interactables_value: Variant = room.get("interactables", [])
	if interactables_value is Array:
		var interactables: Array = interactables_value
		for raw_interactable in interactables:
			if not (raw_interactable is Dictionary):
				continue
			var interactable: Dictionary = raw_interactable
			var interactable_tile := _tile_from_array(interactable.get("tile", []), Vector2i(-1, -1))
			if not search_tiles.has(interactable_tile):
				continue
			var type_value := str(interactable.get("type", ""))
			if type_value == "search":
				var search_value: Variant = interactable.get("search", room.get("search", {}))
				if not (search_value is Dictionary):
					continue
				var search_data: Dictionary = search_value
				var search_id := str(search_data.get("id", ""))
				if bool(GameState.flags.get("searched_" + search_id, false)):
					continue
			return {
				"type": type_value,
				"data": interactable,
				"tile": interactable_tile,
			}
	return {}


func _interact_search(interaction: Dictionary) -> void:
	var interactable := _dictionary_value(interaction.get("data", {}))
	var search_data := _dictionary_value(interactable.get("search", room.get("search", {})))
	if search_data.is_empty():
		search_data = _dictionary_value(room.get("search", {}))
	if search_data.is_empty():
		_hud.show_toast("这里已经没有可以调查的东西。", "sky", 1.6)
		return
	var search_id := str(search_data.get("id", ""))
	if search_id.is_empty():
		search_id = "%s-%d-%d" % [current_room_id, player_tile.x, player_tile.y]
	var flag := "searched_" + search_id
	if bool(GameState.flags.get(flag, false)):
		_hud.show_toast("这个角落已经调查过了。", "sky", 1.8)
		return
	var loot := _dictionary_value(search_data.get("loot", {}))
	var rewards: Array = GameState.apply_loot(loot)
	GameState.flags[flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	_rebuild_markers()
	_hud.refresh_world_hud(room)
	_update_context_prompt()
	var title_value := str(search_data.get("label", "调查"))
	var body := str(search_data.get("description", ""))
	if body.is_empty():
		body = "你仔细调查了这里。"
	var reward_lines: Array[String] = []
	for raw_reward in rewards:
		reward_lines.append("• " + str(raw_reward))
	if not reward_lines.is_empty():
		body += "\n\n获得\n" + "\n".join(reward_lines)
	_hud.set_controls_enabled(false)
	_hud.show_message(title_value, body, "gold")


func _interact_heal_npc(interaction: Dictionary) -> void:
	var data := _dictionary_value(interaction.get("data", {}))
	var label := str(data.get("label", "治愈小精灵"))
	var cost := maxi(int(data.get("cost", 0)), 0)
	var can_save := bool(data.get("can_save", true))
	if cost > 0 and GameState.gold < cost:
		if can_save:
			GameState.save_game()
			_hud.show_toast("已保存进度。但金币不足，%s恢复全队需要 %d G。" % [label, cost], "rose", 2.4)
		else:
			_hud.show_toast("金币不足，%s需要 %d G 才能为全队疗伤。" % [label, cost], "rose", 2.2)
		return
	if cost > 0:
		GameState.gold -= cost
	GameState.rest_party()
	if can_save:
		GameState.save_game()
	AudioManager.play_sfx("confirm")
	_hud.refresh_world_hud(room)
	if cost == 0:
		_hud.show_toast("%s为你恢复了全队 HP/MP%s。" % [label, "并保存了进度" if can_save else ""], "leaf", 2.4)
	else:
		_hud.show_toast("%s已为全队恢复全部 HP/MP（-%d G）%s。" % [label, cost, "并保存了进度" if can_save else ""], "leaf", 2.4)


func _interact_maze_switch(interaction: Dictionary) -> void:
	var data := _dictionary_value(interaction.get("data", {}))
	var flag := str(data.get("flag", "mazeShiftUnlocked"))
	var label := str(data.get("label", "血月共鸣机关"))
	var message := str(data.get("message", "石壁轰然移位，隐藏捷径已经开启。"))
	if bool(GameState.flags.get(flag, false)):
		_hud.show_toast("%s已经启动，前方的捷径保持开启。" % label, "sky", 2.0)
		return
	GameState.flags[flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	AudioManager.play_sfx("confirm")
	_rebuild_markers()
	_update_context_prompt()
	_hud.set_controls_enabled(false)
	_hud.show_message(label, message, "gold")


func _trigger_boss(interaction: Dictionary) -> void:
	var event_data := _dictionary_value(interaction.get("event", {}))
	if event_data.is_empty():
		return
	_cancel_virtual_stick()
	_transitioning = true
	_hud.set_controls_enabled(false)
	var payload := event_data.duplicate(true)
	_hud.play_encounter_flash(Color("d95b65"), func() -> void:
		if not is_inside_tree():
			return
		boss_requested.emit(payload)
	)


func _open_menu() -> void:
	if not _can_open_overlay():
		return
	var menu := PARTY_MENU.new()
	menu.closed.connect(_on_overlay_closed)
	menu.save_imported.connect(func() -> void:
		_close_overlay()
		refresh_room()
	)
	_open_overlay(menu)
	menu.open_menu()


func _open_shop(interaction: Dictionary = {}) -> void:
	if not _can_open_overlay():
		return
	var data := _dictionary_value(interaction.get("data", {}))
	var shop_mode := str(data.get("shop_mode", "all"))
	var shop_title := str(data.get("label", ""))
	var shop := SHOP_OVERLAY.new()
	shop.closed.connect(_on_overlay_closed)
	shop.purchase_made.connect(_on_shop_purchase)
	_open_overlay(shop)
	shop.open_shop(current_room_id, shop_mode, shop_title)


func _open_prayer() -> void:
	if not _can_open_overlay():
		return
	var prayer := PRAYER_OVERLAY.new()
	prayer.closed.connect(_on_overlay_closed)
	prayer.teleport_requested.connect(_on_prayer_teleport)
	_open_overlay(prayer)
	prayer.open_prayer(current_room_id)


func _open_overlay(overlay: Control) -> void:
	_cancel_virtual_stick()
	_overlay_open = true
	_active_overlay = overlay
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.overlay_host.add_child(overlay)
	_hud.hide_room_banner()
	_hud.set_world_hud_visible(false)
	_hud.set_controls_enabled(false)
	_hud.set_context("")


func _close_overlay() -> void:
	if not _overlay_open:
		return
	if _active_overlay != null and is_instance_valid(_active_overlay):
		_active_overlay.queue_free()
	_active_overlay = null
	_overlay_open = false
	_hud.set_world_hud_visible(true)
	_refresh_control_state()
	_update_context_prompt()


func _on_overlay_closed() -> void:
	_close_overlay()


func _on_shop_purchase(message: String) -> void:
	_hud.refresh_world_hud(room)
	if not message.is_empty():
		_hud.show_toast(message, "leaf", 1.8)


func _on_prayer_teleport(room_id: String) -> void:
	if DataDB.room(room_id).is_empty():
		return
	_close_overlay()
	_transitioning = true
	var destination: Dictionary = DataDB.room(room_id)
	var destination_tile := _default_spawn_for_room(destination)
	_activate_room(room_id, destination_tile, "down", true, true, false)


func _on_message_closed() -> void:
	_refresh_control_state()
	_update_context_prompt()


func _on_game_state_changed() -> void:
	if not _ready_complete or room.is_empty() or _hud == null:
		return
	_hud.refresh_world_hud(room)
	_update_boss_marker()
	if _leader_id != _select_leader_id():
		_update_player_texture()


func _can_accept_world_input() -> bool:
	if _paused or _moving or _transitioning or _overlay_open or _encounter_locked:
		return false
	if _hud == null or _hud.is_message_open():
		return false
	return true


func _can_open_overlay() -> bool:
	if _paused or _moving or _transitioning or _overlay_open or _encounter_locked:
		return false
	if _hud == null or _hud.is_message_open():
		return false
	return true


func _refresh_control_state() -> void:
	if _hud == null:
		return
	var message_visible: bool = bool(_hud.is_message_open())
	var enabled: bool = (
		not _paused
		and not _transitioning
		and not _overlay_open
		and not message_visible
	)
	_hud.set_controls_enabled(enabled)


func _update_context_prompt() -> void:
	if _hud == null:
		return
	if _paused or _overlay_open or _hud.is_message_open():
		_hud.set_context("")
		return
	var interaction := _find_nearby_interaction()
	if interaction.is_empty():
		_hud.set_context("")
		return
	match str(interaction.get("type", "")):
		"boss":
			_hud.set_context("互动：挑战守关强敌")
		"search":
			var interactable := _dictionary_value(interaction.get("data", {}))
			var search_data := _dictionary_value(interactable.get("search", room.get("search", {})))
			_hud.set_context("互动：调查  " + str(search_data.get("label", "可疑之处")))
		"shop":
			var shop_data := _dictionary_value(interaction.get("data", {}))
			var shop_name := str(shop_data.get("label", "旅行商店"))
			_hud.set_context("互动：" + shop_name)
		"prayer":
			_hud.set_context("互动：祈祷、休息与传送")
		"heal_npc":
			var heal_data := _dictionary_value(interaction.get("data", {}))
			var heal_cost := maxi(int(heal_data.get("cost", 0)), 0)
			var heal_name := str(heal_data.get("label", "治愈小精灵"))
			if heal_cost == 0:
				_hud.set_context("互动：%s（免费恢复并存档）" % heal_name)
			else:
				_hud.set_context("互动：%s（%d G 恢复并存档）" % [heal_name, heal_cost])
		"maze_switch":
			var switch_data := _dictionary_value(interaction.get("data", {}))
			_hud.set_context("互动：启动  " + str(switch_data.get("label", "血月共鸣机关")))
		_:
			_hud.set_context("互动")


func _boss_event_active() -> bool:
	var event_value: Variant = room.get("event", {})
	if not (event_value is Dictionary):
		return false
	var event_data: Dictionary = event_value
	if event_data.is_empty():
		return false
	var event_flag := str(event_data.get("flag", ""))
	if not event_flag.is_empty() and bool(GameState.flags.get(event_flag, false)):
		return false
	var event_tile := _tile_from_array(room.get("event_tile", []), Vector2i(-1, -1))
	return event_tile.x >= 0 and event_tile.y >= 0


func _resolve_setup_tile(room_id: String, requested: Vector2i, previous_room: String) -> Vector2i:
	var room_data: Dictionary = DataDB.room(room_id)
	if _is_tile_walkable_in(room_data, requested):
		return requested
	if GameState.current_room == room_id and _is_tile_walkable_in(room_data, GameState.player_tile):
		return GameState.player_tile
	if not previous_room.is_empty() and previous_room != room_id:
		var reciprocal := _reciprocal_arrival_tile(previous_room, room_id)
		if _is_tile_walkable_in(room_data, reciprocal):
			return reciprocal
	return _default_spawn_for_room(room_data)


func _resolve_arrival_tile(room_id: String, requested: Vector2i, from_room: String) -> Vector2i:
	var room_data: Dictionary = DataDB.room(room_id)
	if _is_tile_walkable_in(room_data, requested):
		return requested
	if not from_room.is_empty() and from_room != room_id:
		var reciprocal := _reciprocal_arrival_tile(from_room, room_id)
		if _is_tile_walkable_in(room_data, reciprocal):
			return reciprocal
	return _default_spawn_for_room(room_data)


func _reciprocal_arrival_tile(from_room_id: String, target_room_id: String) -> Vector2i:
	var target_room: Dictionary = DataDB.room(target_room_id)
	if target_room.is_empty():
		return Vector2i(-1, -1)
	var exits_value: Variant = target_room.get("exits", [])
	if exits_value is Array:
		var exits: Array = exits_value
		for raw_exit in exits:
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			if str(exit_data.get("room", "")) != from_room_id:
				continue
			var spawn_tile := _tile_from_array(exit_data.get("spawn_tile", []), Vector2i(-1, -1))
			if _is_tile_walkable_in(target_room, spawn_tile):
				return spawn_tile
	return _default_spawn_for_room(target_room)


func _default_spawn_for_room(room_data: Dictionary) -> Vector2i:
	var spawn_tile := _tile_from_array(room_data.get("spawn_tile", []), Vector2i(-1, -1))
	if _is_tile_walkable_in(room_data, spawn_tile):
		return spawn_tile
	var width := maxi(int(room_data.get("width", 0)), 0)
	var height := maxi(int(room_data.get("height", 0)), 0)
	for y in range(height):
		for x in range(width):
			var candidate := Vector2i(x, y)
			if _is_tile_walkable_in(room_data, candidate):
				return candidate
	return Vector2i.ZERO


func _is_tile_blocked_by_prop(room_data: Dictionary, tile: Vector2i) -> bool:
	var event_value: Variant = room_data.get("event", {})
	if event_value is Dictionary and not (event_value as Dictionary).is_empty():
		var event_data: Dictionary = event_value
		var event_flag := str(event_data.get("flag", ""))
		if event_flag.is_empty() or not bool(GameState.flags.get(event_flag, false)):
			var event_tile := _tile_from_array(room_data.get("event_tile", []), Vector2i(-1, -1))
			if event_tile == tile:
				return true
	var interactables_val: Variant = room_data.get("interactables", [])
	if interactables_val is Array:
		for raw_it in (interactables_val as Array):
			if not (raw_it is Dictionary):
				continue
			var it: Dictionary = raw_it
			var it_tile := _tile_from_array(it.get("tile", []), Vector2i(-1, -1))
			if it_tile != tile:
				continue
			if bool(it.get("passthrough", false)):
				continue
			var it_type := str(it.get("type", ""))
			if it_type == "heal_npc" or it_type == "prayer" or it_type == "shop":
				return true
			if it_type == "search":
				var s_val: Variant = it.get("search", room_data.get("search", {}))
				var sid := str((s_val as Dictionary).get("id", "")) if s_val is Dictionary else ""
				if sid.is_empty() or not bool(GameState.flags.get("searched_" + sid, false)):
					return true
	return false


func _is_tile_walkable_in(room_data: Dictionary, tile: Vector2i) -> bool:
	var width := maxi(int(room_data.get("width", 0)), 0)
	var height := maxi(int(room_data.get("height", 0)), 0)
	if tile.x < 0 or tile.y < 0 or tile.x >= width or tile.y >= height:
		return false
	var solid_value: Variant = room_data.get("solid", [])
	if not (solid_value is Array):
		return false
	var solid_rows: Array = solid_value
	if tile.y >= solid_rows.size():
		return false
	var row_value: Variant = solid_rows[tile.y]
	var row := str(row_value)
	if tile.x >= row.length():
		return false
	if row.substr(tile.x, 1) == "1":
		return false
	if _is_tile_blocked_by_prop(room_data, tile):
		return false
	return true


func _tile_center(tile: Vector2i) -> Vector2:
	return Vector2(
		float(tile.x * tile_size) + float(tile_size) * 0.5,
		float(tile.y * tile_size) + float(tile_size) * 0.5
	)


func _direction_vector(direction: String) -> Vector2i:
	match _normalize_direction(direction):
		"up":
			return Vector2i.UP
		"left":
			return Vector2i.LEFT
		"right":
			return Vector2i.RIGHT
		_:
			return Vector2i.DOWN


func _normalize_direction(direction: String) -> String:
	match direction.to_lower():
		"north", "up", "n":
			return "up"
		"south", "down", "s":
			return "down"
		"east", "right", "e":
			return "right"
		"west", "left", "w":
			return "left"
		_:
			return "down"


func _tile_from_array(value: Variant, fallback: Vector2i) -> Vector2i:
	if value is Array:
		var values: Array = value
		if values.size() >= 2:
			return Vector2i(int(values[0]), int(values[1]))
	return fallback


func _dictionary_value(value: Variant) -> Dictionary:
	if value is Dictionary:
		var dictionary: Dictionary = value
		return dictionary
	return {}


func _load_walk_manifest() -> Dictionary:
	if not FileAccess.file_exists(WALK_MANIFEST_PATH):
		return {}
	var text := FileAccess.get_file_as_string(WALK_MANIFEST_PATH)
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var manifest: Dictionary = parsed
		return manifest
	return {}
