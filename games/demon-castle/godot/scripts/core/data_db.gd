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
var battle_backgrounds: Dictionary = {}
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
	battle_backgrounds = _load_json("res://data/battle_backgrounds.json")
	areas = data.get("areas", {})
	story = data.get("story", {})
	original_services = _load_json("res://data/original_services.json")
	if FileAccess.file_exists("res://data/missions.json"):
		missions = _load_json("res://data/missions.json").get("missions", {})
	if FileAccess.file_exists("res://data/original_chests.json"):
		original_chests = _load_json("res://data/original_chests.json")
	character_animations = _load_json("res://assets/characters/animations.json")
	enemy_animations = _load_json("res://assets/enemies/animations.json")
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
	var raw: Variant = rooms_walk.get(room_id, {})
	if not (raw is Dictionary):
		return {}
	var room_data: Dictionary = raw.duplicate(true)
	if room_id != GameState.current_room:
		return room_data
	var active_scene := active_scene_for_room(room_id)
	var interactables: Array = []
	for value in room_data.get("interactables", []):
		if not (value is Dictionary):
			continue
		var source_scene := int(value.get(
			"originalSourceScene", value.get("source_scene", value.get("scene", -1))
		))
		if source_scene > 0 and source_scene != active_scene:
			continue
		interactables.append(value)
	room_data["interactables"] = interactables
	var event: Variant = room_data.get("event", {})
	if event is Dictionary and not (event as Dictionary).is_empty():
		var event_scene := int((event as Dictionary).get("originalSourceScene", -1))
		if event_scene > 0 and event_scene != active_scene:
			room_data["event"] = {}
	return room_data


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


func encounter_battle_map_id(encounter_id: String, room_id: String, source_scene: int = -1) -> int:
	var encounter_data: Dictionary = encounters.get(encounter_id, {})
	var explicit_map := int(encounter_data.get("battle_map_id", 0))
	if explicit_map > 0:
		return explicit_map
	var encounter_mappings: Dictionary = battle_backgrounds.get("encounters", {})
	var mapping: Dictionary = encounter_mappings.get(encounter_id, {})
	var room_mappings: Dictionary = mapping.get("rooms", {})
	if source_scene <= 0 and room_mappings.has(room_id):
		var scoped: Dictionary = room_mappings[room_id]
		return int(scoped.get("battle_map_id", 0))
	var original_ids: Array[int] = []
	for enemy_id in encounter_data.get("enemies", []):
		var enemy: Dictionary = enemies.get(str(enemy_id), {})
		var original_id := int(enemy.get("originalFighterId", 0))
		if original_id <= 0:
			return 0
		original_ids.append(original_id)
	if original_ids.is_empty():
		return 0
	original_ids.sort()
	var room_data := room(room_id)
	var source_map := int(room_data.get("source_map", -1))
	if source_map > 0 or source_scene > 0:
		var scenes: Dictionary = battle_backgrounds.get("scenes", {})
		var exact_maps: Dictionary = {}
		var random_maps: Dictionary = {}
		for scene_key in scenes:
			if source_scene > 0 and int(scene_key) != source_scene:
				continue
			for candidate in scenes[scene_key]:
				if source_scene <= 0 and int(candidate.get("source_map", -1)) != source_map:
					continue
				var roster: Array = candidate.get("enemies", [])
				var map_id := int(candidate.get("battle_map_id", 0))
				if map_id <= 0:
					continue
				if str(candidate.get("kind", "")) == "fight":
					if roster.size() == original_ids.size() and _formation_matches(roster, original_ids):
						exact_maps[map_id] = true
				elif original_ids.size() <= 3 and _formation_matches(roster, original_ids):
					random_maps[map_id] = true
		if exact_maps.size() == 1:
			return int(exact_maps.keys()[0])
		if exact_maps.is_empty() and random_maps.size() == 1:
			return int(random_maps.keys()[0])
		if source_scene > 0 or not exact_maps.is_empty() or not random_maps.is_empty():
			return 0
	# Only a source-script match may supply the map away from a verified room.
	for evidence in mapping.get("evidence", []):
		if str(evidence.get("kind", "")) == "fight":
			return int(mapping.get("battle_map_id", 0))
	return int(mapping.get("battle_map_id", 0)) if room_data.is_empty() else 0


func _formation_matches(source_ids: Array, enemy_ids: Array[int]) -> bool:
	var remaining := source_ids.duplicate()
	for enemy_id in enemy_ids:
		var match_index := -1
		for index in range(remaining.size()):
			if int(remaining[index]) == enemy_id:
				match_index = index
				break
		if match_index < 0:
			return false
		remaining.remove_at(match_index)
	return true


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


func original_npc(npc_id: String) -> Dictionary:
	return original_services.get("npcs", {}).get(npc_id, {})


func original_skill_id(original_id: int) -> String:
	for skill_id in skills:
		if int(skills[skill_id].get("originalSkillId", -1)) == original_id:
			return str(skill_id)
	return ""


func room_for_original_scene(scene_id: int) -> String:
	if scene_id >= 101 and scene_id <= 111 and rooms_walk.has("orig-%d" % scene_id):
		# Legacy duplicate rooms still exist during incremental conversion.
		for candidate_id in rooms_walk:
			if not str(candidate_id).begins_with("orig-10") and not str(candidate_id).begins_with("orig-11"):
				if _scene_in_room(room(str(candidate_id)), scene_id):
					return str(candidate_id)
	for room_id in rooms_walk:
		if _scene_in_room(room(str(room_id)), scene_id):
			return str(room_id)
	return ""


func _scene_in_room(room_data: Dictionary, scene_id: int) -> bool:
	for source in room_data.get("source_scenes", []):
		if int(source) == scene_id:
			return true
	return false


func active_scene_for_room(room_id: String) -> int:
	var raw_room: Variant = rooms_walk.get(room_id, {})
	var room_data: Dictionary = raw_room if raw_room is Dictionary else {}
	var source_scenes: Array = room_data.get("source_scenes", [])
	# Stored scene is valid only for the actual current room and only if
	# that source scene belongs to the room's canonical map.
	var explicit_value: Variant = GameState.get("current_original_scene") if _has_scene_property() else -1
	var explicit := int(explicit_value)
	if room_id == GameState.current_room and _scene_in_room(room_data, explicit):
		return explicit
	for raw_variant in room_data.get("shop_variants", []):
		if raw_variant is Dictionary:
			var requirement: Dictionary = raw_variant.get("requires", {})
			if bool(GameState.meets_requirement(requirement).get("ok", false)):
				return int(raw_variant.get("scene", -1))
	if room_id == "orig-50":
		if GameState.flags.get("original-event-73", false):
			return 107
		if GameState.flags.get("original-event-66", false):
			return 106
		if GameState.flags.get("original-event-55", false):
			return 105
		if GameState.flags.get("original-event-42", false) or GameState.chapter >= 3:
			return 104
	return int(room_data.get("primary_scene", source_scenes[0] if not source_scenes.is_empty() else -1))


func _has_scene_property() -> bool:
	for property in GameState.get_property_list():
		if property.get("name") == "current_original_scene":
			return true
	return false


func chest_opened(marker: Dictionary) -> bool:
	var chest: Dictionary = marker.get("chest", {})
	var flag := str(chest.get("flag", chest.get("id", "")))
	if not flag.is_empty() and GameState.flags.get(flag, false):
		return true
	if marker.get("type") != "npc":
		return false
	var npc_id := str(marker.get("id", ""))
	var event := int(original_npc(npc_id).get("hide_if_event", -1))
	return bool(GameState.flags.get("npc-used:" + npc_id, false)) or (
		event >= 0 and bool(GameState.flags.get("original-event-%d" % event, false))
	)


func npc_active(room_id: String, marker: Dictionary) -> bool:
	var npc := original_npc(str(marker.get("id", "")))
	if npc.is_empty() or int(npc.get("scene", -1)) != active_scene_for_room(room_id):
		return false
	if bool(npc.get("hidden", false)) or (marker.has("chest") and chest_opened(marker)):
		return false
	for key in ["show_if_event", "hide_if_event"]:
		if not npc.has(key):
			continue
		var triggered := bool(GameState.flags.get("original-event-%d" % int(npc[key]), false))
		if triggered != (key == "show_if_event"):
			return false
	if bool(npc.get("once", false)) and bool(GameState.flags.get("npc-used:" + str(npc["id"]), false)):
		return false
	return true


func shop_scene_for_room(room_id: String) -> int:
	return active_scene_for_room(room_id)


func shop_stock_for_room(room_id: String, scene_id: int = -1, shop_ref: String = "") -> Dictionary:
	if scene_id < 0:
		scene_id = shop_scene_for_room(room_id)
	var service := service_room(room_id)
	var refs: Array = service.get("shop_refs_by_scene", {}).get(str(scene_id), service.get("shop_refs", []))
	var shops: Dictionary = original_services.get("shops", {})
	if shop_ref.is_empty():
		if refs.size() != 1:
			return {}
		shop_ref = str(refs[0])
	if not refs.has(shop_ref):
		return {}
	var shop: Dictionary = shops.get(shop_ref, {})
	if shop.is_empty() or int(shop.get("source_scene", -1)) != scene_id:
		return {}
	var result := {"items": [], "equipment": [], "item_entries": [], "equipment_entries": [],
		"source": "original_services", "shop_ref": shop_ref, "original_stock_count": 0, "resolved_stock_count": 0}
	var stock: Array = shop.get("stock", [])
	result["original_stock_count"] = stock.size()
	for entry in stock:
		var resolved := original_item_target(entry.get("original_item_id", 0))
		if resolved.is_empty():
			continue
		var target_id := str(resolved.get("target_id", ""))
		var kind := str(resolved.get("kind", ""))
		var equipment_row := kind == "equipment"
		result["equipment" if equipment_row else "items"].append(target_id)
		result["equipment_entries" if equipment_row else "item_entries"].append({
			"target_id": target_id, "kind": kind, "price": maxi(int(entry.get("price", 0)), 0),
			"original_item_id": int(entry.get("original_item_id", 0)), "shop_ref": shop_ref,
			"limit": maxi(int(entry.get("limit", 0)), 0),
		})
		result["resolved_stock_count"] += 1
	return result


func shop_price_for_room(room_id: String, kind: String, target_id: String, scene_id: int = -1, shop_ref: String = "") -> int:
	var stock := shop_stock_for_room(room_id, scene_id, shop_ref)
	var key := "equipment_entries" if kind == "equipment" else "item_entries"
	for entry in stock.get(key, []):
		if str(entry.get("target_id", "")) == target_id:
			return int(entry["price"])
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


func _apply_original_chest_interactables() -> void:
	# Source sprites include both visible chests and unmarked scenery finds.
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
			var chest_scene := int(chest.get("originalSourceScene", -1))
			for raw_other in interactables:
				if not (raw_other is Dictionary):
					continue
				var other_tile_value: Variant = raw_other.get("tile", [])
				if not (other_tile_value is Array):
					continue
				var other_tile: Array = other_tile_value
				var other_scene := int(raw_other.get(
					"originalSourceScene", raw_other.get("source_scene", raw_other.get("scene", -1))
				))
				# Scripted loot must retain its mission guards and rewards, even
				# if the placement pass moved the marker to an accessible tile.
				if other_scene == chest_scene and raw_other.get("service") in ["gift", "task"]:
					var npc := original_npc(str(raw_other.get("id", "")))
					if npc.get("source_tile", []) == tile:
						raw_other["chest"] = chest.duplicate(true)
						occupied = true
						break
				if (
					other_tile.size() >= 2
					and int(other_tile[0]) == int(tile[0])
					and int(other_tile[1]) == int(tile[1])
					and (chest_scene <= 0 or other_scene <= 0 or other_scene == chest_scene)
				):
					occupied = true
					break
			if occupied:
				continue
			interactables.append({
				"type": "chest",
				"tile": [int(tile[0]), int(tile[1])],
				"chest": chest.duplicate(true),
				"originalSourceScene": chest_scene,
				"source": "original_scene_events",
			})
		room_data["interactables"] = interactables
		rooms_walk[room_id] = room_data


func canonical_item_id(item_id: String) -> String:
	var aliases: Dictionary = data.get("itemAliases", {})
	return str(aliases.get(item_id, item_id))


func equipment_allowed(character_id: String, equipment_id: String) -> bool:
	var character: Dictionary = characters.get(character_id, {})
	var piece: Dictionary = equipment.get(equipment_id, {})
	if character.is_empty() or piece.is_empty():
		return false
	if piece.has("wielderClass"):
		var wielder_class := int(piece["wielderClass"])
		return wielder_class == 0 or wielder_class == int(character.get("wielderClass", -1))
	var allowed: Array = piece.get("allowed", [])
	return allowed.is_empty() or allowed.has(character_id)


func _resolve_original_item(original_item_id: Variant) -> Dictionary:
	var normalized_id := int(original_item_id)
	if normalized_id <= 0:
		return {}
	for kind in ["item", "equipment"]:
		var definitions: Dictionary = items if kind == "item" else equipment
		for target_id in definitions:
			var definition: Dictionary = definitions[target_id]
			if int(definition.get("originalItemId", 0)) == normalized_id:
				return {"target_id": target_id, "kind": kind, "confidence": "exact"}

	# Legacy service data may still reference an ID without a declared original ID.
	var item_map: Dictionary = original_services.get("original_item_map", {})
	var mapping: Dictionary = item_map.get(str(normalized_id), {})
	var kind := str(mapping.get("kind", "item"))
	var target_id := str(mapping.get("target_id", ""))
	if kind == "item":
		target_id = canonical_item_id(target_id)
	if (kind == "item" and items.has(target_id)) or (kind == "equipment" and equipment.has(target_id)):
		return {"target_id": target_id, "kind": kind, "confidence": str(mapping.get("confidence", ""))}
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
