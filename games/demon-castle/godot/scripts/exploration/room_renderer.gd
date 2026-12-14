extends RefCounted

# Room renderer: builds the world stage, room background/map frame, world
# markers/props and the follow camera.  Purely presentational; it reads and
# writes the exploration node's rendering state through thin accessors.

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const EXPLORATION_HUD = preload("res://scripts/exploration/exploration_hud.gd")

# Original scene art: 17 guide, 18 healer, 19 merchant, 20 quest/magic.
# Swap indexed wing, hair and dress shades, not the entire RGBA sprite. A
# multiplicative tint on the green sheet darkens the wings and muddies skin.
const GUIDE_SHADES := [0x141f55, 0xa76bfe, 0xd4c6ff, 0x1f29d7, 0x868ef5, 0x647ccb]
const HEALER_SHADES := [0x0b2a1a, 0x77dca5, 0xc7f1ed, 0x29a270, 0x85dbb7, 0x5eaa7f]
const FAIRY_PALETTES := {
	17: [0x162053, 0x2468ff, 0xb6f9ff, 0x214bde, 0x98dbff, 0x3e98ff],
	18: [0x083124, 0x35df86, 0xcaffdf, 0x159454, 0x8affa7, 0x48c984],
	19: [0x562116, 0xff8c18, 0xffefae, 0xde5f0d, 0xffce57, 0xffaa26],
	20: [0x550b2a, 0xff3652, 0xffd7d5, 0xdb1338, 0xff8297, 0xfe4568],
}
const FAIRY_FRAMES := [Rect2(0, 60, 18, 30), Rect2(18, 60, 18, 30)]
var _fairy_textures: Dictionary = {}
var exp


func _init(host) -> void:
	exp = host


func _build_world() -> void:
	exp._backdrop_fill = ColorRect.new()
	exp._backdrop_fill.name = "StageBackdrop"
	exp._backdrop_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	exp._backdrop_fill.color = Color(0.035, 0.032, 0.055, 1.0)
	exp._backdrop_fill.position = Vector2(-2400.0, -2400.0)
	exp._backdrop_fill.size = Vector2(9600.0, 9600.0)
	exp._backdrop_fill.z_index = -30
	exp.add_child(exp._backdrop_fill)

	exp._fallback_map = ColorRect.new()
	exp._fallback_map.name = "MapFallback"
	exp._fallback_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	exp._fallback_map.color = UIStyle.PARCHMENT
	exp._fallback_map.z_index = -20
	exp.add_child(exp._fallback_map)

	exp._map_frame = Line2D.new()
	exp._map_frame.name = "MapFrame"
	exp._map_frame.width = 3.0
	exp._map_frame.default_color = Color(UIStyle.GOLD, 0.42)
	exp._map_frame.closed = true
	exp._map_frame.z_index = -5
	exp.add_child(exp._map_frame)

	exp._room_sprite = Sprite2D.new()
	exp._room_sprite.name = "RoomBackground"
	exp._room_sprite.centered = false
	exp._room_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	exp._room_sprite.z_index = -10
	exp.add_child(exp._room_sprite)

	exp._marker_layer = Node2D.new()
	exp._marker_layer.name = "RoomMarkers"
	exp._marker_layer.z_index = 4
	exp.add_child(exp._marker_layer)

	exp._roam_layer = Node2D.new()
	exp._roam_layer.name = "RoamMonsters"
	exp._roam_layer.z_index = 5
	exp.add_child(exp._roam_layer)

	exp._boss_marker = Node2D.new()
	exp._boss_marker.name = "BossMarker"
	exp._boss_marker.visible = false
	exp._boss_marker.z_index = 5
	exp._marker_layer.add_child(exp._boss_marker)
	exp._boss_aura = _make_ellipse(30.0, 12.0, Color(0.75, 0.14, 0.22, 0.42))
	exp._boss_aura.position = Vector2(0.0, 18.0)
	exp._boss_marker.add_child(exp._boss_aura)
	var boss_shadow := _make_ellipse(24.0, 9.0, Color(0.0, 0.0, 0.0, 0.52))
	boss_shadow.position = Vector2(0.0, 18.0)
	exp._boss_marker.add_child(boss_shadow)
	exp._boss_sprite = Sprite2D.new()
	exp._boss_sprite.name = "BossSprite"
	exp._boss_sprite.centered = true
	exp._boss_sprite.position = Vector2(0.0, -24.0)
	exp._boss_marker.add_child(exp._boss_sprite)

	exp._player = Node2D.new()
	exp._player.name = "Player"
	exp._player.z_index = 6
	exp.add_child(exp._player)

	var shadow := Polygon2D.new()
	shadow.name = "PlayerShadow"
	shadow.color = Color(0, 0, 0, 0.38)
	var shadow_points := PackedVector2Array()
	for index in range(24):
		var angle := TAU * float(index) / 24.0
		shadow_points.append(Vector2(cos(angle) * 22.0, 21.0 + sin(angle) * 7.0))
	shadow.polygon = shadow_points
	exp._player.add_child(shadow)

	exp._player_sprite = Sprite2D.new()
	exp._player_sprite.name = "WalkSheet"
	exp._player_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	exp._player_sprite.hframes = 3
	exp._player_sprite.vframes = 4
	exp._player_sprite.frame = 7
	exp._player.add_child(exp._player_sprite)

	exp._player_fallback = UIStyle.make_label("旅人", 16, UIStyle.TEXT)
	exp._player_fallback.position = Vector2(-34, -72)
	exp._player_fallback.size = Vector2(68, 56)
	exp._player_fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	exp._player_fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	exp._player_fallback.add_theme_font_override("font", UIStyle.get_ui_font())
	exp._player_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	exp._player_fallback.visible = false
	exp._player.add_child(exp._player_fallback)

	exp._camera = Camera2D.new()
	exp._camera.name = "FollowCamera"
	exp._camera.enabled = true
	exp._camera.position_smoothing_enabled = true
	exp._camera.position_smoothing_speed = 9.0
	exp._camera.limit_smoothed = true
	exp.add_child(exp._camera)
	exp._camera.make_current()

	exp._hud = EXPLORATION_HUD.new()
	exp._hud.name = "ExplorationHUD"
	exp.add_child(exp._hud)
	exp._hud.move_pressed.connect(exp._try_step)
	exp._hud.menu_pressed.connect(exp._open_menu)
	exp._hud.message_closed.connect(exp._on_message_closed)
	exp._hud.virtual_stick_cancelled.connect(exp._cancel_virtual_stick)


func _rebuild_room(room_id: String, target_tile: Vector2i, direction: String, preserve_roamers: bool = false) -> void:
	var room_data: Dictionary = DataDB.room(room_id)
	if room_data.is_empty():
		return
	exp.room = room_data
	exp.current_room_id = room_id
	exp.tile_size = maxi(int(exp.room.get("tile_size", 64)), 1)
	exp.player_tile = exp._resolve_arrival_tile(room_id, target_tile, "")
	exp.player_direction = exp._normalize_direction(direction)
	var map_width = maxi(int(exp.room.get("width", 1)), 1) * exp.tile_size
	var map_height = maxi(int(exp.room.get("height", 1)), 1) * exp.tile_size
	var map_size := Vector2(float(map_width), float(map_height))

	var area: Dictionary = DataDB.areas.get(str(exp.room.get("area", "")), {})
	var accent_value := str(area.get("accent", "#d9b36a"))
	var accent := Color.from_string(accent_value, UIStyle.GOLD_BRIGHT)
	exp._fallback_map.position = Vector2.ZERO
	exp._fallback_map.size = map_size
	exp._fallback_map.color = UIStyle.PARCHMENT_LIGHT.lerp(accent, 0.16)

	var background_path = str(exp.room.get("background", ""))
	var background_texture: Texture2D = null
	if not background_path.is_empty() and ResourceLoader.exists(background_path):
		var loaded: Resource = load(background_path)
		if loaded is Texture2D:
			background_texture = loaded
	exp._room_sprite.texture = background_texture
	exp._room_sprite.position = Vector2.ZERO
	exp._room_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	_rebuild_markers()
	if preserve_roamers:
		exp._remove_triggered_roam_monster()
	else:
		exp._spawn_roam_monsters()
	exp._update_player_texture()
	exp._player.position = exp._tile_center(exp.player_tile)
	exp._walk_row = exp._walk_row_for_direction(exp.player_direction)
	exp._set_walk_column(1)
	_configure_camera(map_width, map_height)
	exp._hud.refresh_world_hud(exp.room)


func _configure_camera(map_width: int, map_height: int) -> void:
	var viewport_size = exp.get_viewport_rect().size
	exp._camera.zoom = Vector2.ONE
	if float(map_width) < viewport_size.x:
		var pad_x := int(round((viewport_size.x - float(map_width)) * 0.5))
		exp._camera.limit_left = -pad_x
		exp._camera.limit_right = map_width + pad_x
	else:
		exp._camera.limit_left = 0
		exp._camera.limit_right = map_width
	if float(map_height) < viewport_size.y:
		var pad_y := int(round((viewport_size.y - float(map_height)) * 0.5))
		exp._camera.limit_top = -pad_y
		exp._camera.limit_bottom = map_height + pad_y
	else:
		exp._camera.limit_top = 0
		exp._camera.limit_bottom = map_height
	if exp._map_frame != null:
		exp._map_frame.points = PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(float(map_width), 0.0),
			Vector2(float(map_width), float(map_height)),
			Vector2(0.0, float(map_height)),
		])
	exp._camera.position = exp._player.position
	exp._camera.reset_smoothing()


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
	exp._animated_props.clear()
	for child in exp._marker_layer.get_children():
		if child == exp._boss_marker:
			continue
		child.queue_free()
	var interactables_value: Variant = exp.room.get("interactables", [])
	if interactables_value is Array:
		var interactables: Array = interactables_value
		for idx in range(interactables.size()):
			var raw_interactable: Variant = interactables[idx]
			if not (raw_interactable is Dictionary):
				continue
			var interactable: Dictionary = raw_interactable
			var type_value := str(interactable.get("type", ""))
			if type_value == "npc":
				var active := DataDB.npc_active(exp.current_room_id, interactable)
				if interactable.has("chest") and (active or DataDB.chest_opened(interactable)):
					type_value = "chest"
				elif not active:
					continue
			if type_value == "search" or interactable.get("chest", {}).get("hidden", false):
				continue
			if type_value == "battle":
				var battle_flag := str(interactable.get("flag", ""))
				if not battle_flag.is_empty() and bool(GameState.flags.get(battle_flag, false)):
					continue
			var marker_tile = exp._tile_from_array(interactable.get("tile", []), Vector2i(-1, -1))
			if marker_tile.x < 0:
				continue
			_add_world_prop(marker_tile, type_value, interactable, float(idx) * 1.1)
	_rebuild_lock_markers()
	exp._update_boss_marker()


func _rebuild_lock_markers() -> void:
	for raw in exp.room.get("exits", []):
		var portal: Dictionary = exp._resolve_original_portal(raw)
		var lock: Dictionary = portal.get("unlock", {})
		var flag := str(lock.get("flag", ""))
		if not flag.begins_with("door-") or exp._door_is_open(lock):
			continue
		var kind := flag.get_slice("-", 1)
		if kind not in ["wood", "iron", "magic"] or portal.get("direction") != "north":
			continue
		var tile: Vector2i = exp._tile_from_array(portal["tile"], Vector2i.ZERO)
		var door := LockedDoor.new()
		door.name = flag
		door.position = exp._tile_center(tile) - Vector2(32, 32)
		door.kind = kind
		door.width = 64 * maxi(1, portal.get("tiles", []).size())
		# The bell corridor has a shorter arch than the other north doors.
		door.height = 64 if flag == "door-magic-7" else 128
		exp._marker_layer.add_child(door)


func _fairy_texture(art: int) -> Texture2D:
	if _fairy_textures.has(art):
		return _fairy_textures[art]
	var guide := art == 17
	var path := "res://assets/characters/npc/fairy_guide.png" if guide else "res://assets/characters/npc/fairy_heal.png"
	if not ResourceLoader.exists(path):
		return null
	var sheet := (load(path) as Texture2D).get_image()
	var shades: Array = FAIRY_PALETTES[art]
	var indexed := GUIDE_SHADES if guide else HEALER_SHADES
	var palette := {}
	for i in indexed.size():
		palette[indexed[i]] = Color.hex((int(shades[i]) << 8) | 0xff)
	for y in range(60, 90):
		for x in sheet.get_width():
			var pixel := sheet.get_pixel(x, y)
			if pixel.a > 0.0:
				var key := pixel.to_rgba32() >> 8
				if palette.has(key):
					sheet.set_pixel(x, y, palette[key])
	var texture := ImageTexture.create_from_image(sheet)
	_fairy_textures[art] = texture
	return texture


func _add_fairy(root: Node2D, art: int, phase: float, base_y: float = -14.0) -> void:
	var fairy := Sprite2D.new()
	fairy.name = "Fairy%d" % art
	fairy.texture = _fairy_texture(art)
	fairy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fairy.region_enabled = true
	fairy.region_rect = FAIRY_FRAMES[0]
	fairy.position.y = base_y
	fairy.scale = Vector2(3.0, 3.0)
	var shadow := _make_ellipse(17.0, 5.0, Color(0.02, 0.01, 0.07, 0.45))
	shadow.position.y = base_y + 30.0
	root.add_child(shadow)
	root.add_child(fairy)
	exp._animated_props.append({
		"node": fairy, "base_y": base_y, "amp": 3.0, "speed": 3.4, "phase": phase,
		"anim_frames": FAIRY_FRAMES, "anim_fps": 4.5,
	})


func _add_world_prop(tile: Vector2i, type_value: String, data: Dictionary, phase: float) -> void:
	var art := int(data.get("visual_art", data.get("art", 0)))
	var service := str(data.get("service", ""))
	if type_value == "npc" and art in [30, 42] and service in ["task", "gift"]:
		return # Invisible scenery hotspots have no world sprite.
	var prop_root := Node2D.new()
	prop_root.position = exp._tile_center(exp._tile_from_array(data.get("visual_tile", []), tile))
	exp._marker_layer.add_child(prop_root)
	match type_value:
		"npc":
			if FAIRY_PALETTES.has(art):
				_add_fairy(prop_root, art, phase)
			else:
				var light := _make_diamond(12.0 if service == "heal" else 9.0, Color("bde2f7"))
				light.position.y = -12
				prop_root.add_child(light)
		"heal_npc":
			_add_fairy(prop_root, 17 if data.get("sprite") == "fairy_guide" else 18, phase)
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
				exp._animated_props.append({"node": spark, "base_y": m_off_y - 10.0, "amp": 3.5, "speed": 2.8, "phase": phase})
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
					exp._animated_props.append({"node": shrine_sprite, "base_y": -24.0, "amp": 2.5, "speed": 2.4, "phase": phase})
				else:
					var crystal := _make_diamond(20.0, UIStyle.STEEL_SOFT)
					crystal.position = Vector2(0.0, -14.0)
					prop_root.add_child(crystal)
					exp._animated_props.append({"node": crystal, "base_y": -14.0, "amp": 3.5, "speed": 2.8, "phase": phase})
		"shop":
			if str(data.get("sprite", "")).begins_with("fairy_"):
				_add_fairy(prop_root, 19, phase, float(data.get("visual_offset_y", -14.0)))
			else:
				var glow := _make_ellipse(26.0, 10.0, Color(0.92, 0.76, 0.42, 0.36))
				glow.position = Vector2(0.0, 17.0)
				prop_root.add_child(glow)
				var lantern := Node2D.new()
				lantern.position = Vector2(0.0, -14.0)
				prop_root.add_child(lantern)
				lantern.add_child(_make_diamond(16.0, Color(0.95, 0.78, 0.38, 0.92)))
				lantern.add_child(_make_diamond(9.0, Color(1.0, 0.96, 0.80, 0.98)))
				exp._animated_props.append({"node": lantern, "base_y": -14.0, "amp": 3.0, "speed": 2.4, "phase": phase})
		"synthesis":
			var forge_ring := _make_ellipse(28.0, 11.0, Color(0.98, 0.72, 0.28, 0.46))
			forge_ring.position = Vector2(0.0, 18.0)
			prop_root.add_child(forge_ring)
			var forge_core := _make_diamond(16.0, Color(1.0, 0.88, 0.52, 0.96))
			forge_core.position = Vector2(0.0, -14.0)
			prop_root.add_child(forge_core)
			exp._animated_props.append({"node": forge_core, "base_y": -14.0, "amp": 3.0, "speed": 2.6, "phase": phase})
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
				exp._animated_props.append({"node": core, "base_y": -4.0, "amp": 2.5, "speed": 3.2, "phase": phase})
		"battle":
			var foe_encounter: Dictionary = DataDB.encounters.get(str(data.get("encounter", "")), {})
			var foe_enemies: Variant = foe_encounter.get("enemies", [])
			var foe_id := ""
			if foe_enemies is Array and not (foe_enemies as Array).is_empty():
				foe_id = str((foe_enemies as Array)[0])
			var foe_aura := _make_ellipse(30.0, 12.0, Color(0.78, 0.16, 0.24, 0.40))
			foe_aura.position = Vector2(0.0, 18.0)
			prop_root.add_child(foe_aura)
			var foe_shadow := _make_ellipse(24.0, 8.0, Color(0.0, 0.0, 0.0, 0.48))
			foe_shadow.position = Vector2(0.0, 18.0)
			prop_root.add_child(foe_shadow)
			var foe_art := DataDB.enemy_art(foe_id) if not foe_id.is_empty() else ""
			if not foe_art.is_empty() and ResourceLoader.exists(foe_art):
				var foe_tex: Texture2D = load(foe_art)
				if foe_tex != null:
					var foe := Sprite2D.new()
					foe.texture = foe_tex
					foe.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
					var foe_h := float(maxi(foe_tex.get_height(), 1))
					var foe_scale := clampf(104.0 / foe_h, 0.14, 1.8)
					foe.scale = Vector2(foe_scale, foe_scale)
					foe.position = Vector2(0.0, -24.0)
					prop_root.add_child(foe)
					exp._animated_props.append({"node": foe, "base_y": -24.0, "amp": 3.0, "speed": 2.6, "phase": phase})
			else:
				var foe_marker := _make_diamond(18.0, Color(0.86, 0.30, 0.36, 0.95))
				foe_marker.position = Vector2(0.0, -14.0)
				prop_root.add_child(foe_marker)
				exp._animated_props.append({"node": foe_marker, "base_y": -14.0, "amp": 3.5, "speed": 2.8, "phase": phase})
		"chest":
			_render_chest(prop_root, data, phase)
		_:
			var glint := _make_diamond(9.0, Color(0.98, 0.90, 0.62, 0.80))
			glint.position = Vector2(0.0, -8.0)
			prop_root.add_child(glint)
			exp._animated_props.append({"node": glint, "base_y": -8.0, "amp": 2.5, "speed": 3.0, "phase": phase})


func _render_chest(prop_root: Node2D, data: Dictionary, phase: float) -> void:
	var chest_value: Variant = data.get("chest", {})
	var chest_data: Dictionary = chest_value if chest_value is Dictionary else {}
	var opened := DataDB.chest_opened(data)
	var variant := str(chest_data.get("variant", "1"))
	var sprite_path := "res://assets/props/chest_open.png" if opened else "res://assets/props/chest_closed_%s.png" % variant
	if not ResourceLoader.exists(sprite_path):
		sprite_path = "res://assets/props/chest_closed_1.png"

	var glow := _make_ellipse(24.0, 9.0, Color(0.98, 0.82, 0.36, 0.30))
	glow.position = Vector2(0.0, 14.0)
	prop_root.add_child(glow)
	var shadow := _make_ellipse(20.0, 7.0, Color(0.0, 0.0, 0.0, 0.45))
	shadow.position = Vector2(0.0, 14.0)
	prop_root.add_child(shadow)

	var chest := Node2D.new()
	chest.position = Vector2(0.0, -6.0)
	prop_root.add_child(chest)
	var sprite := Sprite2D.new()
	sprite.texture = load(sprite_path)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.centered = true
	chest.add_child(sprite)
	exp._animated_props.append({"node": chest, "base_y": -6.0, "amp": 1.6, "speed": 2.4, "phase": phase})



# The room backgrounds bake in an empty arch. Fill only its recessed
# opening, leaving the frame and threshold intact until the lock is opened.
class LockedDoor extends Node2D:
	var kind: String
	var width: int
	var height: int

	func _draw() -> void:
		var plank: Color = {"wood": Color("8f4c29"), "iron": Color("526482"), "magic": Color("61499c")}[kind]
		var trim := Color("91ebff") if kind == "magic" else Color("e5b95c")
		var edge := Color("241826")
		draw_rect(Rect2(0, -height, width, height), edge)
		for x in range(0, width, 16):
			draw_rect(Rect2(x + 2, 2 - height, 14, height - 4), plank.darkened(0.12 if x % 32 else 0.0))
			draw_rect(Rect2(x + 2, 4 - height, 2, height - 8), plank.lightened(0.22))
			draw_rect(Rect2(x + 12, 4 - height, 4, height - 8), plank.darkened(0.32))
		for y in [12 - height, -20]:
			draw_rect(Rect2(0, y - 2, width, 12), edge)
			draw_rect(Rect2(0, y, width, 8), Color("52445a"))
			draw_rect(Rect2(0, y, width, 2), Color("998c96"))
			for x in range(6, width, 16):
				draw_rect(Rect2(x, y + 2, 4, 4), trim)
		var center := Vector2(width, -height) * 0.5
		draw_rect(Rect2(center - Vector2(12, 12), Vector2(24, 24)), edge)
		draw_rect(Rect2(center - Vector2(10, 10), Vector2(20, 20)), trim.darkened(0.3))
		draw_rect(Rect2(center - Vector2(8, 8), Vector2(16, 16)), trim)
		draw_rect(Rect2(center - Vector2(4, 6), Vector2(8, 8)), edge)
		draw_rect(Rect2(center - Vector2(2, 0), Vector2(4, 6)), edge)
