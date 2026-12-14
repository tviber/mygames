extends "res://tests/manual/full_flow_sim.gd"

# Continuous new-game regression. Use an isolated project named DCVideoTest-*
# because the real game autosaves. No scene injection, grants or assist flags.
var _reached := {}
var _dialogue := {}
var _problems: Array[String] = []


func _ready() -> void:
	if not str(ProjectSettings.get_setting("application/config/name")).begins_with("DCVideoTest-"):
		push_error("Run video_flow in an isolated test project. See tests/run_video_flow.sh.")
		get_tree().quit(2)
		return
	super()
	_assist = false
	_state_in = ""
	_state_out = ""
	_sweep = false
	_max_phase = OS.get_environment("SIM_MAX_PHASE").strip_edges()
	_gate_hall_checked = true # Do not run the manual same-room teleport probe.
	_seed_value = 20261214
	seed(_seed_value)


func _check_data_issues() -> void:
	super()
	_phases = [
		{"key":"06:04", "room":"gate-bailey", "npc":"npc-s002-00"},
		{"key":"06:59", "room":"gate-hall"},
		{"key":"09:05", "room":"catacomb-stairs", "npc":"npc-s013-00"},
		{"key":"09:44", "room":"orig-50", "npc":"npc-s050-00"},
		{"key":"10:59", "room":"catacomb-cistern"},
		{"key":"12:00", "room":"catacomb-ossuary", "npc":"npc-s015-01"},
		{"key":"14:16", "room":"gallery-portrait-hall", "item":20, "flags":["original-event-13"]},
		{"key":"15:00", "room":"gallery-portrait-hall", "npc":"locked-door"},
		{"key":"15:15", "room":"gallery-portrait-hall", "npc":"npc-s025-02"},
		{"key":"15:23", "room":"gallery-portrait-hall", "npc":"npc-s025-04"},
		{"key":"17:39", "room":"clock-bell", "flags":["door-wood-14"]},
		{"key":"18:28", "room":"gallery-approach", "npc":"npc-s022-00"},
		{"key":"20:51", "room":"clock-sanctum"},
		{"key":"ice_apostle", "room":"library-seal", "event":true, "need_level":9, "flags":["sigilIce"]},
		{"key":"22:00", "room":"library-seal", "npc":"npc-s031-02"},
		{"key":"23:24", "room":"orig-50", "npc":"npc-s050-00"},
	]
	for hero in ["kong", "helen"]:
		var stats := GameState.effective_hero_stats(hero)
		var expected := [48,24,56,37,32,25,21] if hero == "kong" else [40,42,45,50,31,27,22]
		var actual := [stats.hp, stats.mp, stats.atk, stats.mag, stats.def, stats.mdef, stats.spd]
		_expect(actual == expected and GameState.xp_for_next_level(1, hero) == 55, hero + " starting stats " + str(actual))
	var dog: Dictionary = DataDB.enemies["orig-short-hound"]
	_expect(int(dog.hp) == 65 and int(dog.xp) == 4 and int(dog.gold) == 10, "short hound values")


func _phase_flags_ok(phase: Dictionary) -> bool:
	if phase.has("npc"):
		return _reached.has(phase.key)
	return super(phase)


func _tick() -> void:
	var world = _main.world
	if is_instance_valid(world) and world._hud != null and world._hud.is_message_open():
		_dialogue[world.current_room_id] = world._hud._message_body.text
	await super()


func _visit_source_npc(npc_id: String) -> void:
	if npc_id != "locked-door":
		await super(npc_id)
		return
	var world = _main.world
	var door := _choose_exit("gallery-portrait-hall", "gallery-sanctum")
	for candidate in world.room.exits:
		if candidate.room == "gallery-sanctum":
			door = candidate
	if door.is_empty():
		_expect(false, "missing secret door")
		_finish("failed")
		return
	var stand := _tile_from_array(door.spawn_tile, Vector2i(-1,-1))
	if world.player_tile != stand:
		await _walk_to_tile(stand, "secret_door")
		return
	_expect(not GameState.flags.get("original-event-80", false), "premature shelf event")
	world._try_step(world._exit_step_direction(door))
	await get_tree().create_timer(0.8).timeout
	_expect(GameState.current_room == "gallery-portrait-hall", "secret door opened before returning book")
	_reached["15:00"] = true


func _checkpoint(event: String, data: Dictionary = {}) -> void:
	super(event, data)
	if event != "source_npc_choice":
		return
	var key := str(_phases[_phase_index].key)
	_reached[key] = true
	var panel = _main.world._active_overlay
	var intro := ""
	if is_instance_valid(panel):
		for label in panel.find_children("*", "Label", true, false):
			intro += label.text
	match key:
		"12:00":
			_expect("你们可以把我安全送回去吗" in intro, "escort dialogue")
		"15:15":
			_expect("长桌子" in intro and not "不见了" in intro, "library hint")
		"09:44", "23:24":
			var save: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameState.slot_path(GameState.current_slot)))
			_expect(int(save.steps_taken) == GameState.steps_taken and save.current_room == "orig-50", "save fairy did not write current steps")


func _advance_phase() -> void:
	var key := str(_phases[_phase_index].key)
	print("VIDEO_STEP ", key, " ", GameState.current_room)
	match key:
		"06:04":
			# This checkpoint comes after three prologue battles, which consume one ether.
			_expect(GameState.gold == 1080 and GameState.item_count("potion") == 4 and GameState.item_count("ether") == 1 and GameState.item_count("holy-water") == 1 and GameState.item_count("revive-candle") == 1, "entrance supplies after prologue battles")
		"06:59":
			_expect(GameState.mission_state("1") == 1 and "左边长廊" in _dialogue.get("gate-hall",""), "hall directions")
		"12:00":
			_expect(GameState.mission_state("1") == 2 and GameState.mission_state("2") == 1, "escort not accepted")
		"14:16":
			_expect(GameState.mission_state("2") == 2 and "木门钥匙" in _dialogue.get("gallery-portrait-hall",""), "escort reward dialogue")
		"15:23":
			_expect(GameState.item_count("orig-book-27") == 1 and GameState.mission_state("3") == 1, "fire book and upgrade mission")
		"17:39":
			_expect(GameState.has_item(DataDB.original_item_target(20).target_id), "wood key consumed")
		"18:28":
			var skills := GameState.skills_for_hero("helen")
			_expect(DataDB.original_skill_id(91) in skills and not DataDB.original_skill_id(90) in skills and GameState.item_count("orig-book-27") == 0, "fire skill replacement")
		"23:24":
			_expect(GameState.flags.get("original-event-37", false) and GameState.party.has("barbara"), "rescue")
	super()


func _expect(ok: bool, description: String) -> void:
	if not ok:
		push_error("VIDEO_FAIL " + description)
		_problems.append(description)


func _finish(status: String) -> void:
	if status == "completed" and not _finished:
		var full_route := _phase_index == _phases.size()
		var requested_checkpoint := not OS.get_environment("SIM_MAX_PHASE").strip_edges().is_empty()
		_expect((full_route or requested_checkpoint) and _assumptions.is_empty(), "partial or assisted route")
		if _problems.is_empty():
			print("VIDEO_FLOW_OK" if full_route else "VIDEO_FLOW_CHECKPOINT_OK")
		else:
			status = "failed"
	super(status)
