extends Node

var data: Dictionary = {}
var rooms_walk: Dictionary = {}
var original_chests: Dictionary = {}
var characters: Dictionary = {}
var character_order: Array = []
var equipment: Dictionary = {}
var items: Dictionary = {}
var skills: Dictionary = {}
var enemies: Dictionary = {}
var encounters: Dictionary = {}
var areas: Dictionary = {}
var story: Dictionary = {}
var original_services: Dictionary = {}
var missions: Dictionary = {}
var character_animations: Dictionary = {}
var enemy_animations: Dictionary = {}


func _ready() -> void:
	data = _load_json("res://data/game_data.json")
	rooms_walk = _load_json("res://data/rooms_walk.json").get("rooms", {})
	characters = data.get("characters", {})
	character_order = data.get("characterOrder", [])
	equipment = data.get("equipment", {})
	items = data.get("items", {})
	skills = data.get("skills", {})
	enemies = data.get("enemies", {})
	encounters = data.get("encounters", {})
	areas = data.get("areas", {})
	story = data.get("story", {})
	original_services = _load_json("res://data/original_services.json")
	if FileAccess.file_exists("res://data/missions.json"):
		missions = _load_json("res://data/missions.json").get("missions", {})
	if FileAccess.file_exists("res://data/original_chests.json"):
		original_chests = _load_json("res://data/original_chests.json")
	character_animations = _load_json("res://assets/characters/animations.json")
	enemy_animations = _load_json("res://assets/enemies/animations.json")
	_apply_original_service_interactables()
	_apply_original_chest_interactables()
	_ensure_input_actions()


func _load_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not load JSON: " + path)
		return {}
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	push_error("Invalid JSON dictionary: " + path)
	return {}


func room(room_id: String) -> Dictionary:
	return rooms_walk.get(room_id, {})


func room_display_name(room_id: String) -> String:
	var room_data: Dictionary = room(room_id)
	var original := str(room_data.get("original_name", "")).strip_edges()
	if not original.is_empty():
		return original
	return str(room_data.get("name", room_id))


func mission(mission_id: String) -> Dictionary:
	var missions_value: Variant = missions.get(mission_id, {}) if missions is Dictionary else {}
	return missions_value if missions_value is Dictionary else {}


func battle_map_background(map_id: int) -> String:
	if map_id <= 0:
		return ""
	var path := "res://assets/backgrounds/battle-%d.webp" % map_id
	if ResourceLoader.exists(path):
		return path
	return ""


func service_room(room_id: String) -> Dictionary:
	var rooms_value: Variant = original_services.get("rooms", {})
	if not (rooms_value is Dictionary):
		return {}
	var service_rooms: Dictionary = rooms_value
	var room_value: Variant = service_rooms.get(room_id, {})
	if room_value is Dictionary:
		var service_room_data: Dictionary = room_value
		return service_room_data
	return {}


func shop_scene_for_room(room_id: String) -> int:
	var room_data: Dictionary = room(room_id)
	var variants_value: Variant = room_data.get("shop_variants", [])
	if not (variants_value is Array):
		return -1
	for raw_variant in variants_value:
		if not (raw_variant is Dictionary):
			continue
		var variant: Dictionary = raw_variant
		var requirement_value: Variant = variant.get("requires", {})
		var requirement: Dictionary = requirement_value if requirement_value is Dictionary else {}
		if bool(GameState.meets_requirement(requirement).get("ok", false)):
			return int(variant.get("scene", -1))
	return -1


func shop_stock_for_room(room_id: String, scene_id: int = -1) -> Dictionary:
	var service_rooms: Dictionary = service_room(room_id)
	if service_rooms.is_empty():
		return {}
	var shop_refs_value: Variant = service_rooms.get("shop_refs", [])
	if scene_id > 0:
		var by_scene_value: Variant = service_rooms.get("shop_refs_by_scene", {})
		if by_scene_value is Dictionary:
			var by_scene: Dictionary = by_scene_value
			var scene_refs: Variant = by_scene.get(str(scene_id), [])
			if scene_refs is Array and not (scene_refs as Array).is_empty():
				shop_refs_value = scene_refs
	if not (shop_refs_value is Array):
		return {}
	var shops_value: Variant = original_services.get("shops", {})
	if not (shops_value is Dictionary):
		return {}
	var shops: Dictionary = shops_value
	var item_entries: Array = []
	var equipment_entries: Array = []
	var seen: Dictionary = {}
	var original_stock_count := 0
	var item_ids: Array = []
	var equipment_ids: Array = []
	for raw_shop_id in shop_refs_value:
		var shop_id := str(raw_shop_id)
		var shop_value: Variant = shops.get(shop_id, {})
		if not (shop_value is Dictionary):
			continue
		var shop: Dictionary = shop_value
		var stock_value: Variant = shop.get("stock", [])
		if not (stock_value is Array):
			continue
		var stock: Array = stock_value
		for raw_entry in stock:
			if not (raw_entry is Dictionary):
				continue
			var entry: Dictionary = raw_entry
			original_stock_count += 1
			var resolved := _resolve_original_item(entry.get("original_item_id", ""))
			if resolved.is_empty():
				continue
			var target_id := str(resolved.get("target_id", ""))
			var kind := str(resolved.get("kind", ""))
			var unique_key := kind + ":" + target_id
			if seen.has(unique_key):
				continue
			seen[unique_key] = true
			var resolved_entry := {
				"target_id": target_id,
				"kind": kind,
				"price": maxi(int(entry.get("price", 0)), 0),
				"original_item_id": int(entry.get("original_item_id", 0)),
				"mapping_confidence": str(resolved.get("confidence", "")),
			}
			if kind == "equipment":
				equipment_entries.append(resolved_entry)
				equipment_ids.append(target_id)
			else:
				item_entries.append(resolved_entry)
				item_ids.append(target_id)
	if item_entries.is_empty() and equipment_entries.is_empty():
		return {}
	return {
		"items": item_ids,
		"equipment": equipment_ids,
		"item_entries": item_entries,
		"equipment_entries": equipment_entries,
		"source": "original_services",
		"original_stock_count": original_stock_count,
		"resolved_stock_count": item_entries.size() + equipment_entries.size(),
	}


func shop_price_for_room(room_id: String, kind: String, target_id: String, scene_id: int = -1) -> int:
	var stock := shop_stock_for_room(room_id, scene_id)
	if stock.is_empty():
		return -1
	var entries_key := "equipment_entries" if kind == "equipment" else "item_entries"
	var entries_value: Variant = stock.get(entries_key, [])
	if not (entries_value is Array):
		return -1
	var entries: Array = entries_value
	for raw_entry in entries:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		if str(entry.get("target_id", "")) == target_id:
			return maxi(int(entry.get("price", 0)), 0)
	return -1


func prayers_for_room(room_id: String) -> Array:
	var service_rooms := service_room(room_id)
	if service_rooms.is_empty():
		return []
	var prayer_refs_value: Variant = service_rooms.get("prayer_refs", [])
	if not (prayer_refs_value is Array):
		return []
	var prayers_value: Variant = original_services.get("prayers", {})
	if not (prayers_value is Dictionary):
		return []
	var prayers: Dictionary = prayers_value
	var result: Array = []
	for raw_prayer_id in prayer_refs_value:
		var prayer_id := str(raw_prayer_id)
		var prayer_value: Variant = prayers.get(prayer_id, {})
		if not (prayer_value is Dictionary):
			continue
		var prayer: Dictionary = prayer_value.duplicate(true)
		prayer["id"] = prayer_id
		result.append(prayer)
	return result


func original_item_target(original_item_id: Variant) -> Dictionary:
	return _resolve_original_item(original_item_id)


func _apply_original_service_interactables() -> void:
	var service_rooms_value: Variant = original_services.get("rooms", {})
	if not (service_rooms_value is Dictionary):
		return
	var service_rooms: Dictionary = service_rooms_value
	for raw_room_id in service_rooms.keys():
		var room_id := str(raw_room_id)
		var service_room_value: Variant = service_rooms.get(raw_room_id, {})
		if not (service_room_value is Dictionary):
			continue
		var service_room_data: Dictionary = service_room_value
		var injected_value: Variant = service_room_data.get("shop_interactables", [])
		if not (injected_value is Array):
			continue
		var injected: Array = injected_value
		if injected.is_empty():
			continue
		var room_value: Variant = rooms_walk.get(room_id, {})
		if not (room_value is Dictionary):
			continue
		var room_data: Dictionary = room_value
		var interactables_value: Variant = room_data.get("interactables", [])
		var interactables: Array = []
		if interactables_value is Array:
			interactables = interactables_value
		for raw_injected in injected:
			if not (raw_injected is Dictionary):
				continue
			var injected_data: Dictionary = raw_injected
			var tile_value: Variant = injected_data.get("tile", [])
			if not (tile_value is Array):
				continue
			var tile: Array = tile_value
			if tile.size() < 2:
				continue
			var exists := false
			for raw_interactable in interactables:
				if not (raw_interactable is Dictionary):
					continue
				var interactable: Dictionary = raw_interactable
				if str(interactable.get("type", "")) != "shop":
					continue
				var existing_tile_value: Variant = interactable.get("tile", [])
				if not (existing_tile_value is Array):
					continue
				var existing_tile: Array = existing_tile_value
				if (
					existing_tile.size() >= 2
					and int(existing_tile[0]) == int(tile[0])
					and int(existing_tile[1]) == int(tile[1])
				):
					exists = true
					break
			if exists:
				continue
			interactables.append({
				"type": "shop",
				"tile": [int(tile[0]), int(tile[1])],
				"label": str(injected_data.get("label", "原版商店")),
				"source": "original_services",
			})
		room_data["interactables"] = interactables
		rooms_walk[room_id] = room_data


func _apply_original_chest_interactables() -> void:
	## Inject original-faithful chests as `chest` interactables.  A source-game
	## chest is a closed sprite sitting on top of the opened-chest map tile; the
	## remake baked the opened tile into the background but never placed the
	## closed sprite.  These interactables restore that layer.
	var chests_value: Variant = original_chests.get("rooms", {})
	if not (chests_value is Dictionary):
		return
	var chest_rooms: Dictionary = chests_value
	for raw_room_id in chest_rooms.keys():
		var room_id := str(raw_room_id)
		var room_value: Variant = rooms_walk.get(room_id, {})
		if not (room_value is Dictionary):
			continue
		var room_data: Dictionary = room_value
		var list_value: Variant = chest_rooms.get(raw_room_id, [])
		if not (list_value is Array):
			continue
		var chests: Array = list_value
		var interactables_value: Variant = room_data.get("interactables", [])
		var interactables: Array = []
		if interactables_value is Array:
			interactables = interactables_value
		for raw_chest in chests:
			if not (raw_chest is Dictionary):
				continue
			var chest: Dictionary = raw_chest
			var tile_value: Variant = chest.get("tile", [])
			if not (tile_value is Array) or (tile_value as Array).size() < 2:
				continue
			var tile: Array = tile_value
			# Do not stack a chest on an interactable that already occupies the
			# tile (e.g. the two final time-gate chests already have search
			# points).  Those keep their existing presentation.
			var occupied := false
			for raw_other in interactables:
				if not (raw_other is Dictionary):
					continue
				var other_tile_value: Variant = raw_other.get("tile", [])
				if not (other_tile_value is Array):
					continue
				var other_tile: Array = other_tile_value
				if (
					other_tile.size() >= 2
					and int(other_tile[0]) == int(tile[0])
					and int(other_tile[1]) == int(tile[1])
				):
					occupied = true
					break
			if occupied:
				continue
			interactables.append({
				"type": "chest",
				"tile": [int(tile[0]), int(tile[1])],
				"chest": chest.duplicate(true),
				"source": "original_scene_events",
			})
		room_data["interactables"] = interactables
		rooms_walk[room_id] = room_data


func _resolve_original_item(original_item_id: Variant) -> Dictionary:
	var normalized_id := int(original_item_id)
	if normalized_id <= 0:
		return {}
	var map_value: Variant = original_services.get("original_item_map", {})
	if map_value is Dictionary:
		var item_map: Dictionary = map_value
		var mapping_value: Variant = item_map.get(str(normalized_id), {})
		if mapping_value is Dictionary:
			var mapping: Dictionary = mapping_value
			var target_id := str(mapping.get("target_id", ""))
			var kind := str(mapping.get("kind", "item"))
			if not target_id.is_empty():
				if kind == "equipment":
					if equipment.has(target_id):
						return {
							"target_id": target_id,
							"kind": kind,
							"confidence": str(mapping.get("confidence", "")),
						}
				elif items.has(target_id):
					return {
						"target_id": target_id,
						"kind": kind,
						"confidence": str(mapping.get("confidence", "")),
					}
	# Fall back to data derived from game_data.json when no explicit mapping applies.
	var derived_item_id := "orig-item-%d" % normalized_id
	if items.has(derived_item_id):
		return {
			"target_id": derived_item_id,
			"kind": "item",
			"confidence": "derived",
		}
	for raw_equipment_id in equipment.keys():
		var equipment_value: Variant = equipment.get(raw_equipment_id, {})
		if not (equipment_value is Dictionary):
			continue
		var equipment_data: Dictionary = equipment_value
		if int(equipment_data.get("originalItemId", 0)) != normalized_id:
			continue
		var equipment_id := str(raw_equipment_id)
		if equipment.has(equipment_id):
			return {
				"target_id": equipment_id,
				"kind": "equipment",
				"confidence": "derived",
			}
	return {}


func battle_background(area_id: String) -> String:
	for ext in ["webp", "png"]:
		var path := "res://assets/backgrounds/%s.%s" % [area_id, ext]
		if ResourceLoader.exists(path):
			return path
	for ext in ["webp", "png"]:
		var fallback := "res://assets/backgrounds/gate.%s" % ext
		if ResourceLoader.exists(fallback):
			return fallback
	return "res://assets/backgrounds/gate.webp"


func character_battle_frames(character_id: String) -> Dictionary:
	return character_animations.get(character_id, {})


func enemy_art(enemy_id: String) -> String:
	var sprite_id := str(enemies.get(enemy_id, {}).get("sprite_id", enemy_id))
	var path := "res://assets/enemies/%s.png" % sprite_id
	if ResourceLoader.exists(path):
		return path
	return "res://assets/enemies/bone-knight.png"


func enemy_battle_frames(enemy_id: String) -> Dictionary:
	var sprite_id := str(enemies.get(enemy_id, {}).get("sprite_id", enemy_id))
	return enemy_animations.get(sprite_id, {})


func _ensure_input_actions() -> void:
	_add_action("move_up", [KEY_W, KEY_UP])
	_add_action("move_down", [KEY_S, KEY_DOWN])
	_add_action("move_left", [KEY_A, KEY_LEFT])
	_add_action("move_right", [KEY_D, KEY_RIGHT])
	_add_action("interact", [KEY_E, KEY_SPACE, KEY_ENTER])
	_add_action("confirm", [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER])
	_add_action("cancel", [KEY_ESCAPE, KEY_BACKSPACE])
	_add_action("menu", [KEY_M, KEY_ESCAPE])
	_add_action("map", [KEY_1, KEY_KP_1, KEY_TAB])
	_add_action("auto_battle", [KEY_A])


func _add_action(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		if not InputMap.action_has_event(action, event):
			InputMap.action_add_event(action, event)
