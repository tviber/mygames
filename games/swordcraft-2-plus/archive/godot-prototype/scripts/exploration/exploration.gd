class_name ExplorationScene
extends Node2D

signal interact_forge
signal interact_shop
signal interact_night_talk
signal request_battle(enemy_id: String, roamer_id: String, is_boss: bool, boss_flag: String, cutscene_id: String)
signal request_menu
signal show_toast(msg: String)
signal room_entered(room_id: String)

const CAMERA_ZOOM := Vector2(2.0, 2.0) # Crisp zoomed-in GBA view following player (never shrinking whole map)

var room_id: String = "smithery"
var room_data: Dictionary = {}
var tile_size: int = 32
var cols: int = 16
var rows: int = 16
var base_grid: Array = []
var sub_grid: Array = []
var sub_cols: int = 0
var sub_rows: int = 0
var sub_tile_size: int = 16

var player_pos: Vector2 = Vector2.ZERO
var player_dir: Vector2 = Vector2(0, 1)
var move_speed: float = 165.0
var grace_timer: float = 0.0
var _exit_cooldown: float = 0.0
var input_enabled: bool = true

# Direct click-to-walk target
var auto_walk_target: Vector2 = Vector2.ZERO
var auto_walk_active: bool = false
var auto_walk_callback: Callable = Callable()

# Floating virtual joystick state
var joy_active: bool = false
var joy_origin: Vector2 = Vector2.ZERO
var joy_vec: Vector2 = Vector2.ZERO
var _touch_index: int = -1

# Dynamic nodes
var _backdrop: ColorRect
var _map_frame: ReferenceRect
var _map_sprite: Sprite2D
var _camera: Camera2D
var _player_sprite: Sprite2D
var _entities_root: Node2D
var _exits_root: Node2D
var _cutscene_root: Node2D
var _prop_nodes: Dictionary = {}
var _npc_nodes: Dictionary = {}
var _exit_markers: Array = []
var _roamer_list: Array = []
var _hud_layer: CanvasLayer
var _hud_root: Control
var _hud_room_lbl: Label
var _hud_gold_lbl: Label
var _hud_hero_lbl: Label
var _joy_canvas: Control


func _ready() -> void:
	tile_size = DataDB.tile_size
	_setup_scene_nodes()


func _setup_scene_nodes() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.047, 0.039, 0.067, 1.0)
	_backdrop.size = Vector2(5000, 5000)
	_backdrop.position = Vector2(-1800, -1800)
	_backdrop.z_index = -10
	add_child(_backdrop)

	_map_sprite = Sprite2D.new()
	_map_sprite.centered = false
	_map_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_map_sprite)

	_map_frame = ReferenceRect.new()
	_map_frame.border_color = Color(UIStyle.GOLD_BORDER, 0.45)
	_map_frame.border_width = 1.5
	_map_frame.editor_only = false
	add_child(_map_frame)

	_exits_root = Node2D.new()
	_exits_root.z_index = 4
	add_child(_exits_root)

	_entities_root = Node2D.new()
	add_child(_entities_root)

	_cutscene_root = Node2D.new()
	_cutscene_root.z_index = 25
	add_child(_cutscene_root)

	_player_sprite = Sprite2D.new()
	_player_sprite.texture = _load_tex(GameState.get_hero_walk_sprite())
	_player_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_player_sprite.offset = Vector2(0, -24)
	_player_sprite.scale = Vector2(1.42, 1.42)
	_player_sprite.z_index = 10
	add_child(_player_sprite)

	_camera = Camera2D.new()
	_camera.enabled = true
	_camera.zoom = CAMERA_ZOOM
	add_child(_camera)

	# Refined two-corner translucent dark-glass HUD (matching demon-castle aesthetic)
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 5
	_hud_layer.visible = false
	add_child(_hud_layer)

	_hud_root = Control.new()
	_hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_hud_root)

	# Top-Left: Location + Gold frosted pill (3px warm-gold left accent, no harsh black box border)
	var left_pill := PanelContainer.new()
	left_pill.add_theme_stylebox_override("panel", UIStyle.make_hud_pill(16, 9, true))
	left_pill.position = Vector2(18, 16)
	left_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(left_pill)

	var left_v := VBoxContainer.new()
	left_v.add_theme_constant_override("separation", 2)
	left_pill.add_child(left_v)

	_hud_room_lbl = Label.new()
	_hud_room_lbl.add_theme_color_override("font_color", UIStyle.IVORY)
	_hud_room_lbl.add_theme_font_size_override("font_size", 19)
	left_v.add_child(_hud_room_lbl)

	_hud_gold_lbl = Label.new()
	_hud_gold_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BORDER)
	_hud_gold_lbl.add_theme_font_size_override("font_size", 15)
	left_v.add_child(_hud_gold_lbl)

	# Top-Right: Minimalist Hero Weapon + Frosted Menu Button (no HP/MP bars during exploration)
	var right_pill := PanelContainer.new()
	right_pill.add_theme_stylebox_override("panel", UIStyle.make_hud_pill(14, 8, false))
	right_pill.anchor_left = 1.0
	right_pill.anchor_right = 1.0
	right_pill.offset_left = -280
	right_pill.offset_right = -18
	right_pill.offset_top = 16
	right_pill.offset_bottom = 68
	_hud_root.add_child(right_pill)

	var right_h := HBoxContainer.new()
	right_h.add_theme_constant_override("separation", 12)
	right_h.alignment = BoxContainer.ALIGNMENT_CENTER
	right_pill.add_child(right_h)

	_hud_hero_lbl = Label.new()
	_hud_hero_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_hero_lbl.add_theme_color_override("font_color", UIStyle.IVORY)
	_hud_hero_lbl.add_theme_font_size_override("font_size", 16)
	right_h.add_child(_hud_hero_lbl)

	var menu_btn := Button.new()
	menu_btn.text = "菜单"
	menu_btn.custom_minimum_size = Vector2(72, 34)
	menu_btn.focus_mode = Control.FOCUS_NONE
	UIStyle.style_button(menu_btn)
	menu_btn.pressed.connect(func() -> void:
		if input_enabled:
			request_menu.emit()
	)
	right_h.add_child(menu_btn)

	_joy_canvas = Control.new()
	_joy_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_joy_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joy_canvas.draw.connect(_draw_joystick)
	_hud_layer.add_child(_joy_canvas)


func load_room(target_room_id: String, arrival_tile: Vector2i = Vector2i(-1, -1)) -> void:
	if not DataDB.rooms.has(target_room_id):
		return
	room_id = target_room_id
	room_data = DataDB.rooms[room_id]
	GameState.current_room_id = room_id
	cols = int(room_data["cols"])
	rows = int(room_data["rows"])
	auto_walk_active = false
	joy_active = false
	_exit_cooldown = 0.35

	# Refresh hero sprite (艾奇 / 艾尔)
	_player_sprite.texture = _load_tex(GameState.get_hero_walk_sprite())

	# Map image & gold frame
	_map_sprite.texture = _load_tex(room_data["map_image"])
	var map_px := Vector2(cols * tile_size, rows * tile_size)
	_map_frame.position = Vector2(-1, -1)
	_map_frame.size = map_px + Vector2(2, 2)

	# Load exact original GBA MD collision grid (coarse 32px + native 16px subgrid)
	base_grid.clear()
	if room_data.has("grid"):
		for row_data in room_data["grid"]:
			var row_arr: Array = []
			for v in row_data:
				row_arr.append(int(v))
			base_grid.append(row_arr)
	else:
		for y in range(rows):
			var row_arr: Array = []
			for x in range(cols):
				row_arr.append(1 if (x == 0 or y == 0 or x == cols - 1 or y == rows - 1) else 0)
			base_grid.append(row_arr)
	sub_grid.clear()
	sub_rows = 0
	sub_cols = 0
	sub_tile_size = tile_size / 2
	if room_data.has("subgrid"):
		for row_data in room_data["subgrid"]:
			var row_arr: Array = []
			for v in row_data:
				row_arr.append(int(v))
			sub_grid.append(row_arr)
		sub_rows = sub_grid.size()
		sub_cols = sub_grid[0].size() if sub_rows > 0 else 0

	# Spawn player
	var spawn := arrival_tile
	if spawn.x < 0 or spawn.y < 0:
		var st: Array = room_data["spawn_tile"]
		spawn = Vector2i(int(st[0]), int(st[1]))
	player_pos = _tile_to_world(spawn)
	GameState.player_tile = spawn
	_player_sprite.position = player_pos

	# Rebuild exit hitboxes silently (no ugly yellow boxes or floating text labels over map art)
	for c in _exits_root.get_children():
		c.queue_free()
	_exit_markers.clear()
	for ex in room_data.get("exits", []):
		var center_sum := Vector2.ZERO
		for t in ex["tiles"]:
			var tp := _tile_to_world(Vector2i(int(t[0]), int(t[1])))
			center_sum += tp
		var center_pos := center_sum / float(max(1, ex["tiles"].size()))
		_exit_markers.append({ "exit": ex, "center": center_pos })

	# Rebuild entities
	for c in _entities_root.get_children():
		c.queue_free()
	_prop_nodes.clear()
	_npc_nodes.clear()
	_roamer_list.clear()

	# Spawn Props
	for prop in room_data.get("props", []):
		var pid: String = prop["id"]
		var kind: String = prop["kind"]
		if kind == "chest" and GameState.flags.get("chest_%s" % pid, false):
			continue
		if kind == "boss" and GameState.flags.get(prop["flag"], false):
			continue
		var spr := Sprite2D.new()
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if kind == "boss":
			var b_spr: String = prop.get("sprite", DataDB.enemies[prop["enemy_id"]]["sprite"])
			spr.texture = _load_tex(b_spr)
			spr.offset = Vector2(0, -24)
			spr.scale = Vector2(1.55, 1.55)
		else:
			spr.texture = _load_tex("res://assets/props/%s.png" % kind)
			spr.scale = Vector2(0.72, 0.72)
		var pt := Vector2i(int(prop["tile"][0]), int(prop["tile"][1]))
		spr.position = _tile_to_world(pt)
		spr.z_index = 6
		_entities_root.add_child(spr)
		_prop_nodes[pid] = { "data": prop, "node": spr, "tile": pt }

	# Spawn NPCs (real overworld walking sprites)
	for npc in room_data.get("npcs", []):
		var spr := Sprite2D.new()
		spr.texture = _load_tex(npc["sprite"])
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.offset = Vector2(0, -24)
		spr.scale = Vector2(1.42, 1.42)
		var nt := Vector2i(int(npc["tile"][0]), int(npc["tile"][1]))
		spr.position = _tile_to_world(nt)
		spr.z_index = 7
		_entities_root.add_child(spr)
		_npc_nodes[npc["id"]] = { "data": npc, "node": spr, "tile": nt }

	# Spawn Roamers (real overworld monster sprites)
	for rm in room_data.get("roamers", []):
		var spr := Sprite2D.new()
		spr.texture = _load_tex("res://assets/sprites/roamer_walk.png")
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.offset = Vector2(0, -24)
		spr.scale = Vector2(1.35, 1.35)
		var rt := Vector2i(int(rm["tile"][0]), int(rm["tile"][1]))
		spr.position = _tile_to_world(rt)
		spr.z_index = 8
		_entities_root.add_child(spr)
		_roamer_list.append({
			"id": rm["id"],
			"enemies": rm["enemies"],
			"node": spr,
			"pos": _tile_to_world(rt),
			"home": _tile_to_world(rt),
			"dir": Vector2(1, 0),
			"timer": randf_range(0.8, 1.8),
			"alive": true,
		})

	player_pos = _find_nearest_free_pos(player_pos)
	GameState.player_tile = _world_to_tile(player_pos)
	_player_sprite.position = player_pos

	_configure_camera()
	refresh_hud()
	room_entered.emit(room_id)


func _configure_camera() -> void:
	_camera.zoom = CAMERA_ZOOM
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(1280, 720)
	var visible_w := vp.x / CAMERA_ZOOM.x
	var visible_h := vp.y / CAMERA_ZOOM.y
	var map_px := Vector2(cols * tile_size, rows * tile_size)
	var cx := map_px.x * 0.5 if map_px.x <= visible_w else clampf(player_pos.x, visible_w * 0.5, map_px.x - visible_w * 0.5)
	var cy := map_px.y * 0.5 if map_px.y <= visible_h else clampf(player_pos.y, visible_h * 0.5, map_px.y - visible_h * 0.5)
	_camera.position = Vector2(cx, cy)


func refresh_hud() -> void:
	if _hud_room_lbl == null:
		return
	var rname: String = room_data.get("name", "")
	var w := GameState.get_active_weapon()
	var wname := GameState.get_weapon_display_name(w) if not w.is_empty() else "无武器"
	_hud_room_lbl.text = rname
	_hud_gold_lbl.text = "%d G" % GameState.gold
	_hud_hero_lbl.text = "%s · %s" % [GameState.hero_name, wname]


func _process(delta: float) -> void:
	if _exit_cooldown > 0.0:
		_exit_cooldown = max(0.0, _exit_cooldown - delta)
	if grace_timer > 0.0:
		grace_timer = max(0.0, grace_timer - delta)
		_player_sprite.modulate.a = 0.55 if int(grace_timer * 12) % 2 == 0 else 1.0
	else:
		_player_sprite.modulate.a = 1.0

	if not input_enabled:
		return

	var move_vec := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move_vec.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move_vec.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move_vec.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move_vec.x += 1.0

	if move_vec.length_squared() > 0.01:
		auto_walk_active = false
		move_vec = move_vec.normalized()
	elif joy_active and joy_vec.length() > 0.12:
		auto_walk_active = false
		move_vec = joy_vec
	elif auto_walk_active:
		var diff := auto_walk_target - player_pos
		if diff.length() <= 20.0:
			auto_walk_active = false
			if auto_walk_callback.is_valid():
				var cb := auto_walk_callback
				auto_walk_callback = Callable()
				cb.call()
		else:
			move_vec = diff.normalized()

	if move_vec.length_squared() > 0.01:
		player_dir = move_vec.normalized()
		_player_sprite.flip_h = (move_vec.x < -0.1)
		_move_player(move_vec * move_speed * delta)
		_check_exits()

	_update_roamers(delta)
	_configure_camera()
	_joy_canvas.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_ENTER, KEY_E]:
			_interact_nearest()
		elif event.keycode in [KEY_M, KEY_ESCAPE]:
			request_menu.emit()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var world_pt := get_global_mouse_position()
			if not _try_click_target(world_pt):
				joy_active = true
				joy_origin = event.position
				joy_vec = Vector2.ZERO
		else:
			joy_active = false
			joy_vec = Vector2.ZERO
	elif event is InputEventMouseMotion and joy_active:
		var delta_v: Vector2 = event.position - joy_origin
		joy_vec = delta_v.limit_length(56.0) / 56.0
	elif event is InputEventScreenTouch:
		if event.pressed and _touch_index == -1:
			var world_pt: Vector2 = get_canvas_transform().affine_inverse() * event.position
			if not _try_click_target(world_pt):
				_touch_index = event.index
				joy_active = true
				joy_origin = event.position
				joy_vec = Vector2.ZERO
		elif not event.pressed and event.index == _touch_index:
			_touch_index = -1
			joy_active = false
			joy_vec = Vector2.ZERO
	elif event is InputEventScreenDrag and event.index == _touch_index and joy_active:
		var delta_v: Vector2 = event.position - joy_origin
		joy_vec = delta_v.limit_length(56.0) / 56.0


func _try_click_target(world_pt: Vector2) -> bool:
	# Check exits first so clicking a doorway enters cleanly
	for em in _exit_markers:
		var pos: Vector2 = em["center"]
		if pos.distance_to(world_pt) <= 32.0:
			var ex: Dictionary = em["exit"]
			if player_pos.distance_to(pos) <= 56.0:
				_trigger_exit(ex)
			else:
				auto_walk_target = pos
				auto_walk_active = true
				auto_walk_callback = func() -> void: _trigger_exit(ex)
			return true
	# Check props
	for pid in _prop_nodes.keys():
		var entry: Dictionary = _prop_nodes[pid]
		var pos: Vector2 = entry["node"].position
		if pos.distance_to(world_pt) <= 28.0:
			if player_pos.distance_to(pos) <= 58.0:
				_activate_prop(pid)
			else:
				auto_walk_target = pos
				auto_walk_active = true
				auto_walk_callback = func() -> void: _activate_prop(pid)
			return true
	# Check NPCs
	for nid in _npc_nodes.keys():
		var entry: Dictionary = _npc_nodes[nid]
		var pos: Vector2 = entry["node"].position
		if pos.distance_to(world_pt) <= 28.0:
			if player_pos.distance_to(pos) <= 58.0:
				_activate_npc(nid)
			else:
				auto_walk_target = pos
				auto_walk_active = true
				auto_walk_callback = func() -> void: _activate_npc(nid)
			return true
	return false


func _move_player(delta_vec: Vector2) -> void:
	var next_x := Vector2(player_pos.x + delta_vec.x, player_pos.y)
	if not _is_world_blocked(next_x):
		player_pos.x = next_x.x
	var next_y := Vector2(player_pos.x, player_pos.y + delta_vec.y)
	if not _is_world_blocked(next_y):
		player_pos.y = next_y.y
	_player_sprite.position = player_pos
	GameState.player_tile = _world_to_tile(player_pos)


func _find_nearest_free_pos(pos: Vector2) -> Vector2:
	if not _is_world_blocked(pos):
		return pos
	for r in range(4, 49, 4):
		for dy in [-r, 0, r]:
			for dx in [-r, 0, r]:
				if dx == 0 and dy == 0:
					continue
				var cand := pos + Vector2(float(dx), float(dy))
				if not _is_world_blocked(cand):
					return cand
	return pos


func _is_world_blocked(pos: Vector2) -> bool:
	# Foot-anchored hitbox tested against exact GBA 8x8 (16px HD) MD collision subgrid
	var hx := 6.0
	var hy := 5.0
	if sub_rows > 0 and sub_cols > 0:
		for offset: Vector2 in [Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(-hx, hy), Vector2(hx, hy)]:
			var p: Vector2 = pos + offset
			var sx := int(floor(p.x / float(sub_tile_size)))
			var sy := int(floor(p.y / float(sub_tile_size)))
			if sy < 0 or sy >= sub_rows or sx < 0 or sx >= sub_cols:
				return true
			if sub_grid[sy][sx] != 0:
				return true
		for pid in _prop_nodes.keys():
			var entry: Dictionary = _prop_nodes[pid]
			if entry["data"].get("solid", true):
				var pp: Vector2 = entry["node"].position
				if absf(pos.x - pp.x) < 14.0 and absf(pos.y - pp.y) < 12.0:
					return true
		for nid in _npc_nodes.keys():
			var np: Vector2 = _npc_nodes[nid]["node"].position
			if absf(pos.x - np.x) < 14.0 and absf(pos.y - np.y) < 12.0:
				return true
		return false
	for offset in [Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(-hx, hy), Vector2(hx, hy)]:
		var t := _world_to_tile(pos + offset)
		if _is_tile_blocked(t):
			return true
	return false


func _is_tile_blocked(t: Vector2i) -> bool:
	if t.y < 0 or t.y >= rows or t.x < 0 or t.x >= cols:
		return true
	if base_grid[t.y][t.x] != 0:
		return true
	for pid in _prop_nodes.keys():
		var entry: Dictionary = _prop_nodes[pid]
		if entry["data"].get("solid", true) and entry["tile"] == t:
			return true
	for nid in _npc_nodes.keys():
		if _npc_nodes[nid]["tile"] == t:
			return true
	return false


func _interact_nearest() -> void:
	var best_dist := 64.0
	var best_kind := ""
	var best_id := ""
	var best_exit: Dictionary = {}
	for pid in _prop_nodes.keys():
		var d := player_pos.distance_to(_prop_nodes[pid]["node"].position)
		if d < best_dist:
			best_dist = d
			best_kind = "prop"
			best_id = pid
	for nid in _npc_nodes.keys():
		var d := player_pos.distance_to(_npc_nodes[nid]["node"].position)
		if d < best_dist:
			best_dist = d
			best_kind = "npc"
			best_id = nid
	for em in _exit_markers:
		var d := player_pos.distance_to(em["center"])
		if d < best_dist:
			best_dist = d
			best_kind = "exit"
			best_exit = em["exit"]
	if best_kind == "prop":
		_activate_prop(best_id)
	elif best_kind == "npc":
		_activate_npc(best_id)
	elif best_kind == "exit":
		_trigger_exit(best_exit)


func _activate_prop(pid: String) -> void:
	if not _prop_nodes.has(pid):
		return
	var prop: Dictionary = _prop_nodes[pid]["data"]
	var kind: String = prop["kind"]
	AudioManager.play_sfx("ui_click")
	if kind == "forge":
		interact_forge.emit()
	elif kind == "shop":
		interact_shop.emit()
	elif kind == "night_talk":
		interact_night_talk.emit()
	elif kind == "heal":
		GameState.full_restore()
		refresh_hud()
		show_toast.emit("生命、魔力与全部武器耐久已完全恢复！")
	elif kind == "save":
		GameState.save_game()
		show_toast.emit("冒险进度已保存至存档水晶。")
	elif kind == "chest":
		open_chest(pid)
	elif kind == "boss":
		request_battle.emit(prop["enemy_id"], "", true, prop["flag"], prop.get("cutscene_id", ""))


func open_chest(pid: String) -> bool:
	if not _prop_nodes.has(pid):
		return false
	var prop: Dictionary = _prop_nodes[pid]["data"]
	GameState.flags["chest_%s" % pid] = true
	var g := int(prop.get("reward_gold", 0))
	GameState.gold += g
	var parts: Array[String] = []
	if g > 0:
		parts.append("%dG" % g)
	var rmats: Dictionary = prop.get("reward_materials", {})
	for mid in rmats.keys():
		var q := int(rmats[mid])
		GameState.add_material(mid, q)
		var mname: String = DataDB.materials.get(mid, {}).get("name", mid)
		parts.append("%s ×%d" % [mname, q])
	var node: Node = _prop_nodes[pid]["node"]
	node.queue_free()
	_prop_nodes.erase(pid)
	AudioManager.play_sfx("chest")
	refresh_hud()
	show_toast.emit("开启【%s】获得：%s" % [prop["name"], "、".join(parts)])
	return true


func _activate_npc(nid: String) -> void:
	if not _npc_nodes.has(nid):
		return
	var npc: Dictionary = _npc_nodes[nid]["data"]
	var lines: Array = npc.get("dialogue", [])
	show_toast.emit("%s：「%s」" % [npc["name"], "\n".join(lines)])


func _check_exits() -> void:
	if _exit_cooldown > 0.0:
		return
	for ex in room_data.get("exits", []):
		for t in ex["tiles"]:
			var tp := _tile_to_world(Vector2i(int(t[0]), int(t[1])))
			if player_pos.distance_to(tp) <= 26.0:
				_trigger_exit(ex)
				return


func _trigger_exit(ex: Dictionary) -> void:
	var req: String = ex.get("requires_flag", "")
	if req != "" and not GameState.flags.get(req, false):
		show_toast.emit("前方通道被强大的守关 Boss 封锁，请先击败守卫！")
		player_pos -= player_dir * 16.0
		_player_sprite.position = player_pos
		return
	var arr: Array = ex["arrival_tile"]
	AudioManager.play_sfx("ui_click")
	load_room(ex["target_room"], Vector2i(int(arr[0]), int(arr[1])))


func _update_roamers(delta: float) -> void:
	for rm in _roamer_list:
		if not rm["alive"]:
			continue
		rm["timer"] -= delta
		if rm["timer"] <= 0.0:
			rm["timer"] = randf_range(1.0, 2.2)
			var dirs := [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1), Vector2.ZERO]
			rm["dir"] = dirs[randi() % dirs.size()]
		var next_pos: Vector2 = rm["pos"] + rm["dir"] * 52.0 * delta
		if next_pos.distance_to(rm["home"]) <= 96.0 and not _is_world_blocked(next_pos):
			rm["pos"] = next_pos
			rm["node"].position = next_pos
		else:
			rm["dir"] = -rm["dir"]

		if grace_timer <= 0.0 and player_pos.distance_to(rm["pos"]) <= 26.0:
			var pool: Array = rm["enemies"]
			var eid: String = pool[randi() % pool.size()]
			request_battle.emit(eid, rm["id"], false, "", "")
			return


func on_battle_finished(roamer_id: String, boss_flag: String, victory: bool) -> void:
	grace_timer = 2.2
	if victory and roamer_id != "":
		for rm in _roamer_list:
			if rm["id"] == roamer_id and rm["alive"]:
				rm["alive"] = false
				rm["node"].queue_free()
				break
	if victory and boss_flag != "":
		GameState.flags[boss_flag] = true
		for pid in _prop_nodes.keys():
			if _prop_nodes[pid]["data"].get("flag", "") == boss_flag:
				_prop_nodes[pid]["node"].queue_free()
				_prop_nodes.erase(pid)
				break
	refresh_hud()


func set_cutscene_actors(actors: Array, highlight_actor_id: String = "") -> void:
	for c in _cutscene_root.get_children():
		c.queue_free()
	if actors.is_empty():
		_player_sprite.visible = true
		if _hud_root != null:
			_hud_root.visible = true
		return
	_player_sprite.visible = false
	if _hud_root != null:
		_hud_root.visible = false
	for a in actors:
		var spr := Sprite2D.new()
		var spath: String = GameState.get_hero_walk_sprite() if a["id"] == "hero" else str(a["sprite"])
		spr.texture = _load_tex(spath)
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.offset = Vector2(0, -24)
		var is_hl: bool = (a["id"] == highlight_actor_id)
		spr.scale = Vector2(1.48, 1.48) if is_hl else Vector2(1.36, 1.36)
		spr.modulate = Color(1.12, 1.08, 0.92, 1.0) if is_hl else Color(0.76, 0.76, 0.84, 1.0)
		spr.position = _tile_to_world(Vector2i(int(a["tile"][0]), int(a["tile"][1])))
		_cutscene_root.add_child(spr)


func _draw_joystick() -> void:
	if not joy_active:
		return
	_joy_canvas.draw_circle(joy_origin, 54.0, Color(0.06, 0.05, 0.09, 0.45))
	_joy_canvas.draw_arc(joy_origin, 54.0, 0.0, TAU, 32, UIStyle.GOLD_BORDER, 2.0)
	_joy_canvas.draw_circle(joy_origin + joy_vec * 44.0, 20.0, Color(0.92, 0.78, 0.44, 0.82))


func set_active_visibility(v: bool) -> void:
	visible = v
	if _hud_layer != null:
		_hud_layer.visible = v


func _tile_to_world(t: Vector2i) -> Vector2:
	return Vector2((t.x + 0.5) * tile_size, (t.y + 0.5) * tile_size)


func _world_to_tile(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / tile_size)), int(floor(pos.y / tile_size)))


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path)
	return null
