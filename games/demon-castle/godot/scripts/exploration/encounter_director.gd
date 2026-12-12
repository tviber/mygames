extends RefCounted

# Encounter director: owns random-encounter resolution, runtime encounter
# registration and room encounter level evaluation.  It holds a reference to
# the exploration host and talks to it through the host's thin delegators so
# that state ownership (room/player/etc.) stays on the exploration node.

var exp


func _init(host) -> void:
	exp = host


func _try_random_encounter() -> void:
	# Normal gameplay uses visible roaming monsters (明雷); keep meter>=999 hook for smoke_test compatibility.
	if exp._encounter_locked or exp._transitioning or bool(exp.room.get("safe", false)):
		return
	if int(GameState.encounter_meter) < 999:
		return
	_trigger_room_encounter(-1)


func _trigger_room_encounter(roam_id: int) -> void:
	if exp._encounter_locked or exp._transitioning:
		return
	# Same reusable safe-room rule as _spawn_roam_monsters(): even a stale
	# roamer reference or a direct call must not start a random battle here.
	if bool(exp.room.get("safe", false)):
		return
	var encounter_id := ""
	if roam_id >= 0:
		for m in exp._roam_monsters:
			if int(m.get("id", -1)) == roam_id:
				encounter_id = str(m.get("encounter", ""))
				break
	if encounter_id.is_empty() or not DataDB.encounters.has(encounter_id):
		encounter_id = _pick_room_encounter_id()
	if encounter_id.is_empty():
		return
	exp._last_triggered_roam_id = roam_id
	GameState.encounter_meter = 0
	exp._cancel_virtual_stick()
	exp._encounter_locked = true
	exp._halt_step_motion()
	exp._encounter_emitted = false
	exp._transitioning = true
	exp._hud.set_controls_enabled(false)
	exp._hud.play_encounter_flash(Color("f0c762"), func() -> void:
		if not exp.is_inside_tree() or exp._encounter_emitted:
			return
		exp._encounter_emitted = true
		exp.encounter_requested.emit(encounter_id)
	)


func _pick_room_encounter_id() -> String:
	var encounters_value: Variant = exp.room.get("encounters", [])
	if encounters_value is Array and not (encounters_value as Array).is_empty():
		var encounters: Array = encounters_value
		return str(encounters[randi_range(0, encounters.size() - 1)])
	var formation := _roll_random_formation()
	if formation.is_empty():
		return ""
	return _register_runtime_encounter(formation)


func _room_random_records() -> Array:
	var table_value: Variant = exp.room.get("randomEncounter", {})
	if not (table_value is Dictionary):
		return []
	var records_value: Variant = (table_value as Dictionary).get("records", [])
	if not (records_value is Array):
		return []
	var records: Array = []
	for raw_record in (records_value as Array):
		if raw_record is Dictionary and not str((raw_record as Dictionary).get("enemy", "")).is_empty():
			records.append(raw_record)
	return records


func _record_weight(record: Dictionary, size: int) -> float:
	var weights_value: Variant = record.get("weights", [])
	if not (weights_value is Array):
		return 0.0
	var weights: Array = weights_value
	if size < 1 or size > weights.size():
		return 0.0
	return maxf(0.0, float(weights[size - 1]))


func _roll_random_formation() -> Array[String]:
	var records := _room_random_records()
	if records.is_empty():
		return []
	var size_weights: Array[float] = [0.0, 0.0, 0.0]
	for record in records:
		for size_index in range(3):
			size_weights[size_index] += _record_weight(record, size_index + 1)
	var total := size_weights[0] + size_weights[1] + size_weights[2]
	if total <= 0.0:
		return []
	var size := 1
	var size_roll := randf() * total
	for size_index in range(3):
		size_roll -= size_weights[size_index]
		if size_roll <= 0.0:
			size = size_index + 1
			break
	var formation: Array[String] = []
	var pool: Array = records.duplicate()
	while formation.size() < size and not pool.is_empty():
		var weight_sum := 0.0
		for raw_record in pool:
			weight_sum += _record_weight(raw_record, size)
		if weight_sum <= 0.0:
			break
		var pick_roll := randf() * weight_sum
		var picked := pool.size() - 1
		for index in range(pool.size()):
			pick_roll -= _record_weight(pool[index], size)
			if pick_roll <= 0.0:
				picked = index
				break
		formation.append(str((pool[picked] as Dictionary).get("enemy", "")))
		pool.remove_at(picked)
	return formation


func _register_runtime_encounter(enemy_ids: Array[String]) -> String:
	if enemy_ids.is_empty():
		return ""
	var encounter_id = "roam-%s-%d" % [exp.current_room_id, exp._runtime_encounter_ids.size() + 1]
	DataDB.encounters[encounter_id] = {
		"id": encounter_id,
		"name": str(exp.room.get("name", "遭遇战")),
		"enemies": enemy_ids.duplicate(),
		"bg": "/assets/backdrops/bg-%s.webp" % str(exp.room.get("area", "")),
	}
	exp._runtime_encounter_ids.append(encounter_id)
	return encounter_id


func _clear_runtime_encounters() -> void:
	for encounter_id in exp._runtime_encounter_ids:
		DataDB.encounters.erase(encounter_id)
	exp._runtime_encounter_ids.clear()


func _room_encounter_level() -> int:
	var enemy_ids: Array[String] = []
	var encounters_val: Variant = exp.room.get("encounters", [])
	if encounters_val is Array:
		for raw_enc_id in (encounters_val as Array):
			var enc: Dictionary = DataDB.encounters.get(str(raw_enc_id), {})
			for raw_eid in enc.get("enemies", []):
				enemy_ids.append(str(raw_eid))
	if enemy_ids.is_empty():
		for record in _room_random_records():
			enemy_ids.append(str((record as Dictionary).get("enemy", "")))
	var total := 0
	var count := 0
	for enemy_id in enemy_ids:
		var edef: Dictionary = DataDB.enemies.get(enemy_id, {})
		if not edef.is_empty():
			total += maxi(1, int(edef.get("level", 1)))
			count += 1
	if count <= 0:
		return 1
	return roundi(float(total) / float(count))
