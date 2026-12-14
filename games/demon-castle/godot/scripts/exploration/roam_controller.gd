extends RefCounted

# Roaming monster (明雷) controller: spawns, updates and clears the visible
# roamers and their reachable-tile selection.  Stateless beyond the host
# reference; all shared state lives on the exploration node.

var exp


func _init(host) -> void:
	exp = host


func _collect_reachable_tiles(origin: Vector2i) -> Array[Vector2i]:
	var visited: Dictionary = {}
	var result: Array[Vector2i] = []
	if not exp._is_tile_walkable_in(exp.room, origin):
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
			if exp._is_tile_walkable_in(exp.room, nxt):
				visited[nxt] = true
				queue.append(nxt)
	return result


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


func _clear_roam_monsters() -> void:
	for m in exp._roam_monsters:
		var n: Node2D = m.get("node")
		if n != null and is_instance_valid(n):
			n.queue_free()
	exp._roam_monsters.clear()
	exp._last_triggered_roam_id = -1


func _remove_triggered_roam_monster() -> void:
	if exp._last_triggered_roam_id < 0:
		return
	for i in range(exp._roam_monsters.size() - 1, -1, -1):
		if int(exp._roam_monsters[i].get("id", -1)) == exp._last_triggered_roam_id:
			var n: Node2D = exp._roam_monsters[i].get("node")
			if n != null and is_instance_valid(n):
				n.queue_free()
			exp._roam_monsters.remove_at(i)
			break
	exp._last_triggered_roam_id = -1


func _spawn_roam_monsters() -> void:
	_clear_roam_monsters()
	exp._clear_runtime_encounters()
	if exp._roam_layer == null:
		return
	# Safe rooms (hubs, prayer rooms, shops) never host encounters.  This is a
	# single gameplay rule rather than a per-room data deletion, so new safe
	# rooms cannot accidentally spawn roamers.
	if bool(exp.room.get("safe", false)):
		return
	# Rely on original per-map encounters list (safe maps like map 1/2 already have encounters: [])
	var encounters_val: Variant = exp.room.get("encounters", [])
	var has_encounters := encounters_val is Array and not (encounters_val as Array).is_empty()
	if not has_encounters and exp._room_random_records().is_empty():
		return
	var blocked: Dictionary = {}
	for ex in exp.room.get("exits", []):
		if ex is Dictionary:
			blocked[exp._tile_from_array(ex.get("tile", []), Vector2i(-1, -1))] = true
			var tiles_val: Variant = ex.get("tiles", [])
			if tiles_val is Array:
				for rt in (tiles_val as Array):
					blocked[exp._tile_from_array(rt, Vector2i(-1, -1))] = true
	for it in exp.room.get("interactables", []):
		if it is Dictionary:
			var it_tile = exp._tile_from_array(it.get("tile", []), Vector2i(-1, -1))
			blocked[it_tile] = true
			var it_type := str(it.get("type", ""))
			if it_type == "prayer" or it_type == "heal_npc" or it_type == "shop":
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						if absi(dx) + absi(dy) <= 2:
							blocked[it_tile + Vector2i(dx, dy)] = true
	if exp._boss_event_active():
		blocked[exp._tile_from_array(exp.room.get("event_tile", []), Vector2i(-1, -1))] = true
	var reachable = _collect_reachable_tiles(exp.player_tile)
	if reachable.size() < 8:
		var fallback_origin = exp._default_spawn_for_room(exp.room)
		if fallback_origin != exp.player_tile:
			reachable = _collect_reachable_tiles(fallback_origin)
	var candidates: Array[Vector2i] = []
	for t in reachable:
		if blocked.has(t):
			continue
		if absi(t.x - exp.player_tile.x) + absi(t.y - exp.player_tile.y) < 3:
			continue
		candidates.append(t)
	if candidates.is_empty():
		return
	var cap := clampi(candidates.size() / 36 + 1, 2, 4)
	candidates.shuffle()
	var tier_vis = _roam_tier_visuals(exp._room_encounter_level())
	var tier_tex := _load_roam_texture(str(tier_vis.get("art", "")))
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
		var formation = exp._roll_random_formation()
		var encounter_id = exp._register_runtime_encounter(formation) if not formation.is_empty() else ""
		var tex := tier_tex
		if not formation.is_empty():
			tex = _load_roam_texture(DataDB.enemy_art(formation[0]))
		var holder := Node2D.new()
		holder.position = exp._tile_center(t)
		exp._roam_layer.add_child(holder)
		var mist = exp._make_ellipse(28.0, 11.0, aura_color)
		mist.position = Vector2(0.0, 19.0)
		holder.add_child(mist)
		var shadow = exp._make_ellipse(22.0, 8.0, Color(0.0, 0.0, 0.0, 0.48))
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
		var rid = exp._next_roam_id
		exp._next_roam_id += 1
		exp._roam_monsters.append({
			"id": rid,
			"node": holder,
			"sprite": sprite,
			"tile": t,
			"home": t,
			"moving": false,
			"cooldown": randf_range(0.8, 2.2),
			"phase": randf_range(0.0, TAU),
			"encounter": encounter_id,
		})


# A visible monster only engages when the player steps onto the tile it
# actually occupies.  Adjacent tiles — the whole 3x3 ring around the roamer —
# must not trigger, otherwise battles start while a full tile of space is
# still visible.  The roamer's tile is derived from its on-screen position so
# a mid-tween roamer counts as the tile it is visually standing on.
func _touches_player(holder: Node2D) -> bool:
	if exp._player == null or holder == null or not is_instance_valid(holder):
		return false
	var tile := float(exp.tile_size)
	var roamer_tile := Vector2i(
		int(floor(holder.position.x / tile)),
		int(floor(holder.position.y / tile))
	)
	return roamer_tile == exp.player_tile


func _check_player_contact() -> bool:
	# Synchronous contact test used when the avatar lands on a tile, so a
	# visible roamer is engaged the instant we step onto/near it, before any
	# further continuous step is queued.
	if exp._roam_grace_timer > 0.0:
		return false
	if exp._paused or exp._transitioning or exp._overlay_open or exp._encounter_locked:
		return false
	if exp._player == null or exp._roam_monsters.is_empty():
		return false
	for m in exp._roam_monsters:
		var holder: Node2D = m.get("node")
		if _touches_player(holder):
			exp._trigger_room_encounter(int(m.get("id", -1)))
			return true
	return false


func _update_roam_monsters(delta: float) -> void:
	if exp._roam_grace_timer > 0.0:
		exp._roam_grace_timer = maxf(0.0, exp._roam_grace_timer - delta)
	if exp._roam_monsters.is_empty():
		return
	var active_world: bool = not exp._paused and not exp._transitioning and not exp._overlay_open and not exp._encounter_locked and (exp._hud == null or not bool(exp._hud.is_message_open()))
	for m in exp._roam_monsters:
		var holder: Node2D = m.get("node")
		var sprite: Sprite2D = m.get("sprite")
		if holder == null or not is_instance_valid(holder):
			continue
		if sprite != null:
			sprite.position.y = -24.0 + sin(exp._clock * 3.0 + float(m.get("phase", 0.0))) * 3.5
		if not active_world:
			continue
		if exp._roam_grace_timer <= 0.0 and exp._player != null:
			if _touches_player(holder):
				exp._trigger_room_encounter(int(m.get("id", -1)))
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
			if not exp._is_tile_walkable_in(exp.room, nxt):
				continue
			if exp._is_exit_tile(nxt):
				continue
			m["moving"] = true
			m["tile"] = nxt
			var tw = exp.create_tween()
			tw.tween_property(holder, "position", exp._tile_center(nxt), 0.42).set_trans(Tween.TRANS_SINE)
			tw.tween_callback(func() -> void: m["moving"] = false)
			break
