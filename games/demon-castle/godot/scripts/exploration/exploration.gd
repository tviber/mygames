extends Node2D

signal encounter_requested(encounter_id: String)
signal boss_requested(event_data: Dictionary)
signal room_entered(room_data: Dictionary)
signal cutscene_requested(cutscene_id: String)
signal title_requested
signal slots_requested

const FOLLOWERS = preload("res://scripts/exploration/party_followers.gd")
const DOOR_SHUTTER = preload("res://scripts/exploration/door_shutter.gd")
const PARTY_MENU = preload("res://scripts/exploration/party_menu.gd")
const SHOP_OVERLAY = preload("res://scripts/exploration/shop_overlay.gd")
const PRAYER_OVERLAY = preload("res://scripts/exploration/prayer_overlay.gd")
const FAIRY_OVERLAY = preload("res://scripts/exploration/fairy_service_overlay.gd")
const ROOM_RENDERER = preload("res://scripts/exploration/room_renderer.gd")
const ROAM_CONTROLLER = preload("res://scripts/exploration/roam_controller.gd")
const INTERACTION_RESOLVER = preload("res://scripts/exploration/interaction_resolver.gd")
const ENCOUNTER_DIRECTOR = preload("res://scripts/exploration/encounter_director.gd")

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
var _runtime_encounter_ids: Array[String] = []
var _followers: Node2D
var _shutter: CanvasLayer
var _player: Node2D
var _player_sprite: Sprite2D
var _player_fallback: Label
var _camera: Camera2D
var _hud: CanvasLayer

# Split sub-modules (composition).  They hold a reference back to this node and
# access shared state through the thin delegators kept at the bottom of the
# moved-function sections, so ownership of room/player/etc. stays here.
var _room_renderer
var _roam_controller
var _interaction_resolver
var _encounter_director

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
	_room_renderer = ROOM_RENDERER.new(self)
	_roam_controller = ROAM_CONTROLLER.new(self)
	_interaction_resolver = INTERACTION_RESOLVER.new(self)
	_encounter_director = ENCOUNTER_DIRECTOR.new(self)
	_walk_manifest = _load_walk_manifest()
	_build_world()
	GameState.state_changed.connect(_on_game_state_changed)
	GameState.mission_started.connect(_on_mission_started)
	GameState.key_item_received.connect(_on_key_item_received)
	_hud.map_requested.connect(_open_map)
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
			_step_tween.play()
	if _followers != null:
		_followers.set_movement_paused(value)
	_refresh_control_state()
	_hud.set_world_hud_visible(not value and not _overlay_open)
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
	if event.is_action_pressed("interact") or event.is_action_pressed("confirm"):
		_try_interact()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("map"):
		_open_map()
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
	_room_renderer._build_world()
	_followers = FOLLOWERS.new()
	add_child(_followers)
	move_child(_followers, _player.get_index())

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
	trigger_on_enter: bool,
	allow_chapter_advance: bool = true,
	original_scene: int = -1
) -> void:
	_cancel_virtual_stick()
	var room_data: Dictionary = DataDB.room(room_id)
	if room_data.is_empty():
		push_error("Cannot activate unknown room: " + room_id)
		_transitioning = false
		return
	var resolved_tile := _resolve_arrival_tile(room_id, tile, current_room_id)
	var normalized_direction := _normalize_direction(direction)
	var previous_room := current_room_id
	GameState.enter_room(room_id, resolved_tile, allow_chapter_advance, original_scene)
	GameState.player_direction = normalized_direction
	_notify_mission_enter_room(room_id)
	_rebuild_room(room_id, resolved_tile, normalized_direction)
	_refresh_control_state()
	_update_context_prompt()
	if announce:
		call_deferred(
			"_announce_room_entry",
			room_data.duplicate(true),
			autosave,
			trigger_on_enter,
			previous_room
		)
	else:
		_transitioning = false


func _announce_room_entry(
	room_snapshot: Dictionary,
	autosave: bool,
	trigger_on_enter: bool,
	previous_room: String
) -> void:
	if not is_inside_tree():
		return
	_gameState_autosave_if_needed(autosave)
	_hud.show_room_banner(room_snapshot)
	room_entered.emit(room_snapshot)
	if not is_inside_tree():
		return
	if trigger_on_enter:
		_emit_on_enter_cutscene_if_needed(previous_room)
	if _shutter == null:
		_transitioning = false
	_refresh_control_state()
	_update_context_prompt()


func _transition_to_room(room_id: String, tile: Vector2i, direction: String, original_scene: int = -1) -> void:
	if _shutter != null or not is_inside_tree():
		return
	_transitioning = true
	_cancel_virtual_stick()
	_refresh_control_state()
	_shutter = DOOR_SHUTTER.new()
	add_child(_shutter)
	await _shutter.move_to(1.0)
	if not is_inside_tree():
		return
	_activate_room(room_id, tile, direction, true, true, true, true, original_scene)
	await _shutter.move_to(0.0)
	if not is_inside_tree():
		return
	_shutter.queue_free()
	_shutter = null
	_transitioning = false
	_refresh_control_state()
	_update_context_prompt()


func _gameState_autosave_if_needed(enabled: bool) -> void:
	if not enabled:
		return
	if GameState.party.is_empty():
		return
	GameState.save_game()


func _emit_on_enter_cutscene_if_needed(previous_room: String) -> void:
	var cutscene_id := str(room.get("onEnter", ""))
	if cutscene_id.is_empty():
		return
	var from_value: Variant = room.get("onEnterFrom", [])
	if from_value is Array and not (from_value as Array).is_empty():
		var allowed := false
		for raw_from in (from_value as Array):
			if str(raw_from) == previous_room:
				allowed = true
				break
		if not allowed:
			return
	var flag := str(room.get("onEnterFlag", "cutscene_" + cutscene_id))
	if bool(GameState.flags.get(flag, false)):
		return
	GameState.flags[flag] = true
	_gameState_autosave_if_needed(true)
	cutscene_requested.emit(cutscene_id)


func _rebuild_room(room_id: String, target_tile: Vector2i, direction: String, preserve_roamers: bool = false) -> void:
	_room_renderer._rebuild_room(room_id, target_tile, direction, preserve_roamers)
	if _followers != null:
		_followers.sync(self, not preserve_roamers)


func _configure_camera(map_width: int, map_height: int) -> void:
	_room_renderer._configure_camera(map_width, map_height)


func _make_ellipse(rx: float, ry: float, fill: Color) -> Polygon2D:
	return _room_renderer._make_ellipse(rx, ry, fill)


func _make_diamond(radius: float, fill: Color) -> Polygon2D:
	return _room_renderer._make_diamond(radius, fill)


func _rebuild_markers() -> void:
	_room_renderer._rebuild_markers()


func _add_world_prop(tile: Vector2i, type_value: String, data: Dictionary, phase: float) -> void:
	_room_renderer._add_world_prop(tile, type_value, data, phase)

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
	if not _is_tile_walkable_in(room, target) or not _allows_walk_lock(target):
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
	if _followers != null:
		_followers.step_from(_tile_center(player_tile), normalized, STEP_DURATION)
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
	if _handle_exit_at(target, direction):
		_continuous_step = false
		_set_walk_column(1)
		return
	if _check_roam_contact():
		_continuous_step = false
		_set_walk_column(1)
		return
	if _can_accept_world_input():
		var next_dir := _held_move_direction()
		if not next_dir.is_empty() and _is_tile_walkable_in(room, player_tile + _direction_vector(next_dir)):
			_try_step(next_dir, true)
			return
	_continuous_step = false
	_set_walk_column(1)


func _check_roam_contact() -> bool:
	return _roam_controller._check_player_contact()


func _halt_step_motion() -> void:
	# Immediately stop any in-flight step so an encounter trigger cannot leave
	# the avatar sliding an extra tile or two ("inertia" after contact).
	if _step_tween != null and _step_tween.is_valid():
		_step_tween.kill()
	_step_tween = null
	_moving = false
	_continuous_step = false
	if _player != null:
		_player.position = _tile_center(player_tile)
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


func _exit_step_direction(exit_data: Dictionary) -> String:
	# The door geometry is the source of truth: walking from the inside tile
	# onto the door tile is the direction that uses this exit.  Falls back to
	# the stored label only for malformed data.
	var exit_tile := _tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
	var inside_tile := _tile_from_array(exit_data.get("spawn_tile", []), Vector2i(-1, -1))
	var delta := exit_tile - inside_tile
	if exit_tile.x >= 0 and inside_tile.x >= 0 and absi(delta.x) + absi(delta.y) == 1:
		if absi(delta.x) >= absi(delta.y):
			return "right" if delta.x > 0 else "left"
		return "down" if delta.y > 0 else "up"
	return _normalize_direction(str(exit_data.get("direction", "")))


func _is_reverse_exit_step(exit_data: Dictionary, tile: Vector2i, step_direction: String) -> bool:
	if step_direction.is_empty():
		return false
	var exit_direction := _exit_step_direction(exit_data)
	if _normalize_direction(step_direction) != _opposite_direction(exit_direction):
		return false
	var inside_tile := tile - _direction_vector(exit_direction)
	return _is_tile_walkable_in(room, inside_tile)


func _opposite_direction(direction: String) -> String:
	match _normalize_direction(direction):
		"up":
			return "down"
		"down":
			return "up"
		"left":
			return "right"
		_:
			return "left"


func _allows_walk_lock(tile: Vector2i) -> bool:
	for raw_lock in room.get("walk_locks", []):
		var lock: Dictionary = _dictionary_value(raw_lock)
		if tile == _tile_from_array(lock.get("tile", []), Vector2i(-1, -1)):
			return _resolve_exit_unlock({"unlock": lock})
	return true


func _resolve_exit_unlock(exit_data: Dictionary) -> bool:
	var unlock := _dictionary_value(exit_data.get("unlock", {}))
	if unlock.is_empty():
		return true
	var unlock_flag := str(unlock.get("flag", ""))
	var trigger := int(unlock.get("originalTrigger", -1))
	var event_flag := "original-event-%d" % trigger if trigger >= 0 else ""
	if (
		(not unlock_flag.is_empty() and bool(GameState.flags.get(unlock_flag, false)))
		or (not event_flag.is_empty() and bool(GameState.flags.get(event_flag, false)))
	):
		return true
	var unlock_requirement := _dictionary_value(unlock.get("requires", {}))
	var unlock_result: Dictionary = GameState.meets_requirement(unlock_requirement)
	var costs := {}
	for raw_item_id in unlock.get("consumeItems", []):
		var item_id := str(raw_item_id)
		costs[item_id] = int(costs.get(item_id, 0)) + 1
	for item_id in costs:
		if GameState.item_count(str(item_id)) < int(costs[item_id]):
			unlock_result = {"ok": false, "message": "缺少必要的钥匙或物品。"}
	if not bool(unlock_result.get("ok", false)):
		_hud.show_toast(
			str(unlock.get("lockedMessage", unlock_result.get("message", "门被锁住了。"))),
			"rose", 2.8
		)
		return false
	var director := _mission_director()
	if trigger >= 0 and director != null and director.has_method("resolve_unlock"):
		director.call("resolve_unlock", current_room_id, trigger)
	for item_id in costs:
		var remaining := GameState.item_count(str(item_id)) - int(costs[item_id])
		if remaining <= 0:
			GameState.inventory.erase(item_id)
		else:
			GameState.inventory[item_id] = remaining
	if not unlock_flag.is_empty():
		GameState.flags[unlock_flag] = true
	if not event_flag.is_empty():
		GameState.flags[event_flag] = true
	GameState.state_changed.emit()
	var open_message := str(unlock.get("message", ""))
	if not open_message.is_empty():
		_hud.show_toast(open_message, "gold", 2.4)
	return true


func _portal_guards_match(guards: Array) -> bool:
	for guard in guards:
		for raw_term in str(guard).split("&", false):
			var term := raw_term.strip_edges()
			var negated := term.begins_with("!")
			if negated:
				term = term.substr(1)
			if not term.begins_with("event[") or not term.ends_with("]"):
				return false
			var number := term.substr(6, term.length() - 7)
			if not number.is_valid_int():
				return false
			var present := bool(GameState.flags.get("original-event-%d" % int(number), false))
			if present == negated:
				return false
	return true


func _resolve_original_portal(exit_data: Dictionary) -> Dictionary:
	var active := GameState.current_original_scene
	if active <= 0 and DataDB.has_method("active_scene_for_room"):
		active = int(DataDB.call("active_scene_for_room", current_room_id))
	if active <= 0:
		active = int(room.get("primary_scene", -1))
	if bool(exit_data.get("sceneSpecific", false)) and int(exit_data.get("originalSourceScene", -1)) != active:
		return {}
	for raw_route in exit_data.get("originalRoutes", []):
		var route := _dictionary_value(raw_route)
		if int(route.get("originalSourceScene", -1)) != active:
			continue
		var guards: Array = route.get("guards", [])
		if _portal_guards_match(guards):
			var selected := exit_data.duplicate()
			selected.merge(route, true)
			return selected
	if bool(exit_data.get("routeRequired", false)):
		return {}
	return exit_data


func _handle_exit_at(tile: Vector2i, step_direction: String = "") -> bool:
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
			var resolved_exit := _resolve_original_portal(exit_data)
			if not resolved_exit.is_empty():
				matching.append(resolved_exit)
	if matching.is_empty():
		return false
	var chosen_exit: Dictionary = {}
	for raw_exit in matching:
		var candidate: Dictionary = raw_exit
		if _is_reverse_exit_step(candidate, tile, step_direction):
			continue
		chosen_exit = candidate
		if _exit_step_direction(candidate) == _normalize_direction(step_direction):
			break
	if chosen_exit.is_empty():
		return false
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
	# The stored interior tile distinguishes multiple doors to the same map.
	# It was checked against the source scene's reciprocal landing.
	var arrival_tile := _tile_from_array(
		chosen_exit.get("arrival_tile", []), Vector2i(-1, -1)
	)
	if not _is_tile_walkable_in(DataDB.room(target_room_id), arrival_tile):
		_hud.show_toast("这条道路暂时无法通行。", "rose", 2.2)
		return false
	if not _resolve_exit_unlock(chosen_exit):
		return false
	var travel_direction := _exit_step_direction(chosen_exit)
	if travel_direction.is_empty():
		travel_direction = _normalize_direction(str(chosen_exit.get("direction", player_direction)))
	_transitioning = true
	var original_scene := int(chosen_exit.get(
		"originalTargetScene", chosen_exit.get("target_scene", -1)
	))
	var destination_data := DataDB.room(target_room_id)
	var scene_matches := false
	for source_scene in destination_data.get("source_scenes", []):
		if int(source_scene) == original_scene:
			scene_matches = true
			break
	if not scene_matches:
		original_scene = int(destination_data.get("primary_scene", -1))
	_transition_to_room(target_room_id, arrival_tile, travel_direction, original_scene)
	return true


var debug_suppress_wandering := false


func _trigger_room_encounter(roam_id: int) -> void:
	if OS.is_debug_build() and debug_suppress_wandering:
		return
	_encounter_director._trigger_room_encounter(roam_id)


func _room_random_records() -> Array:
	return _encounter_director._room_random_records()


func _roll_random_formation() -> Array[String]:
	return _encounter_director._roll_random_formation()


func _register_runtime_encounter(enemy_ids: Array[String]) -> String:
	return _encounter_director._register_runtime_encounter(enemy_ids)


func _clear_runtime_encounters() -> void:
	_encounter_director._clear_runtime_encounters()


func _clear_roam_monsters() -> void:
	_roam_controller._clear_roam_monsters()


func _remove_triggered_roam_monster() -> void:
	_roam_controller._remove_triggered_roam_monster()


func _room_encounter_level() -> int:
	return _encounter_director._room_encounter_level()


func _roam_tier_visuals(room_level: int) -> Dictionary:
	return _roam_controller._roam_tier_visuals(room_level)


func _load_roam_texture(art_path: String = "res://assets/enemies/roam_monster.png") -> Texture2D:
	return _roam_controller._load_roam_texture(art_path)


func _collect_reachable_tiles(origin: Vector2i) -> Array[Vector2i]:
	return _roam_controller._collect_reachable_tiles(origin)


func _spawn_roam_monsters() -> void:
	if OS.is_debug_build() and debug_suppress_wandering:
		_roam_controller._clear_roam_monsters()
		_clear_runtime_encounters()
		return
	_roam_controller._spawn_roam_monsters()


func _update_roam_monsters(delta: float) -> void:
	_roam_controller._update_roam_monsters(delta)

func _is_exit_tile(tile: Vector2i) -> bool:
	for ex in room.get("exits", []):
		if ex is Dictionary and _exit_matches_tile(ex, tile):
			return true
	return false


func _try_interact() -> void:
	if not _can_accept_world_input():
		return
	if _find_nearby_interaction().is_empty():
		_open_map()
	else:
		_interaction_resolver._try_interact()


func _execute_interaction(interaction: Dictionary) -> void:
	_interaction_resolver._execute_interaction(interaction)


func _find_interaction_near_tile(tile: Vector2i) -> Dictionary:
	return _interaction_resolver._find_interaction_near_tile(tile)


func _find_nearby_interaction() -> Dictionary:
	return _interaction_resolver._find_nearby_interaction()


func _interact_search(interaction: Dictionary) -> void:
	_interaction_resolver._interact_search(interaction)


func _interact_synthesis(interaction: Dictionary) -> void:
	_interaction_resolver._interact_synthesis(interaction)


func _consume_equipment(equipment_id: String) -> void:
	_interaction_resolver._consume_equipment(equipment_id)


func _interact_heal_npc(interaction: Dictionary) -> void:
	_interaction_resolver._interact_heal_npc(interaction)


func _interact_maze_switch(interaction: Dictionary) -> void:
	_interaction_resolver._interact_maze_switch(interaction)

func _trigger_boss(interaction: Dictionary) -> void:
	var event_data := _dictionary_value(interaction.get("event", {}))
	if event_data.is_empty():
		return
	_cancel_virtual_stick()
	_transitioning = true
	_hud.set_controls_enabled(false)
	var payload := event_data.duplicate(true)
	payload["source_scene"] = DataDB.active_scene_for_room(current_room_id)
	payload["source_ref"] = str(event_data.get("source_ref", ""))
	_hud.play_encounter_flash(Color("d95b65"), func() -> void:
		if not is_inside_tree():
			return
		boss_requested.emit(payload)
	)


func _trigger_battle_interaction(interaction: Dictionary) -> void:
	var data := _dictionary_value(interaction.get("data", {}))
	var encounter_id := str(data.get("encounter", ""))
	if encounter_id.is_empty() or not DataDB.encounters.has(encounter_id):
		_hud.show_toast("这里没有反应。", "sky", 1.2)
		return
	var flag := str(data.get("flag", ""))
	if not flag.is_empty() and bool(GameState.flags.get(flag, false)):
		_hud.show_toast("这里的强敌已经被击败。", "sky", 1.8)
		return
	_cancel_virtual_stick()
	_transitioning = true
	_hud.set_controls_enabled(false)
	var payload := {
		"id": str(data.get("id", encounter_id)),
		"encounter": encounter_id,
		"flag": flag,
		"reward": _dictionary_value(data.get("reward", {})),
		"pre": str(data.get("pre", "")),
		"post": str(data.get("post", "")),
		"source_scene": DataDB.active_scene_for_room(current_room_id),
		"source_ref": str(data.get("source_ref", "")),
	}
	_hud.play_encounter_flash(Color("d95b65"), func() -> void:
		if not is_inside_tree():
			return
		boss_requested.emit(payload)
	)


func _mission_director() -> Node:
	return get_node_or_null("/root/MissionDirector")


func _notify_mission_enter_room(room_id: String) -> void:
	var director := _mission_director()
	if director != null and director.has_method("on_enter_room"):
		var result: Dictionary = director.call("on_enter_room", room_id)
		var message := str(result.get("message", ""))
		if bool(result.get("ok", false)) and not message.is_empty():
			_hud.show_message(DataDB.room_display_name(room_id), message, "gold")


func _open_map() -> void:
	var map_screen := get_node_or_null("/root/MapScreen")
	if map_screen != null and map_screen.has_method("open_map"):
		map_screen.call("open_map", self, current_room_id)
	else:
		_hud.show_toast("地图功能不可用。", "sky", 1.6)


func _open_menu() -> void:
	if not _can_open_overlay():
		return
	var menu := PARTY_MENU.new()
	menu.closed.connect(_on_overlay_closed)
	menu.map_requested.connect(func() -> void:
		_close_overlay()
		_open_map()
	)
	menu.slots_requested.connect(func() -> void:
		_close_overlay()
		slots_requested.emit()
	)
	menu.save_imported.connect(func() -> void:
		_close_overlay()
		refresh_room()
	)
	menu.title_requested.connect(func() -> void:
		_close_overlay()
		title_requested.emit()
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
	shop.open_shop(current_room_id, shop_mode, shop_title, str(data.get("shop_ref", "")))


func _open_prayer(prayer_refs: Array = []) -> void:
	if not _can_open_overlay():
		return
	var prayer := PRAYER_OVERLAY.new()
	prayer.closed.connect(_on_overlay_closed)
	prayer.teleport_requested.connect(_on_prayer_teleport)
	prayer.rested.connect(_on_prayer_rested)
	_open_overlay(prayer)
	prayer.open_prayer(current_room_id, prayer_refs)


func _open_fairy_service(interaction: Dictionary) -> void:
	if not _can_open_overlay():
		return
	var data := _dictionary_value(interaction.get("data", {}))
	var fairy := FAIRY_OVERLAY.new()
	fairy.closed.connect(_on_overlay_closed)
	fairy.rested.connect(_on_prayer_rested)
	fairy.teleport_requested.connect(_on_prayer_teleport)
	_open_overlay(fairy)
	fairy.open_service(
		maxi(int(data.get("cost", 0)), 0),
		str(data.get("label", "小精灵")),
		str(data.get("teleport_room_id", "orig-50"))
	)


func _on_prayer_rested() -> void:
	_hud.play_heal_light(1.05)
	_hud.refresh_world_hud(room)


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
	_hud.set_world_hud_visible(not _paused)
	_refresh_control_state()
	_update_context_prompt()


func _on_overlay_closed() -> void:
	_close_overlay()


func _on_shop_purchase(message: String) -> void:
	_hud.refresh_world_hud(room)
	if not message.is_empty():
		_hud.show_toast(message, "leaf", 1.8)


func _teleport_original_service(result: Dictionary) -> void:
	var room_id := str(result.get("destination_room", ""))
	var destination := DataDB.room(room_id)
	if destination.is_empty():
		return
	_close_overlay()
	_transitioning = true
	var target: Vector2i = result.get("destination_tile", _default_spawn_for_room(destination))
	if target.x < 0 or target.y < 0:
		target = _default_spawn_for_room(destination)
	_activate_room(
		room_id, target, str(result.get("destination_direction", "down")),
		true, true, false, false, int(result.get("destination_scene", -1))
	)


func _on_prayer_teleport(room_id: String) -> void:
	if DataDB.room(room_id).is_empty():
		return
	_close_overlay()
	_transitioning = true
	var destination: Dictionary = DataDB.room(room_id)
	var destination_tile := _default_spawn_for_room(destination)
	_activate_room(room_id, destination_tile, "down", true, true, false, false)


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
	if _followers != null:
		_followers.sync(self)


func _on_mission_started(_mission_id: String, _text: String) -> void:
	_hud.show_toast("新任务开启", "gold", 2.6)


func _on_key_item_received(item_id: String) -> void:
	var item: Dictionary = DataDB.items.get(item_id, {})
	_hud.show_toast("获得关键道具：%s" % str(item.get("name", item_id)), "gold", 2.8)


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
		"npc":
			var npc_data := _dictionary_value(interaction.get("data", {}))
			_hud.set_context("互动：" + str(npc_data.get("label", "小精灵")))
		"boss":
			_hud.set_context("互动：挑战守关强敌")
		"search":
			var interactable := _dictionary_value(interaction.get("data", {}))
			var search_data := _dictionary_value(interactable.get("search", room.get("search", {})))
			_hud.set_context("互动：调查  " + str(search_data.get("label", "可疑之处")))
		"chest":
			var interactable := _dictionary_value(interaction.get("data", {}))
			var chest_data := _dictionary_value(interactable.get("chest", {}))
			_hud.set_context("互动：开启  " + str(chest_data.get("label", "宝箱")))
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
			var can_teleport := bool(heal_data.get("can_teleport_hut", false))
			if heal_cost == 0:
				_hud.set_context("互动：%s（免费恢复并存档）" % heal_name)
			elif can_teleport:
				_hud.set_context("互动：%s（%d G 恢复存档或传送回小屋）" % [heal_name, heal_cost])
			else:
				_hud.set_context("互动：%s（%d G 恢复并存档）" % [heal_name, heal_cost])
		"maze_switch":
			var switch_data := _dictionary_value(interaction.get("data", {}))
			_hud.set_context("互动：启动  " + str(switch_data.get("label", "血月共鸣机关")))
		"battle":
			var battle_data := _dictionary_value(interaction.get("data", {}))
			_hud.set_context("互动：" + str(battle_data.get("label", "挑战强敌")))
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


func _reverse_exit_spawn(from_room_id: String, target_room_id: String) -> Vector2i:
	# Inside tile of the target room's door back to the room we came from.
	var target_room: Dictionary = DataDB.room(target_room_id)
	if target_room.is_empty():
		return Vector2i(-1, -1)
	var exits_value: Variant = target_room.get("exits", [])
	if exits_value is Array:
		for raw_exit in (exits_value as Array):
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			if str(exit_data.get("room", "")) != from_room_id:
				continue
			var spawn_tile := _tile_from_array(
				exit_data.get("spawn_tile", []),
				Vector2i(-1, -1)
			)
			if _is_tile_walkable_in(target_room, spawn_tile):
				return spawn_tile
	return Vector2i(-1, -1)


func _reciprocal_arrival_tile(from_room_id: String, target_room_id: String) -> Vector2i:
	var target_room: Dictionary = DataDB.room(target_room_id)
	if target_room.is_empty():
		return Vector2i(-1, -1)
	var spawn_tile := _reverse_exit_spawn(from_room_id, target_room_id)
	if spawn_tile.x >= 0:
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
			if it_type == "chest":
				var c_val: Variant = it.get("chest", {})
				if c_val is Dictionary:
					var c_flag := str((c_val as Dictionary).get("flag", ""))
					if c_flag.is_empty():
						c_flag = str((c_val as Dictionary).get("id", ""))
					if c_flag.is_empty() or not bool(GameState.flags.get(c_flag, false)):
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
