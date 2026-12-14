extends Node

# MANUAL E2E ACCEPTANCE TOOL (NOT CI). This harness depends on private APIs after
# the battle/exploration/main refactor; run and maintain it yourself.
#
# Pure-headless full-flow simulation harness.
#
# Driving model:
#   * one Godot process owns the whole route
#   * Engine.time_scale accelerates every tween/timer
#   * world room transitions are still performed by walking onto exit tiles,
#     approaching each door from the correct side and never crossing a foreign
#     exit tile on the way
#   * battles are driven through the real command API (attack / skill / item)
#     with pacing 0.02, because AUTO only basic-attacks and cannot clear the
#     late bosses; the result panel is dismissed immediately
#   * story flags, cutscenes, boss events, roaming-monster contact, game-over
#     recovery and save backup/restore all run through the game's own methods
#
# Checkpoints are emitted as one-line `SIM_CHECK <json>` records.  The final
# report is both printed as `SIM_RESULT <json>` and written to user://.
#
# SIM_ASSIST=1 never changes game code.  It records each shortcut in the
# report's `assumptions` array: level top-ups, missing story recruits, direct
# entry into rooms whose only door is physically blocked by another exit tile,
# and starting boss battles through `_start_battle` if the world interaction
# fails. The underlying failures are still reported as SIM_ISSUE blockers.
#
# Control environment variables:
#   SIM_SEED         optional nonzero seed for repeatable random choices
#   SIM_TIME_SCALE   default 20.0
#   SIM_MAX_SECONDS  default 240
#   SIM_ASSIST       default 0  (1 = recover missing story recruits / top up
#                                levels when the natural route is soft-locked)
#   SIM_MAX_PHASE    optional phase key to stop after
#   SIM_REPORT_PATH  optional absolute report path
#   SIM_STATE_IN     optional save file to continue from (previous run's endpoint)
#   SIM_STATE_OUT    optional save file written when the run ends, so the next
#                    run can start where this one stopped
#   SIM_SWEEP        1 = after the story milestones, walk every remaining
#                    connected room so consecutive runs cover the whole map
#   SIM_ROSTER       "canon" = restrict the active party to kong/helen/asura,
#                    the roster the original final battle expects

const SAVE_PATH := "user://blood_summon_save.json"
const REPORT_PATH := "user://simulation_report.json"
const BATTLE_PACING := 0.02
const MAX_FARM_BATTLES := 400

var _main: Variant = null
var _world: Variant = null
var _finished := false
var _result_status := "failed"
var _error_text := ""

var _time_scale := 20.0
var _max_seconds := 240.0
var _assist := false
var _max_phase := ""
var _report_path := REPORT_PATH
var _state_in := ""
var _state_out := ""
var _started_from_state := false
var _sweep := false
var _roster_mode := ""
var _seed_value := 0
var _npc_attempts: Dictionary = {}

var _original_save: Variant = null
var _had_save := false

var _start_ms := 0
var _deadline_ms := 0
var _room_sequence: Array[String] = []
var _rooms_visited: Dictionary = {}
var _last_room := ""
var _visited_transitions := 0

var _phases: Array = []
var _phase_index := 0
var _phase_started_ms := 0

var _battle_count := 0
var _battle_victories := 0
var _battle_defeats := 0
var _battle_scripted_defeats := 0
var _battle_fled := 0
var _battle_log: Array = []
var _battle_events: Array = []
var _current_battle: Variant = null
var _current_battle_logged := false
var _current_battle_started_ms := 0
var _battle_start_party_levels: Dictionary = {}
var _pending_boss_event: Dictionary = {}
var _boss_watch_active := false
var _boss_watch_event: Dictionary = {}
var _boss_watch_activity := false
var _boss_watch_idle := 0

var _cutscene_seen: Dictionary = {}
var _cutscene_log: Array[String] = []
var _completed_events: Array = []
var _event_seen: Dictionary = {}

var _issues: Array = []
var _assumptions: Array = []
var _deaths: Array = []
var _death_counts_by_room: Dictionary = {}
var _stuck: Variant = null

var _exit_cache_hits: Dictionary = {}
var _first_route_exit: Dictionary = {}
var _farm_active := false
var _farm_goal_level := 0
var _farm_room := ""
var _farm_battles := 0
var _farm_wait_frames := 0
var _farm_blacklist: Dictionary = {}
var _farm_retreats := 0
var _boss_prepared_rooms: Dictionary = {}
var _farm_reason := ""
var _farm_last_lvl := 0

var _ending_seen := false
var _postgame_resumed := false
var _ending_resumes := 0
var _gate_hall_checked := false
var _prayer_check_done := false
var _step_timeout_count := 0
var _battle_policy_round := -1
var _battle_round_actors: Dictionary = {}


func _ready() -> void:
	_time_scale = maxf(1.0, float(OS.get_environment("SIM_TIME_SCALE")) if not OS.get_environment("SIM_TIME_SCALE").is_empty() else 20.0)
	_max_seconds = maxf(10.0, float(OS.get_environment("SIM_MAX_SECONDS")) if not OS.get_environment("SIM_MAX_SECONDS").is_empty() else 240.0)
	_assist = OS.get_environment("SIM_ASSIST") == "1"
	_max_phase = OS.get_environment("SIM_MAX_PHASE").strip_edges()
	var env_report := OS.get_environment("SIM_REPORT_PATH").strip_edges()
	if not env_report.is_empty():
		_report_path = env_report
	_state_in = OS.get_environment("SIM_STATE_IN").strip_edges()
	_state_out = OS.get_environment("SIM_STATE_OUT").strip_edges()
	_sweep = OS.get_environment("SIM_SWEEP") == "1"
	_roster_mode = OS.get_environment("SIM_ROSTER").strip_edges()
	_seed_value = int(OS.get_environment("SIM_SEED"))
	if _seed_value != 0:
		seed(_seed_value)
	call_deferred("_run")


func _run() -> void:
	_start_ms = Time.get_ticks_msec()
	_deadline_ms = _start_ms + int(_max_seconds * 1000.0)
	Engine.time_scale = _time_scale
	Engine.max_fps = 0
	_backup_save()
	GameState.clear_save()
	# SIM_STATE_IN continues from the save the previous run ended on, so a long
	# route can be covered by several runs instead of one time-boxed pass.
	if not _state_in.is_empty() and FileAccess.file_exists(_state_in):
		var state_text := FileAccess.get_file_as_string(_state_in)
		var parsed_state: Variant = JSON.parse_string(state_text)
		if parsed_state is Dictionary:
			var state_file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
			if state_file != null:
				state_file.store_string(state_text)
				state_file.close()
				_started_from_state = true

	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	if _started_from_state:
		_main._continue_game()
		await get_tree().process_frame
	else:
		_main._begin_new_game()
		await get_tree().process_frame
		_main._skip_intro()
		await get_tree().process_frame

	_phases = [
		{"key": "gate_hall", "label": "抵达一层前厅", "room": "gate-hall"},
		{"key": "fairy_escort", "label": "一层卧室接受精灵委托", "room": "catacomb-ossuary", "npc": "npc-s015-01", "flags": ["original-event-12"]},
		{"key": "wood_key", "label": "藏书馆护送奖励", "room": "gallery-portrait-hall", "flags": ["original-event-13"], "item": 20},
		{"key": "ice_apostle", "label": "冰魔使徒", "room": "library-seal", "event": true, "need_level": 9, "farm_room": "orig-44", "flags": ["sigilIce"]},
		{"key": "water_rescue", "label": "水牢解救芭芭拉", "room": "library-seal", "npc": "npc-s031-02", "flags": ["original-event-37"]},
		{"key": "fire_apostle", "label": "炎魔使徒", "room": "orig-38", "event": true, "need_level": 13, "farm_room": "orig-34", "flags": ["sigilFire"]},
		{"key": "light_candles", "label": "二层中廊使用烛台火种", "room": "orig-42", "flags": ["original-event-58"]},
		{"key": "cross_reward", "label": "后庭墓地获取十字架", "room": "throne-hall", "event": true, "need_level": 14, "flags": ["demonCrossDefeated"]},
		{"key": "open_tomb", "label": "墓穴入口使用十字架", "room": "throne-hall", "npc": "npc-s004-00", "flags": ["original-event-66"]},
		{"key": "william", "label": "被操控的威廉", "room": "orig-55", "event": true, "need_level": 16, "farm_room": "orig-53", "flags": ["sigilDawn"]},
		{"key": "magic_key", "label": "忆之小屋取得魔法钥匙", "room": "orig-50", "flags": ["original-event-74"], "item": 22},
		{"key": "asura", "label": "阿修罗加入", "room": "library-observatory", "event": true, "need_level": 16, "farm_room": "library-stacks", "flags": ["asuraJoined"]},
		{"key": "dracula", "label": "魔王德古拉", "room": "orig-66", "event": true, "need_level": 16, "farm_room": "orig-64", "flags": ["draculaDefeated"]},
		{"key": "time_gate", "label": "时空之门守卫", "room": "orig-74", "event": true, "need_level": 25, "farm_room": "orig-72", "flags": ["timeGateDukeDefeated"]},
	]
	if _sweep:
		_phases.append_array(_sweep_phases())
	_phase_started_ms = Time.get_ticks_msec()
	_check_data_issues()
	if _started_from_state:
		# Resume the route at the first milestone the saved flags have not met,
		# and seed the visited set so the report still covers the whole trip.
		_phase_index = _first_unfinished_phase()
		_last_room = str(GameState.current_room)
		_room_sequence = [GameState.current_room]
		for raw_room in GameState.visited.keys():
			if DataDB.rooms_walk.has(str(raw_room)):
				_rooms_visited[str(raw_room)] = true
		_rooms_visited[_last_room] = true
	_checkpoint("boot", {
		"time_scale": _time_scale,
		"assist": _assist,
		"seed": _seed_value,
		"max_seconds": _max_seconds,
		"save_backed_up": _had_save,
		"started_from_state": _started_from_state,
		"phase_index": _phase_index,
	})

	await _wait_for_world(8.0)
	if _world == null:
		_error_text = "world did not start after intro"
		_finish("failed")
		return

	while not _finished:
		await get_tree().process_frame
		await _tick()
		if Time.get_ticks_msec() >= _deadline_ms and not _finished:
			_mark_stuck("wall_clock_timeout", "超过 %.0f 秒的模拟预算" % _max_seconds)
			_finish("partial")
			return
		# Keep a hard safety valve for a wedged coroutine.
		if Time.get_ticks_msec() - _start_ms > int((_max_seconds + 30.0) * 1000.0):
			_finish("partial")
			return

	if _result_status == "":
		_result_status = "completed"
	_finish(_result_status)


func _tick() -> void:
	_checkpoint_room_change()
	_update_boss_watch()
	if _main == null:
		return
	if not _pending_boss_event.is_empty():
		if _main.battle_scene == null and _main.overlay_kind != "cutscene" and _main.overlay_kind != "game_over":
			_start_workaround_boss()
			return
		# Otherwise keep ticking the pre-battle cutscene; it must finish before
		# the scripted encounter is allowed to start.
	if _main.battle_scene != null:
		await _tick_battle()
		return
	if _main.overlay_kind == "cutscene" and _main.active_overlay != null:
		await _tick_cutscene()
		return
	if _main.overlay_kind == "game_over":
		await _tick_game_over()
		return
	if _main.overlay_kind == "ending":
		await _tick_ending()
		return
	if _main.overlay_kind == "intro":
		_main._next_intro_slide()
		return
	var world = _main.world
	if world == null or not is_instance_valid(world):
		_world = null
		return
	_world = world
	if world.current_room_id.is_empty():
		return
	if world._hud != null and world._hud.is_message_open():
		world._hud.close_message(true)
		return
	if world._overlay_open:
		# The harness never expects to open menus except the one explicit prayer
		# teleport probe; close anything left open rather than hanging.
		world._close_overlay()
		return
	if world._transitioning or world._moving or world._paused:
		return

	_apply_story_assist()
	_check_chapter_ceiling()

	if _phase_index >= _phases.size():
		_result_status = "completed"
		_checkpoint("all_phases_done", {
			"chapter": GameState.chapter,
			"party": _party_snapshot(),
			"gold": GameState.gold,
		})
		_finish("completed")
		return
	if not _max_phase.is_empty() and str(_phases[_phase_index].get("key", "")) == _max_phase:
		# Stop only after that phase has actually completed.
		pass

	var phase: Dictionary = _phases[_phase_index]
	var phase_room := str(phase.get("room", ""))
	var current_room := str(world.current_room_id)

	if bool(phase.get("sweep", false)) and GameState.visited.has(phase_room):
		# A previous run already walked this room; keep the sweep moving.
		_advance_phase()
		return
	if bool(phase.get("sweep", false)) and Time.get_ticks_msec() - _phase_started_ms > 25000:
		_add_issue("medium", "sweep_timeout", "巡查 %s 超时，本次运行先跳过" % phase_room)
		_checkpoint("sweep_timeout", {"room": phase_room, "from": current_room})
		_advance_phase()
		return

	if (phase.has("npc") or bool(phase.get("event", false))) and current_room != phase_room and _phase_flags_ok(phase):
		_checkpoint("phase_done", {"key": str(phase["key"]), "room": current_room, "chapter": GameState.chapter})
		_advance_phase()
		return
	if not _assist and await _rest_at_nearby_altar():
		return
	if _farm_active:
		await _farm_step(phase)
		return

	# Gates / repairs: if a previous mandatory flag is missing, keep routing.
	if phase_room == "gate-hall" and current_room == "gate-hall" and not _gate_hall_checked:
		_gate_hall_checked = true
		await _probe_prayer_teleport()
		_checkpoint("phase_done", {"key": "gate_hall", "chapter": GameState.chapter})
		_advance_phase()
		return

	var event_data: Dictionary = {}
	if bool(phase.get("event", false)) and current_room == phase_room:
		event_data = _room_event(current_room)
		if not event_data.is_empty() and _event_pending(event_data):
			if _needs_grind(phase):
				_start_farm(phase, "boss_level_gate")
				return
			if not _adjacent_to_tile(world.player_tile, _event_tile(current_room)):
				await _walk_to_event_adjacency(current_room)
				return
			await _engage_room_event(current_room, event_data)
			return

	if current_room == phase_room:
		var flags_ok := _phase_flags_ok(phase)
		if phase.has("item"):
			var target := str(DataDB.original_item_target(phase["item"]).get("target_id", ""))
			flags_ok = flags_ok and not target.is_empty() and GameState.item_count(target) > 0
		if not flags_ok and phase.has("npc"):
			await _visit_source_npc(str(phase["npc"]))
			return
		if not flags_ok and not bool(phase.get("event", false)) and phase.has("flags"):
			_add_issue("blocker", "source_reward_missing", "%s 未结算原作进度 %s" % [phase_room, str(phase.get("flags", []))])
			_mark_stuck("source_reward_missing", phase_room)
			_finish("partial")
			return
		if bool(phase.get("event", false)) and not flags_ok:
			# Room reached but event flag did not settle: retry or report.
			var ev := _room_event(current_room)
			if not ev.is_empty() and _event_pending(ev):
				if _needs_grind(phase):
					_start_farm(phase, "boss_retry_level_gate")
					return
				if not _adjacent_to_tile(world.player_tile, _event_tile(current_room)):
					await _walk_to_event_adjacency(current_room)
					return
				await _engage_room_event(current_room, ev)
				return
			_add_issue("high", "event_flag_missing", "%s 已抵达但缺少剧情 flag：%s" % [phase_room, str(phase.get("flags", []))])
			_mark_stuck("event_flag_missing", phase_room)
			_finish("partial")
			return
		_checkpoint("phase_done", {
			"key": str(phase.get("key", "")),
			"room": phase_room,
			"chapter": GameState.chapter,
			"party": _party_snapshot(),
			"gold": GameState.gold,
		})
		_advance_phase()
		return

	if _needs_grind(phase):
		_start_farm(phase, "route_level_gate")
		return

	await _route_to_room(phase_room)


func _rest_at_nearby_altar() -> bool:
	var snapshot := _party_snapshot()
	var need_rest := false
	for hero_id in GameState.active_heroes():
		var hp := _dictionary_number(snapshot, hero_id, "hp")
		var max_hp := _dictionary_number(snapshot, hero_id, "max_hp")
		var mp := _dictionary_number(snapshot, hero_id, "mp")
		var max_mp := _dictionary_number(snapshot, hero_id, "max_mp")
		if (max_hp > 0 and hp <= max_hp * 0.55) or (max_mp > 0 and mp <= max_mp * 0.25):
			need_rest = true
			break
	if not need_rest:
		return false
	var world = _main.world
	for marker in world.room.get("interactables", []):
		if str(marker.get("type", "")) != "prayer":
			continue
		var altar := _tile_from_array(marker.get("tile", []), Vector2i(-1, -1))
		for direction in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var stand: Vector2i = altar + direction
			if not _tile_walkable(world.room, stand):
				continue
			if world.player_tile != stand:
				if _find_tile_path(world.room, world.player_tile, stand, false, true).is_empty():
					continue
				await _walk_to_tile(stand, "natural_altar")
				return true
			world._try_step(world._direction_from_delta(Vector2(altar - stand)))
			await get_tree().process_frame
			var overlay: Variant = world._active_overlay
			if overlay == null or not overlay.has_method("_rest_party") or not overlay.has_method("close_prayer"):
				if world._overlay_open:
					world._close_overlay()
				return false
			overlay._rest_party()
			overlay.close_prayer()
			_checkpoint("natural_altar_rest", {"room": str(world.current_room_id), "before": snapshot, "after": _party_snapshot()})
			return true
	return false


func _dictionary_number(snapshot: Dictionary, hero_id: Variant, key: String) -> int:
	return int(snapshot.get(str(hero_id), {}).get(key, 0))


func _visit_source_npc(npc_id: String) -> void:
	var world = _main.world
	var candidates: Array[Vector2i] = []
	var tile := Vector2i(-1, -1)
	for entry in world.room.get("interactables", []):
		if str(entry.get("id", "")) != npc_id or not DataDB.npc_active(world.current_room_id, entry):
			continue
		tile = _tile_from_array(entry.get("tile", []), Vector2i(-1, -1))
		for side in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var stand: Vector2i = tile + side
			if _tile_walkable(world.room, stand):
				candidates.append(stand)
	var reachable: Array[Vector2i] = []
	for stand in candidates:
		if stand == world.player_tile or not _find_tile_path(world.room, world.player_tile, stand, false, true).is_empty():
			reachable.append(stand)
	if reachable.is_empty():
		_add_issue("blocker", "source_npc_unreachable", "%s 的原作角色当前不可交互" % npc_id)
		_mark_stuck("source_npc_unreachable", npc_id)
		_finish("partial")
		return
	if not reachable.has(world.player_tile):
		await _walk_to_tile(reachable[0], "source_npc")
		return
	var tries := int(_npc_attempts.get(npc_id, 0)) + 1
	_npc_attempts[npc_id] = tries
	if tries > 3:
		_add_issue("blocker", "source_npc_no_progress", "%s 交互未推进原作事件" % npc_id)
		_mark_stuck("source_npc_no_progress", npc_id)
		_finish("partial")
		return
	world._try_step(world._direction_from_delta(Vector2(tile - world.player_tile)))
	await get_tree().process_frame
	var overlay: Variant = world._active_overlay
	if overlay == null or not overlay.has_method("_select") or str(overlay.get("_npc").get("id", "")) != npc_id:
		return
	overlay._select(0)
	_checkpoint("source_npc_choice", {"id": npc_id, "choice_index": 0, "scene": GameState.current_original_scene})
	if is_instance_valid(overlay) and world._overlay_open:
		overlay._close()
	await get_tree().process_frame


func _advance_phase() -> void:
	var finished_key := str(_phases[_phase_index].get("key", "")) if _phase_index < _phases.size() else ""
	_phase_index += 1
	if not _max_phase.is_empty() and finished_key == _max_phase:
		_checkpoint("max_phase_reached", {"key": finished_key, "chapter": GameState.chapter})
		_finish("completed")
		return
	_phase_started_ms = Time.get_ticks_msec()
	if _phase_index < _phases.size():
		var phase: Dictionary = _phases[_phase_index]
		_checkpoint("phase_start", {
			"key": str(phase.get("key", "")),
			"room": str(phase.get("room", "")),
			"need_level": int(phase.get("need_level", 0)),
			"chapter": GameState.chapter,
			"party_levels": _active_levels(),
		})
	else:
		_result_status = "completed"
		_finish("completed")


func _sweep_phases() -> Array:
	# After the story milestones, visit every remaining connected room.  Each
	# run therefore ends deeper than it started, and SIM_STATE_OUT hands that
	# endpoint to the next run.
	var covered := {}
	for phase in _phases:
		covered[str(phase.get("room", ""))] = true
	var room_ids: Array = DataDB.rooms_walk.keys()
	room_ids.sort()
	var phases: Array = []
	for raw_room in room_ids:
		var room_id := str(raw_room)
		if room_id.is_empty() or covered.has(room_id):
			continue
		var room_data: Dictionary = DataDB.room(room_id)
		if room_data.is_empty():
			continue
		phases.append({
			"key": "sweep_" + room_id,
			"label": "巡查 " + str(room_data.get("name", room_id)),
			"room": room_id,
			"sweep": true,
		})
	return phases


func _wait_for_world(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if _main == null:
			continue
		var world = _main.world
		if world != null and is_instance_valid(world) and not str(world.current_room_id).is_empty():
			_world = world
			return


# ---------------------------------------------------------------------------
# Room/battle/cutscene checkpoints
# ---------------------------------------------------------------------------

func _checkpoint_room_change() -> void:
	if _main == null:
		return
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	var room := str(world.current_room_id)
	if room.is_empty() or room == _last_room:
		return
	_last_room = room
	_world = world
	_exit_cache_hits.clear()
	_room_sequence.append(room)
	_visited_transitions += 1
	_rooms_visited[room] = true
	if _room_sequence.size() > 400:
		_room_sequence = _room_sequence.slice(_room_sequence.size() - 400)
	var room_data: Dictionary = DataDB.room(room)
	_checkpoint("room_enter", {
		"room": room,
		"name": str(room_data.get("name", "")),
		"chapter": GameState.chapter,
		"chapter_ceiling": GameState.story_chapter_ceiling(),
		"safe": bool(room_data.get("safe", false)),
		"encounters": (room_data.get("encounters", []) as Array).size() if room_data.get("encounters", []) is Array else 0,
		"event": str((room_data.get("event", {}) as Dictionary).get("id", "")) if room_data.get("event", {}) is Dictionary else "",
	})
	# A room entry is also a natural place to notice a stale chapter.
	if GameState.chapter > GameState.story_chapter_ceiling() + 1:
		_add_issue("high", "chapter_overshoot", "进入 %s 后章节 %d 超过剧情上限 %d+1" % [
			room, GameState.chapter, GameState.story_chapter_ceiling()
		])


func _tick_battle() -> void:
	var battle = _main.battle_scene
	_world = _main.world
	if battle == null or not is_instance_valid(battle):
		return
	if battle != _current_battle:
		_current_battle = battle
		_current_battle_logged = false
		_battle_count += 1
		_current_battle_started_ms = Time.get_ticks_msec()
		_battle_start_party_levels = _active_levels()
		if _farm_active:
			_farm_battles += 1
			_farm_wait_frames = 0
		var enc_id := str(battle.encounter_id)
		var start_options: Dictionary = battle.options if battle.options is Dictionary else {}
		var event_data: Dictionary = start_options.get("event", {}) if start_options.get("event", {}) is Dictionary else {}
		_battle_events.append({
			"index": _battle_count,
			"encounter": enc_id,
			"boss": bool(battle.is_boss_encounter),
			"scripted": bool(battle.is_scripted_battle),
			"event": str(event_data.get("id", "")),
			"room": str(GameState.current_room),
			"levels": _active_levels(),
		})
		_checkpoint("battle_start", {
			"n": _battle_count,
			"encounter": enc_id,
			"boss": bool(battle.is_boss_encounter),
			"scripted": bool(battle.is_scripted_battle),
			"event": str(event_data.get("id", "")),
			"room": str(GameState.current_room),
			"levels": _active_levels(),
		})
	# The built-in AUTO mode only ever issues basic attacks, which cannot clear
	# the late bosses.  Drive the real command API instead (skills, heals,
	# revives, items) so the simulation models a competent player.
	battle.auto_battle = false
	battle.auto_speed_mode = 0
	battle._base_pacing = BATTLE_PACING
	battle._pacing = BATTLE_PACING
	if bool(battle._waiting_for_command) and str(battle.phase) == "choose" and not bool(battle.finished):
		_drive_battle_command(battle)
	# Capture the settled result once, then close the result panel without the
	# eight-second in-game timeout.
	if bool(battle.finished) and not _current_battle_logged and battle.result_data is Dictionary and not (battle.result_data as Dictionary).is_empty():
		_current_battle_logged = true
		var data: Dictionary = battle.result_data
		var victory := bool(data.get("victory", false))
		var defeat := bool(data.get("defeat", false))
		var fled := bool(data.get("fled", false))
		if victory:
			_battle_victories += 1
		elif defeat:
			_battle_defeats += 1
			if bool(data.get("scripted_defeat", false)):
				_battle_scripted_defeats += 1
		elif fled:
			_battle_fled += 1
		var duration := (Time.get_ticks_msec() - _current_battle_started_ms) / 1000.0
		var entry := {
			"n": _battle_count,
			"encounter": str(data.get("encounter_id", battle.encounter_id)),
			"room": str(GameState.current_room),
			"victory": victory,
			"defeat": defeat,
			"scripted_defeat": bool(data.get("scripted_defeat", false)),
			"fled": fled,
			"rounds": int(data.get("rounds", 0)),
			"duration_sec": duration,
			"levels_before": _battle_start_party_levels,
			"levels_after": _active_levels(),
		}
		_battle_log.append(entry)
		if _battle_log.size() > 200:
			_battle_log = _battle_log.slice(_battle_log.size() - 200)
		if victory and _farm_active:
			_farm_battles += 0
		# A completed room event is a victory whose battle options carried the event.
		var opts: Dictionary = battle.options if battle.options is Dictionary else {}
		var event_data: Dictionary = opts.get("event", {}) if opts.get("event", {}) is Dictionary else {}
		if victory and not event_data.is_empty():
			var event_id := str(event_data.get("id", ""))
			var event_key := str(GameState.current_room) + ":" + event_id
			if not _event_seen.has(event_key):
				_event_seen[event_key] = true
				_completed_events.append({
					"id": event_id,
					"room": str(GameState.current_room),
					"encounter": str(data.get("encounter_id", "")),
					"flag": str(event_data.get("flag", "")),
				})
		_checkpoint("battle_end", entry)
	if bool(battle._result_waiting):
		battle._dismiss_result()
	if not bool(battle.finished):
		var elapsed := (Time.get_ticks_msec() - _current_battle_started_ms) / 1000.0
		if elapsed > 45.0:
			_add_issue("high", "battle_stall", "战斗 %s 超过 %.1fs 未结束（room=%s, round=%d）" % [
				str(battle.encounter_id), elapsed, str(GameState.current_room), int(battle.round_number)
			])
			_mark_stuck("battle_stall", "battle %s did not finish" % str(battle.encounter_id))


func _drive_battle_command(battle) -> void:
	var actor: Dictionary = battle._active_ally()
	if actor.is_empty():
		return
	var actor_uid := str(actor.get("uid", ""))
	var mp := int(actor.get("mp", 0))
	var skills: Array = battle._skills_for(actor)
	var living: Array = battle._living_enemies()
	var round_number := int(battle.round_number)
	if _battle_policy_round != round_number:
		_battle_policy_round = round_number
		_battle_round_actors.clear()
	# 1) Revive a fallen ally before anything else.  A full-recovery item beats
	# a 20%-HP revive skill, which would only feed a death loop.
	var dead_count := _battle_dead_count(battle)
	if dead_count > 0:
		var strong_revive := _best_heal_item("revive", 0.8)
		if not strong_revive.is_empty():
			battle._choose_item(strong_revive)
			if str(battle._command_mode) in ["target", "item_target"]:
				battle._target_index = 0
				battle._confirm_selected_target()
			_battle_round_actors[actor_uid] = true
			return
		var revive_skill := _best_skill(skills, mp, "revive")
		if not revive_skill.is_empty():
			battle._choose_skill(str(revive_skill.get("id", "")))
			if str(battle._command_mode) in ["target", "item_target"]:
				battle._target_index = 0
				battle._confirm_selected_target()
			_battle_round_actors[actor_uid] = true
			return
		var revive_item := _best_heal_item("revive")
		if not revive_item.is_empty():
			battle._choose_item(revive_item)
			if str(battle._command_mode) in ["target", "item_target"]:
				battle._target_index = 0
				battle._confirm_selected_target()
			_battle_round_actors[actor_uid] = true
			return
	# 2) Healing is the weakest attacker's job, so the ultimates keep hitting
	# both bodies every round.  A stronger attacker only steps in when the
	# designated healer already acted this round and someone is about to die.
	var healer_uid := _battle_healer_uid(battle)
	var hurt_rank := _battle_lowest_ally_rank(battle, 0.62)
	var urgent_rank := _battle_lowest_ally_rank(battle, 0.40)
	if hurt_rank >= 0:
		var is_healer := healer_uid == actor_uid
		var healer_pending := not healer_uid.is_empty() and not _battle_round_actors.has(healer_uid)
		if is_healer or (urgent_rank >= 0 and not healer_pending):
			var hurt_count := _battle_hurt_count(battle, 0.62)
			if hurt_count >= 2:
				var group_skill := _best_group_heal(skills, mp)
				if not group_skill.is_empty():
					battle._choose_skill(str(group_skill.get("id", "")))
					if str(battle._command_mode) in ["target", "item_target"]:
						battle._target_index = hurt_rank
						battle._confirm_selected_target()
					_battle_round_actors[actor_uid] = true
					return
				var group_item := _best_group_heal_item()
				if not group_item.is_empty():
					battle._choose_item(group_item)
					if str(battle._command_mode) in ["target", "item_target"]:
						battle._target_index = hurt_rank
						battle._confirm_selected_target()
					_battle_round_actors[actor_uid] = true
					return
			var heal_rank := urgent_rank if urgent_rank >= 0 else hurt_rank
			var heal_skill := _best_skill(skills, mp, "heal")
			var heal_est := _estimate_skill_heal(actor, heal_skill)
			var target_max_hp := _ally_max_hp_at_rank(battle, heal_rank)
			var target_ratio := _ally_hp_ratio_at_rank(battle, heal_rank)
			var missing := maxi(1, roundi((1.0 - target_ratio) * float(target_max_hp)))
			if not heal_skill.is_empty() and heal_est >= roundi(float(missing) * 0.5):
				battle._choose_skill(str(heal_skill.get("id", "")))
				if str(battle._command_mode) in ["target", "item_target"]:
					battle._target_index = heal_rank
					battle._confirm_selected_target()
				_battle_round_actors[actor_uid] = true
				return
			var heal_item := _best_heal_item("heal")
			if not heal_item.is_empty():
				battle._choose_item(heal_item)
				if str(battle._command_mode) in ["target", "item_target"]:
					battle._target_index = heal_rank
					battle._confirm_selected_target()
				_battle_round_actors[actor_uid] = true
				return
			if not heal_skill.is_empty():
				battle._choose_skill(str(heal_skill.get("id", "")))
				if str(battle._command_mode) in ["target", "item_target"]:
					battle._target_index = heal_rank
					battle._confirm_selected_target()
				_battle_round_actors[actor_uid] = true
				return
	# 3) Damage.  Multi-target ultimates while both bodies stand; single-target
	# attacks finish the wounded one.
	if living.is_empty():
		return
	var damage_skill: Dictionary = {}
	if living.size() > 1:
		damage_skill = _best_damage_skill(skills, mp, true)
	if damage_skill.is_empty():
		damage_skill = _best_damage_skill(skills, mp, false)
	if not damage_skill.is_empty():
		var skill_target := str(damage_skill.get("target", "enemy"))
		var skill_rank := 0 if skill_target == "all-enemies" else _weakest_enemy_rank(battle)
		battle._choose_skill(str(damage_skill.get("id", "")))
		if str(battle._command_mode) in ["target", "item_target"]:
			battle._target_index = skill_rank
			battle._confirm_selected_target()
		_battle_round_actors[actor_uid] = true
		return
	# 4) Out of MP: refill the real damage dealers instead of idling on a basic
	# attack, because one ultimate is worth several attack turns.
	if _battle_actor_is_top_damage(battle, actor):
		var mana_item := _best_mana_item(actor)
		if not mana_item.is_empty():
			battle._choose_item(mana_item)
			if str(battle._command_mode) in ["target", "item_target"]:
				battle._target_index = _ally_rank_of_uid(battle, actor_uid)
				battle._confirm_selected_target()
			_battle_round_actors[actor_uid] = true
			return
	# 5) Basic attack fallback, aimed at the weakest body.
	var fallback_rank := _weakest_enemy_rank(battle)
	battle._begin_target_mode({"type": "attack"})
	if str(battle._command_mode) in ["target", "item_target"]:
		battle._target_index = fallback_rank
		battle._confirm_selected_target()
	else:
		battle._submit_command({"type": "attack", "target_uid": str(living[fallback_rank].get("uid", ""))})
	_battle_round_actors[actor_uid] = true


func _hero_skills(hero_id: String, actor_level: int) -> Array:
	var skills: Array = []
	var char_def: Dictionary = DataDB.characters.get(hero_id, {})
	var unlocks: Variant = char_def.get("unlocks", [])
	if not (unlocks is Array):
		return skills
	for raw_unlock in unlocks:
		if not (raw_unlock is Dictionary):
			continue
		var unlock: Dictionary = raw_unlock
		if int(unlock.get("level", 0)) > actor_level:
			continue
		var skill: Dictionary = DataDB.skills.get(str(unlock.get("skill", "")), {})
		if not skill.is_empty():
			skills.append(skill)
	return skills


func _ally_damage_potential(ally: Dictionary) -> float:
	var skills := _hero_skills(str(ally.get("id", "")), int(ally.get("level", 1)))
	var atk := float(ally.get("atk", 0))
	var mag := float(ally.get("mag", 0))
	var best := atk * 1.2
	for raw_skill in skills:
		var skill: Dictionary = raw_skill
		var kind := str(skill.get("kind", ""))
		if not (kind in ["physical", "magic", "drain"]):
			continue
		var offense := atk if kind == "physical" else mag
		var targets := 2.0 if str(skill.get("target", "")) == "all-enemies" else 1.0
		var hits := maxi(1, int(skill.get("hits", 1)))
		var score := offense * float(skill.get("power", 0.0)) * float(hits) * targets
		best = maxf(best, score)
	return best


func _battle_healer_uid(battle) -> String:
	var healer := ""
	var lowest := INF
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		var potential := _ally_damage_potential(ally)
		if potential < lowest:
			lowest = potential
			healer = str(ally.get("uid", ""))
	return healer


func _battle_actor_is_top_damage(battle, actor: Dictionary) -> bool:
	var actor_potential := _ally_damage_potential(actor)
	var stronger := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		if str(ally.get("uid", "")) == str(actor.get("uid", "")):
			continue
		if _ally_damage_potential(ally) > actor_potential:
			stronger += 1
	return stronger <= 1


func _battle_hurt_count(battle, threshold: float) -> int:
	var count := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		var max_hp := maxi(1, int(ally.get("max_hp", 1)))
		if float(int(ally.get("hp", 0))) / float(max_hp) < threshold:
			count += 1
	return count


func _ally_hp_ratio_at_rank(battle, rank: int) -> float:
	var seen := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		if seen == rank:
			var max_hp := maxi(1, int(ally.get("max_hp", 1)))
			return float(int(ally.get("hp", 0))) / float(max_hp)
		seen += 1
	return 1.0


func _ally_max_hp_at_rank(battle, rank: int) -> int:
	var seen := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		if seen == rank:
			return maxi(1, int(ally.get("max_hp", 1)))
		seen += 1
	return 1


func _ally_rank_of_uid(battle, uid: String) -> int:
	var seen := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		if str(ally.get("uid", "")) == uid:
			return seen
		seen += 1
	return 0


func _weakest_enemy_rank(battle) -> int:
	var rank := 0
	var best_hp := -1
	var seen := 0
	for enemy in battle._living_enemies():
		var hp := int(enemy.get("hp", 0))
		if best_hp < 0 or hp < best_hp:
			best_hp = hp
			rank = seen
		seen += 1
	return rank


func _best_group_heal(skills: Array, mp: int) -> Dictionary:
	for raw_skill in skills:
		var skill: Dictionary = raw_skill
		if str(skill.get("kind", "")) != "heal":
			continue
		if str(skill.get("target", "")) != "all-allies":
			continue
		if int(skill.get("mp", 0)) <= mp:
			return skill
	return {}


func _estimate_skill_heal(actor: Dictionary, skill: Dictionary) -> int:
	if skill.is_empty():
		return 0
	return maxi(1, roundi(
		float(actor.get("mag", 0)) * float(skill.get("power", 0.0))
		+ float(actor.get("level", 1)) * 2.0
		+ 24.0
	))


func _best_group_heal_item() -> String:
	for raw_id in GameState.inventory.keys():
		var item_id := str(raw_id)
		if GameState.item_count(item_id) <= 0:
			continue
		var item: Dictionary = DataDB.items.get(item_id, {})
		var use: Dictionary = item.get("use", {}) if item.get("use", {}) is Dictionary else {}
		if str(use.get("target", "")) != "all-allies":
			continue
		if float(use.get("hp_pct", 0.0)) > 0.0:
			return item_id
	return ""


func _best_mana_item(actor: Dictionary) -> String:
	var max_mp := maxi(1, int(actor.get("max_mp", 1)))
	var missing := max_mp - int(actor.get("mp", 0))
	var want_full := missing > roundi(float(max_mp) * 0.6)
	var best := ""
	var best_power := -1.0
	for raw_id in GameState.inventory.keys():
		var item_id := str(raw_id)
		if GameState.item_count(item_id) <= 0:
			continue
		var item: Dictionary = DataDB.items.get(item_id, {})
		var use: Dictionary = item.get("use", {}) if item.get("use", {}) is Dictionary else {}
		if str(use.get("kind", "")) != "mana":
			continue
		var power := float(use.get("power", 0))
		if item_id == "orig-item-109" and not want_full:
			continue
		if power > best_power:
			best_power = power
			best = item_id
	return best


func _battle_dead_count(battle) -> int:
	var count := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			count += 1
	return count


func _battle_lowest_ally_rank(battle, threshold: float) -> int:
	var best := threshold
	var rank := -1
	var seen := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			continue
		var max_hp := maxi(1, int(ally.get("max_hp", 1)))
		var ratio := float(int(ally.get("hp", 0))) / float(max_hp)
		if ratio < best:
			best = ratio
			rank = seen
		seen += 1
	return rank


func _best_skill(skills: Array, mp: int, kind: String) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -1.0
	for raw in skills:
		var skill: Dictionary = raw
		if str(skill.get("kind", "")) != kind:
			continue
		if int(skill.get("mp", 0)) > mp:
			continue
		var score := float(skill.get("power", 0.0))
		if str(skill.get("target", "")) == "all-allies":
			score += 0.25
		if score > best_score:
			best_score = score
			best = skill
	return best


func _best_damage_skill(skills: Array, mp: int, aoe: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -1.0
	for raw in skills:
		var skill: Dictionary = raw
		var kind := str(skill.get("kind", ""))
		if not (kind in ["physical", "magic", "drain"]):
			continue
		if int(skill.get("mp", 0)) > mp:
			continue
		var target := str(skill.get("target", ""))
		if aoe and target != "all-enemies":
			continue
		if not aoe and target != "enemy":
			continue
		var hits := maxi(1, int(skill.get("hits", 1)))
		var score := float(skill.get("power", 0.0)) * float(hits)
		if kind == "drain":
			score += 0.15
		if score > best_score:
			best_score = score
			best = skill
	return best


func _best_heal_item(kind: String, min_power: float = 0.0) -> String:
	var best := ""
	var best_power := -1.0
	for raw_id in GameState.inventory.keys():
		if GameState.item_count(str(raw_id)) <= 0:
			continue
		var item: Dictionary = DataDB.items.get(str(raw_id), {})
		var use: Dictionary = item.get("use", {}) if item.get("use", {}) is Dictionary else {}
		var use_kind := str(use.get("kind", ""))
		if use_kind != kind and not (kind == "heal" and use_kind in ["cure", "bless"]):
			continue
		var power := float(use.get("power", 0))
		if use_kind in ["cure", "bless"]:
			power = 9999.0
		if power < min_power:
			continue
		if power > best_power:
			best_power = power
			best = str(raw_id)
	return best


func _battle_lowest_mp_rank(battle, threshold: float) -> int:
	var best := threshold
	var rank := -1
	var seen := 0
	for ally in battle.allies:
		if int(ally.get("hp", 0)) <= 0:
			seen += 1
			continue
		var maximum := maxi(1, int(ally.get("max_mp", 1)))
		var ratio := float(ally.get("mp", 0)) / float(maximum)
		if ratio < best:
			best = ratio
			rank = seen
		seen += 1
	return rank


func _tick_cutscene() -> void:
	var title := str(_main.cutscene_title)
	var line_count := (_main.cutscene_lines as Array).size() if _main.cutscene_lines is Array else 0
	var cutscene_id := _identify_cutscene(title, line_count)
	var signature := cutscene_id + "|" + str(_main.cutscene_index)
	if not _cutscene_seen.has(cutscene_id):
		_cutscene_seen[cutscene_id] = true
		_cutscene_log.append(cutscene_id)
		_checkpoint("cutscene_start", {
			"id": cutscene_id,
			"title": title,
			"lines": line_count,
			"room": str(GameState.current_room),
			"chapter": GameState.chapter,
		})
	# `false` means "completed", not "skipped": next_battle and effects must run.
	_main._finish_cutscene(false)
	_checkpoint("cutscene_end", {
		"id": cutscene_id,
		"flags": _story_flags(),
		"chapter": GameState.chapter,
		"party": GameState.party_heroes(),
	})
	_apply_story_assist()


func _tick_game_over() -> void:
	var room := str(GameState.current_room)
	_death_counts_by_room[room] = int(_death_counts_by_room.get(room, 0)) + 1
	_deaths.append({
		"room": room,
		"phase": str(_phases[_phase_index].get("key", "")) if _phase_index < _phases.size() else "",
		"chapter": GameState.chapter,
		"party": _party_snapshot(),
		"count_at_room": int(_death_counts_by_room[room]),
	})
	_checkpoint("death", _deaths[_deaths.size() - 1])
	var count := int(_death_counts_by_room[room])
	var phase_index_ok := _phase_index < _phases.size()
	var phase_room := str(_phases[_phase_index].get("room", "")) if phase_index_ok else ""
	var phase_is_boss := phase_index_ok and bool(_phases[_phase_index].get("event", false)) and room == phase_room
	if _assist and phase_is_boss and count >= 2 and _party_max_level() >= 25 and _party_min_level() >= 25:
		if not bool(_boss_prepared_rooms.get(room, false)):
			# Distinguish "the boss is impossible" from "the route did not
			# collect enough gear".  A prepared retry uses every equipment
			# piece and a stocked bag, both clearly logged as assumptions.
			_boss_prepared_rooms[room] = true
			_prepare_boss_attempt()
			_add_issue("high", "boss_requires_prepared_gear", "%s 的剧情 Boss 需要集齐装备与补给才能击破；满级但路线装备不足时仍会战败" % room)
		else:
			_add_issue("blocker", "boss_unwinnable_max_level", "%s 的剧情 Boss 在全员 Lv.25（等级上限）且集齐全部装备与补给后仍连续战败 %d 次；自动/技能驱动的满级队伍也无法击破" % [
				room, count
			])
			_mark_stuck("boss_unwinnable_max_level", "%s 满级仍无法击破剧情 Boss" % room)
			_finish("partial")
			return
	if count >= 3 and not _assist:
		if phase_is_boss:
			_add_issue("blocker", "boss_unwinnable_natural", "在 %s 连续战败 %d 次；自然路线等级/队伍不足" % [room, count])
			_mark_stuck("repeated_defeat", "连续战败于 %s" % room)
			_finish("partial")
			return
		_farm_blacklist[room] = _party_min_level()
		_farm_retreats += 1
		if _farm_retreats >= 5:
			_add_issue("blocker", "farm_rooms_exhausted", "自然路线连续换房刷怪仍无法战胜任何安全房间")
			_mark_stuck("farm_rooms_exhausted", "没有可用的刷怪房间")
			_finish("partial")
			return
		var current_phase: Dictionary = _phases[_phase_index] if _phase_index < _phases.size() else {}
		var safer := _best_farm_room(_party_min_level(), current_phase)
		_add_issue("high", "farm_room_retreat", "%s 的怪物超出队伍实力，改去更安全的房间刷怪" % room)
		_farm_battles = 0
		_farm_room = safer
	if count >= 6:
		_add_issue("blocker", "repeated_defeat", "在 %s 战败 %d 次，停止重试" % [room, count])
		_mark_stuck("repeated_defeat", "持续战败于 %s" % room)
		_finish("partial")
		return
	if _assist and count >= 2:
		# Deterministic recovery for a harness run: top up the active party to
		# the current phase's target level, clearly logged as an assumption.
		if _phase_index < _phases.size():
			var phase: Dictionary = _phases[_phase_index]
			_level_assist(int(phase.get("need_level", 1)) + 2, "repeated_defeat")
	_main._retry_from_sanctuary()
	_current_battle = null
	_current_battle_logged = false
	_farm_active = false
	await get_tree().process_frame


func _tick_ending() -> void:
	if not _ending_seen:
		_ending_seen = true
		_checkpoint("ending", {
			"chapter": GameState.chapter,
			"party": _party_snapshot(),
			"gold": GameState.gold,
			"visited": GameState.visited.size(),
		})
		_add_issue("info", "ending_reached", "已触发通关结局画面（draculaDefeated）")
	if not _postgame_resumed:
		# The game intentionally removes the world for the ending.  Continue the
		# same save through the title screen to exercise the post-game route.
		_postgame_resumed = true
		_main._return_to_title()
		await get_tree().process_frame
		await get_tree().process_frame
		if GameState.has_save():
			_main._continue_game()
			_checkpoint("postgame_resume", {"chapter": GameState.chapter, "room": str(GameState.current_room)})
		else:
			_add_issue("high", "postgame_save_missing", "结局后没有可继续的存档")
			_mark_stuck("postgame_save_missing", "ending reached, but no save can resume the time-gate milestone")
			_finish("partial")
		return
	if _sweep and _phase_index < _phases.size() and _ending_resumes < 3:
		# The time gate finale replays the ending; when sweep phases remain,
		# reload the save again so the room tour still happens.
		_ending_resumes += 1
		_main._return_to_title()
		await get_tree().process_frame
		await get_tree().process_frame
		if GameState.has_save():
			_main._continue_game()
			_checkpoint("postgame_resume", {
				"chapter": GameState.chapter,
				"room": str(GameState.current_room),
				"resume_index": _ending_resumes,
			})
			return
	for phase in _phases:
		if not bool(phase.get("sweep", false)) and not _phase_flags_ok(phase):
			_mark_stuck("ending_before_milestone", str(phase.get("key", "")))
			_finish("partial")
			return
	_finish("completed")


# ---------------------------------------------------------------------------
# Route graph + movement
# ---------------------------------------------------------------------------

func _route_to_room(target_room: String) -> void:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	if str(world.current_room_id) == target_room:
		return
	var path := _room_bfs(str(world.current_room_id), target_room)
	var phase_room := str(_phases[_phase_index].get("room", "")) if _phase_index < _phases.size() else ""
	var phase_is_sweep := _phase_index < _phases.size() and bool(_phases[_phase_index].get("sweep", false))
	if path.is_empty():
		var blocked := _blocked_exits_from(str(world.current_room_id), target_room)
		if phase_is_sweep:
			# A sweep room can be sealed by a story door that this run never
			# opened.  Record it and keep walking instead of ending the run.
			_assumptions.append({
				"kind": "sweep_skip",
				"room": target_room,
				"from": str(world.current_room_id),
				"blocked": blocked,
				"reason": "no usable exit chain during this run",
			})
			_checkpoint("sweep_skip", {"room": target_room, "from": str(world.current_room_id)})
			_advance_phase()
			return
		_add_issue("blocker", "room_unreachable", "无法从 %s 到达 %s；受阻出口=%s" % [
			str(world.current_room_id), target_room, str(blocked)
		])
		if _assist and target_room == phase_room:
			# The data contains doors that are physically covered by another
			# exit tile (see exit_occluded).  Assist mode jumps straight to the
			# story room instead of pretending the walk is possible, and the
			# report keeps both the blocker and the bypass on record.
			var room_data: Dictionary = DataDB.room(target_room)
			var spawn := _tile_from_array(room_data.get("spawn_tile", [0, 0]), Vector2i(0, 0))
			_assumptions.append({
				"kind": "door_bypass",
				"room": target_room,
				"from": str(world.current_room_id),
				"reason": "no walkable exit chain exists; activate the story room directly",
			})
			_checkpoint("door_bypass", {
				"from": str(world.current_room_id),
				"to": target_room,
				"spawn": str(spawn),
			})
			world._activate_room(target_room, spawn, "down", true, true, true)
			for _i in range(4):
				await get_tree().process_frame
			return
		_mark_stuck("room_unreachable", "从 %s 到 %s 无可满足的出口" % [str(world.current_room_id), target_room])
		_finish("partial")
		return
	var next_room := str(path[1]) if path.size() > 1 else target_room
	var exit_data := _first_route_exit if not _first_route_exit.is_empty() else _choose_exit(str(world.current_room_id), next_room)
	var phase_target := target_room == phase_room
	if exit_data.is_empty():
		if phase_is_sweep:
			_assumptions.append({
				"kind": "sweep_skip",
				"room": target_room,
				"from": str(world.current_room_id),
				"reason": "exit data unusable during this run",
			})
			_checkpoint("sweep_skip", {"room": target_room, "from": str(world.current_room_id)})
			_advance_phase()
			return
		_add_issue("blocker", "exit_lookup_failed", "%s -> %s 的出口数据缺失或不可用" % [str(world.current_room_id), next_room])
		if _assist and phase_target:
			var room_data: Dictionary = DataDB.room(target_room)
			var spawn := _tile_from_array(room_data.get("spawn_tile", [0, 0]), Vector2i(0, 0))
			_assumptions.append({
				"kind": "door_bypass",
				"room": target_room,
				"from": str(world.current_room_id),
				"reason": "exit data unusable; activate the story room directly",
			})
			_checkpoint("door_bypass", {"from": str(world.current_room_id), "to": target_room, "spawn": str(spawn)})
			world._activate_room(target_room, spawn, "down", true, true, true)
			for _i in range(4):
				await get_tree().process_frame
			return
		_mark_stuck("exit_lookup_failed", "出口数据缺失")
		_finish("partial")
		return
	await _walk_through_exit(exit_data, next_room)


func _walk_through_exit(exit_data: Dictionary, expected_room: String) -> void:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	var from_room := str(world.current_room_id)
	var tiles: Array[Vector2i] = []
	var main_tile := _tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
	if main_tile.x >= 0:
		tiles.append(main_tile)
	for raw in exit_data.get("tiles", []) if exit_data.get("tiles", []) is Array else []:
		var t := _tile_from_array(raw, Vector2i(-1, -1))
		if t.x >= 0 and not tiles.has(t):
			tiles.append(t)
	if tiles.is_empty():
		_add_issue("high", "exit_without_tile", "%s -> %s 出口没有 tile" % [from_room, expected_room])
		_mark_stuck("exit_without_tile", from_room)
		_finish("partial")
		return
	var target_tile := Vector2i(-1, -1)
	var reachable_but_occluded := false
	for tile in tiles:
		# Only the chosen door may be stepped on.  Foreign exit tiles on the way
		# are treated as walls, otherwise the engine fires the other door first.
		var door_path := _find_tile_path(world.room, world.player_tile, tile, false, true, [tile])
		if door_path.size() > 0 or world.player_tile == tile:
			target_tile = tile
			break
		if _find_tile_path(world.room, world.player_tile, tile, false, true).size() > 0:
			reachable_but_occluded = true
	if target_tile.x < 0:
		if reachable_but_occluded:
			var blockers := _foreign_exit_tiles_near(world.room, tiles)
			_add_issue("blocker", "exit_occluded", "%s -> %s 的出口 %s 被其他出口格 %s 独占，玩家只能先触发别的门" % [
				from_room, expected_room, str(exit_data.get("tile", [])), str(blockers)
			])
			_mark_stuck("exit_occluded", "%s -> %s tile=%s blockers=%s" % [
				from_room, expected_room, str(exit_data.get("tile", [])), str(blockers)
			])
		else:
			_add_issue("blocker", "exit_tile_unreachable", "%s -> %s 出口 tile %s 在房间内不可达" % [
				from_room, expected_room, str(exit_data.get("tile", []))
			])
			_mark_stuck("exit_tile_unreachable", "%s tile=%s" % [from_room, str(exit_data.get("tile", []))])
		_finish("partial")
		return
	var exit_dir: String = world._exit_step_direction(exit_data)
	# If an arrival tile happened to be an exit trigger, step inside and back so
	# the engine, not the harness, owns the transition.
	if world.player_tile == target_tile:
		var inside := target_tile
		if not exit_dir.is_empty():
			var inside_candidate := target_tile - _vec_from_dir(exit_dir)
			if _tile_walkable(world.room, inside_candidate):
				inside = inside_candidate
		var step_dir := ""
		if inside != target_tile:
			step_dir = _dir_from_delta(inside - target_tile)
		if step_dir.is_empty():
			step_dir = _open_neighbour_dir(world.room, target_tile)
		if not step_dir.is_empty():
			world._try_step(step_dir)
			var frames0 := 0
			while bool(world._moving) and frames0 < 120:
				await get_tree().process_frame
				frames0 += 1
			if world.player_tile != target_tile and not world._transitioning:
				world._try_step(_dir_from_delta(target_tile - world.player_tile))
				var frames1 := 0
				while bool(world._moving) and frames1 < 120:
					await get_tree().process_frame
					frames1 += 1
	var ok := await _walk_to_tile(target_tile, "exit", target_tile, exit_dir)
	if not ok:
		return
	# Combat / cutscene / encounter flash can interrupt the walk.  Never report
	# an exit failure while one of those is actually taking over.
	if _main.battle_scene != null or _main.overlay_kind == "cutscene" or _main.overlay_kind == "game_over":
		return
	if world == null or not is_instance_valid(world) or world._encounter_locked or world._transitioning:
		return
	if str(world.current_room_id) == from_room:
		_add_issue("blocker", "exit_not_triggered", "%s 的出口 tile=%s 已踩上但房间未切换（目标 %s）" % [
			from_room, str(target_tile), expected_room
		])
		_mark_stuck("exit_not_triggered", "%s tile=%s" % [from_room, str(target_tile)])
		_finish("partial")
		return
	if str(world.current_room_id) != expected_room:
		_add_issue("high", "exit_misfire", "%s 的 tile=%s 误触到 %s，期望 %s" % [
			from_room, str(target_tile), str(world.current_room_id), expected_room
		])


func _walk_to_event_adjacency(room_id: String) -> void:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	var event_tile := _event_tile(room_id)
	var candidates: Array[Vector2i] = [
		event_tile,
		event_tile + Vector2i.UP,
		event_tile + Vector2i.DOWN,
		event_tile + Vector2i.LEFT,
		event_tile + Vector2i.RIGHT,
	]
	var target := Vector2i(-1, -1)
	for tile in candidates:
		if tile == world.player_tile:
			target = tile
			break
		if _find_tile_path(world.room, world.player_tile, tile, false, true).size() > 0:
			target = tile
			break
	if target.x < 0:
		_add_issue("blocker", "event_unreachable", "%s event_tile=%s 附近没有可站立/可达格子" % [room_id, str(event_tile)])
		_mark_stuck("event_unreachable", "%s tile=%s" % [room_id, str(event_tile)])
		_finish("partial")
		return
	await _walk_to_tile(target, "event_adjacency")


func _walk_to_tile(
	target: Vector2i,
	reason: String,
	allowed_exit_tile: Vector2i = Vector2i(-1, -1),
	final_step_dir: String = ""
) -> bool:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return false
	var room_before := str(world.current_room_id)
	var allow_exits := allowed_exit_tile.x >= 0
	var allowed: Array = [allowed_exit_tile] if allow_exits else []
	var empty_waits := 0
	var guard := 0
	while guard < 600:
		guard += 1
		if world != _main.world or world == null or not is_instance_valid(world):
			return false
		if str(world.current_room_id) != room_before:
			return true
		if not world._can_accept_world_input():
			return false
		if world.player_tile == target and final_step_dir.is_empty():
			return true
		var path: Array[Vector2i] = []
		if not final_step_dir.is_empty():
			# Doors ignore a step that comes from outside (the engine treats it
			# as re-entering the room).  Approach the trigger tile from the tile
			# inside the room and take the final step along the door direction.
			var step_vec: Vector2i = _vec_from_dir(final_step_dir)
			var pre: Vector2i = target - step_vec
			if world.player_tile == pre:
				path = [target]
			elif _tile_walkable(world.room, pre):
				var prefix := _find_tile_path(world.room, world.player_tile, pre, true, allow_exits, allowed)
				if prefix.is_empty():
					prefix = _find_tile_path(world.room, world.player_tile, pre, false, allow_exits, allowed)
				if not prefix.is_empty() and not prefix.has(target):
					path = prefix
					path.append(target)
		if path.is_empty():
			path = _find_tile_path(world.room, world.player_tile, target, true, allow_exits, allowed)
		if path.is_empty():
			# A roamer parked in a one-tile corridor can make the "avoid all
			# monsters" route impossible.  Visible-monster contact is part of the
			# game, so fall back to a path that may walk into one and fight.
			path = _find_tile_path(world.room, world.player_tile, target, false, allow_exits, allowed)
		if path.is_empty():
			empty_waits += 1
			if empty_waits > 90:
				return false
			await get_tree().process_frame
			continue
		empty_waits = 0
		var next: Vector2i = path[0]
		var delta = next - world.player_tile
		var dir := _dir_from_delta(delta)
		if dir.is_empty():
			return false
		world._try_step(dir)
		var frames := 0
		while bool(world._moving) and frames < 180:
			await get_tree().process_frame
			frames += 1
			if world == null or not is_instance_valid(world):
				return false
		if frames >= 180:
			_step_timeout_count += 1
			_add_issue("high", "step_timeout", "在 %s 走向 %s 的单步超过 180 帧" % [room_before, str(target)])
			return false
		if str(world.current_room_id) != room_before:
			return true
		if world._hud != null and world._hud.is_message_open():
			world._hud.close_message(true)
			return false
		if world._transitioning or world._paused or world._overlay_open:
			return true
		if world._encounter_locked:
			return true
	return false


func _route_next_step_tokens() -> void:
	pass


func _room_bfs(from_room: String, target_room: String) -> Array[String]:
	_first_route_exit = {}
	if from_room == target_room:
		return [from_room]
	var starting_scene := _routing_scene(from_room)
	var first := "%s:%d" % [from_room, starting_scene]
	var queue: Array[Dictionary] = [{"room": from_room, "scene": starting_scene, "key": first}]
	var parent: Dictionary = {first: {}}
	var head := 0
	while head < queue.size():
		var state: Dictionary = queue[head]
		head += 1
		var room := str(state["room"])
		var scene := int(state["scene"])
		for raw_exit in DataDB.room(room).get("exits", []):
			if not (raw_exit is Dictionary):
				continue
			var exit_data := _effective_exit(room, raw_exit, scene)
			var next := str(exit_data.get("room", ""))
			if next.is_empty() or DataDB.room(next).is_empty() or not _exit_usable(room, exit_data, false, head != 1):
				continue
			var next_scene := int(exit_data.get("originalTargetScene", exit_data.get("target_scene", -1)))
			if next_scene <= 0:
				next_scene = _routing_scene(next, false)
			var next_key := "%s:%d" % [next, next_scene]
			if parent.has(next_key):
				continue
			parent[next_key] = {"from": state["key"], "room": room, "exit": exit_data}
			if next == target_room:
				var path: Array[String] = [next]
				var edge: Dictionary = parent[next_key]
				while not edge.is_empty():
					path.push_front(str(edge["room"]))
					_first_route_exit = edge["exit"]
					edge = parent[edge["from"]]
				return path
			queue.append({"room": next, "scene": next_scene, "key": next_key})
	return []


func _routing_scene(room_id: String, use_current: bool = true) -> int:
	if use_current and room_id == GameState.current_room and GameState.current_original_scene > 0:
		return GameState.current_original_scene
	var detected := int(DataDB.active_scene_for_room(room_id))
	return detected if detected > 0 else int(DataDB.room(room_id).get("primary_scene", -1))


func _exit_requirement_ok(exit_data: Dictionary) -> bool:
	if not bool(GameState.meets_requirement(exit_data.get("requires", {})).get("ok", false)):
		return false
	var unlock: Dictionary = exit_data.get("unlock", {})
	var flag := str(unlock.get("flag", ""))
	var trigger := int(unlock.get("originalTrigger", -1))
	if bool(GameState.flags.get(flag, false)) or (trigger >= 0 and bool(GameState.flags.get("original-event-%d" % trigger, false))):
		return true
	return unlock.is_empty() or bool(GameState.meets_requirement(unlock.get("requires", {})).get("ok", false))


func _effective_exit(from_room: String, raw_exit: Dictionary, scene: int = -1) -> Dictionary:
	var world = _main.world if _main != null else null
	if scene < 0:
		scene = _routing_scene(from_room)
	if world != null and is_instance_valid(world) and str(world.current_room_id) == from_room and scene == _routing_scene(from_room):
		return world._resolve_original_portal(raw_exit)
	if bool(raw_exit.get("sceneSpecific", false)) and int(raw_exit.get("originalSourceScene", -1)) != scene:
		return {}
	for route in raw_exit.get("originalRoutes", []):
		if int(route.get("originalSourceScene", -1)) != scene:
			continue
		if world != null and world._portal_guards_match(route.get("guards", [])):
			return raw_exit.merged(route, true)
	return {} if bool(raw_exit.get("routeRequired", false)) else raw_exit


func _choose_exit(from_room: String, target_room: String) -> Dictionary:
	var room_data: Dictionary = DataDB.room(from_room)
	var exits_value: Variant = room_data.get("exits", [])
	if not (exits_value is Array):
		return {}
	for raw_exit in exits_value:
		if not (raw_exit is Dictionary):
			continue
		var exit_data := _effective_exit(from_room, raw_exit)
		if str(exit_data.get("room", "")) == target_room and _exit_usable(from_room, exit_data):
			return exit_data
	return {}


func _blocked_exits_from(from_room: String, target_room: String) -> Array:
	# Report exits visible from rooms reachable without any further flag, and
	# why each one is closed.
	var reachable := {}
	var queue: Array[String] = [from_room]
	reachable[from_room] = true
	var head := 0
	while head < queue.size():
		var room := queue[head]
		head += 1
		var room_data: Dictionary = DataDB.room(room)
		var exits_value: Variant = room_data.get("exits", [])
		if not (exits_value is Array):
			continue
		for raw_exit in exits_value:
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			var next := str(exit_data.get("room", ""))
			if next.is_empty() or reachable.has(next):
				continue
			if _exit_usable(room, exit_data):
				reachable[next] = true
				queue.append(next)
	var blocked: Array = []
	for room in reachable.keys():
		var room_data: Dictionary = DataDB.room(str(room))
		for raw_exit in room_data.get("exits", []) if room_data.get("exits", []) is Array else []:
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			var next := str(exit_data.get("room", ""))
			if next.is_empty() or reachable.has(next):
				continue
			if _exit_requirement_ok(exit_data) and _exit_usable(str(room), exit_data):
				continue
			var req_value: Variant = exit_data.get("requires", {})
			var req: Dictionary = req_value if req_value is Dictionary else {}
			var missing := []
			if not _exit_requirement_ok(exit_data):
				for flag in req.get("flags", []):
					if not bool(GameState.flags.get(str(flag), false)):
						missing.append("flag:" + str(flag))
				for item in req.get("items", []):
					if GameState.item_count(str(item)) < 1:
						missing.append("item:" + str(item))
			else:
				missing.append("occluded_exit_tile")
			blocked.append({
				"from": str(room),
				"to": next,
				"requires": req,
				"missing": missing,
			})
			if blocked.size() >= 12:
				return blocked
	return blocked


func _find_tile_path(
	room_data: Dictionary,
	start: Vector2i,
	target: Vector2i,
	avoid_roamers: bool = false,
	allow_exit_tiles: bool = false,
	allowed_exit_tiles: Array = []
) -> Array[Vector2i]:
	if start == target:
		return []
	if not _tile_walkable(room_data, target):
		return []
	var roamer_tiles := _roamer_tiles() if avoid_roamers else {}
	var queue: Array[Vector2i] = [start]
	var parent: Dictionary = {start: start}
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if cur == target:
			break
		for d in dirs:
			var nxt: Vector2i = cur + d
			if parent.has(nxt):
				continue
			if not _tile_walkable(room_data, nxt):
				continue
			if avoid_roamers and nxt != target and roamer_tiles.has(nxt):
				continue
			# Exit trigger tiles are one-way doors: stepping on any of them runs
			# that exit immediately, even if it is not the one we wanted.  A
			# route to a chosen exit must therefore treat every other exit tile
			# as solid.  `allowed_exit_tiles` whitelists the door we do want.
			if nxt != target and _tile_is_exit(room_data, nxt):
				if not allow_exit_tiles:
					continue
				if not allowed_exit_tiles.is_empty() and not allowed_exit_tiles.has(nxt):
					continue
			parent[nxt] = cur
			queue.append(nxt)
	if not parent.has(target):
		return []
	var path: Array[Vector2i] = []
	var cursor := target
	while cursor != start:
		path.push_front(cursor)
		cursor = parent[cursor]
	return path


func _tile_walkable(room_data: Dictionary, tile: Vector2i) -> bool:
	var world = _main.world if _main != null else null
	if world != null and is_instance_valid(world) and str(world.current_room_id) == str(room_data.get("id", "")) and world.has_method("_is_tile_walkable_in"):
		return bool(world._is_tile_walkable_in(room_data, tile))
	# Fallback used only before the world exists.
	var width := int(room_data.get("width", 0))
	var height := int(room_data.get("height", 0))
	if tile.x < 0 or tile.y < 0 or tile.x >= width or tile.y >= height:
		return false
	var solid_value: Variant = room_data.get("solid", [])
	if not (solid_value is Array) or tile.y >= (solid_value as Array).size():
		return false
	var row := str((solid_value as Array)[tile.y])
	return tile.x < row.length() and row.substr(tile.x, 1) != "1"


func _tile_is_exit(room_data: Dictionary, tile: Vector2i) -> bool:
	var exits_value: Variant = room_data.get("exits", [])
	if not (exits_value is Array):
		return false
	for raw in exits_value:
		if not (raw is Dictionary):
			continue
		var exit_data: Dictionary = raw
		if _tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1)) == tile:
			return true
		for raw_tile in exit_data.get("tiles", []) if exit_data.get("tiles", []) is Array else []:
			if _tile_from_array(raw_tile, Vector2i(-1, -1)) == tile:
				return true
	return false


func _foreign_exit_tiles_near(room_data: Dictionary, targets: Array) -> Array:
	var result: Array = []
	var exits_value: Variant = room_data.get("exits", [])
	if not (exits_value is Array):
		return result
	for raw in exits_value:
		if not (raw is Dictionary):
			continue
		var exit_data: Dictionary = raw
		var exit_tiles: Array[Vector2i] = []
		var main_tile := _tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
		if main_tile.x >= 0:
			exit_tiles.append(main_tile)
		for raw_tile in exit_data.get("tiles", []) if exit_data.get("tiles", []) is Array else []:
			var t := _tile_from_array(raw_tile, Vector2i(-1, -1))
			if t.x >= 0 and not exit_tiles.has(t):
				exit_tiles.append(t)
		for t in exit_tiles:
			if targets.has(t):
				continue
			for raw_target in targets:
				var target: Vector2i = raw_target
				var dx := absi(t.x - target.x)
				var dy := absi(t.y - target.y)
				if dx + dy <= 1:
					var entry := {"tile": [t.x, t.y], "exit": str(exit_data.get("room", ""))}
					if not result.has(entry):
						result.append(entry)
	return result


func _open_neighbour_dir(room_data: Dictionary, tile: Vector2i) -> String:
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var nxt: Vector2i = tile + d
		if _tile_walkable(room_data, nxt) and not _tile_is_exit(room_data, nxt):
			return _dir_from_delta(d)
	return ""


func _exit_usable(room_id: String, exit_data: Dictionary, ignore_requirement: bool = false, from_spawn: bool = false) -> bool:
	# An exit is usable only if one of its trigger tiles can be reached without
	# stepping on any other exit trigger tile first.
	if not ignore_requirement and not _exit_requirement_ok(exit_data):
		return false
	var room_data: Dictionary = DataDB.room(room_id)
	var start := Vector2i(-1, -1)
	var world = _main.world if _main != null else null
	var is_current := not from_spawn and world != null and is_instance_valid(world) and str(world.current_room_id) == room_id
	if is_current:
		start = world.player_tile
	else:
		start = _tile_from_array(room_data.get("spawn_tile", []), Vector2i(-1, -1))
		if _exit_cache_hits.has(room_id):
			for raw in _exit_cache_hits[room_id]:
				var cached: Dictionary = raw
				if str(cached.get("room", "")) == str(exit_data.get("room", "")) and cached.get("tile") == exit_data.get("tile"):
					return bool(cached.get("ok", false))
	if start.x < 0:
		return false
	var tiles: Array[Vector2i] = []
	var main_tile := _tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
	if main_tile.x >= 0:
		tiles.append(main_tile)
	for raw in exit_data.get("tiles", []) if exit_data.get("tiles", []) is Array else []:
		var t := _tile_from_array(raw, Vector2i(-1, -1))
		if t.x >= 0 and not tiles.has(t):
			tiles.append(t)
	var ok := false
	for t in tiles:
		if t == start or _find_tile_path(room_data, start, t, false, true, [t]).size() > 0:
			ok = true
			break
	if not is_current:
		if not _exit_cache_hits.has(room_id):
			_exit_cache_hits[room_id] = []
		_exit_cache_hits[room_id].append({"room": str(exit_data.get("room", "")), "tile": exit_data.get("tile"), "ok": ok})
	return ok


func _roamer_tiles() -> Dictionary:
	var result := {}
	var world = _main.world if _main != null else null
	if world == null or not is_instance_valid(world):
		return result
	var roamers: Variant = world._roam_monsters
	if not (roamers is Array):
		return result
	for raw in roamers:
		if raw is Dictionary:
			var tile_value: Variant = (raw as Dictionary).get("tile", Vector2i(-1, -1))
			if tile_value is Vector2i and (tile_value as Vector2i).x >= 0:
				result[tile_value] = true
	return result


func _dir_from_delta(delta: Vector2i) -> String:
	if delta == Vector2i.UP:
		return "up"
	if delta == Vector2i.DOWN:
		return "down"
	if delta == Vector2i.LEFT:
		return "left"
	if delta == Vector2i.RIGHT:
		return "right"
	return ""


func _norm_dir(direction: String) -> String:
	match direction.to_lower():
		"north", "up", "n":
			return "up"
		"south", "down", "s":
			return "down"
		"east", "right", "e":
			return "right"
		"west", "left", "w":
			return "left"
	return ""


func _vec_from_dir(direction: String) -> Vector2i:
	match _norm_dir(direction):
		"up":
			return Vector2i.UP
		"down":
			return Vector2i.DOWN
		"left":
			return Vector2i.LEFT
		"right":
			return Vector2i.RIGHT
	return Vector2i.ZERO


# ---------------------------------------------------------------------------
# Boss events / story data
# ---------------------------------------------------------------------------

func _room_event(room_id: String) -> Dictionary:
	var room_data: Dictionary = DataDB.room(room_id)
	var ev_value: Variant = room_data.get("event", {})
	if ev_value is Dictionary and not (ev_value as Dictionary).is_empty():
		return ev_value
	return {}


func _event_pending(event_data: Dictionary) -> bool:
	var flag := str(event_data.get("flag", ""))
	return flag.is_empty() or not bool(GameState.flags.get(flag, false))


func _event_tile(room_id: String) -> Vector2i:
	var room_data: Dictionary = DataDB.room(room_id)
	return _tile_from_array(room_data.get("event_tile", []), Vector2i(-1, -1))


func _adjacent_to_tile(a: Vector2i, b: Vector2i) -> bool:
	var dx := absi(a.x - b.x)
	var dy := absi(a.y - b.y)
	return dx + dy <= 1 and dx <= 1 and dy <= 1


func _engage_room_event(room_id: String, event_data: Dictionary) -> void:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	if _boss_watch_active:
		# One interaction per boss event; _update_boss_watch() judges the result.
		return
	if not _adjacent_to_tile(world.player_tile, _event_tile(room_id)):
		await _walk_to_event_adjacency(room_id)
		return
	_checkpoint("event_trigger", {
		"room": room_id,
		"event": str(event_data.get("id", "")),
		"encounter": str(event_data.get("encounter", "")),
		"flag": str(event_data.get("flag", "")),
		"tile": str(world.player_tile),
		"party_levels": _active_levels(),
	})
	var encounter_id := str(event_data.get("encounter", ""))
	world._try_step(world._direction_from_delta(Vector2(_event_tile(room_id) - world.player_tile)))
	if encounter_id.is_empty():
		# Non-battle event: wait for the cutscene or message it may open.
		for _i in range(8):
			await get_tree().process_frame
			if _main == null:
				return
			if _main.overlay_kind == "cutscene" and _main.active_overlay != null:
				return
			if world == null or not is_instance_valid(world):
				return
			if world._hud != null and world._hud.is_message_open():
				world._hud.close_message(true)
				return
		if world != null and is_instance_valid(world) and not world._transitioning:
			_add_issue("high", "event_not_triggered", "%s 的 Boss 事件 %s 交互后无反应" % [
				room_id, str(event_data.get("id", ""))
			])
		return
	# The real path is encounter flash -> boss_requested -> optional pre-battle
	# cutscene -> _resolve_boss_encounter -> _start_battle.  Whether the fight
	# actually starts is decided a few frames later (after the flash and any
	# pre-battle cutscene), so watch it instead of assuming either outcome.
	_boss_watch_active = true
	_boss_watch_event = event_data.duplicate(true)
	_boss_watch_activity = false
	_boss_watch_idle = 0


func _update_boss_watch() -> void:
	if not _boss_watch_active:
		return
	if _main == null:
		_boss_watch_active = false
		return
	if _main.battle_scene != null:
		_boss_watch_active = false
		return
	if _main.overlay_kind == "game_over" or _main.overlay_kind == "ending":
		_boss_watch_active = false
		return
	if _main.overlay_kind == "cutscene" and _main.active_overlay != null:
		_boss_watch_activity = true
		return
	if _main.pending_boss_event is Dictionary and not (_main.pending_boss_event as Dictionary).is_empty():
		_boss_watch_activity = true
		return
	if not _boss_watch_activity:
		return  # encounter flash has not resolved yet
	_boss_watch_idle += 1
	if _boss_watch_idle < 4:
		return
	_boss_watch_active = false
	var event_data: Dictionary = _boss_watch_event
	_boss_watch_event = {}
	var room_id := str(GameState.current_room)
	_add_issue("blocker", "boss_encounter_resolver_crash", "%s 的 Boss 事件 %s 交互后未进入战斗（_resolve_boss_encounter / boss 事件分发失效）" % [
		room_id, str(event_data.get("id", ""))
	])
	if not _assist:
		_mark_stuck("boss_event_no_battle", room_id)
		_finish("partial")
		return
	_assumptions.append({
		"kind": "boss_event_workaround",
		"room": room_id,
		"event": str(event_data.get("id", "")),
		"encounter": str(event_data.get("encounter", "")),
		"reason": "the real interaction did not start the fight after its cutscene; start the encounter through pending_boss_event",
	})
	_pending_boss_event = event_data


func _resolve_boss_encounter_safe(event_data: Dictionary) -> String:
	var variants_value: Variant = event_data.get("encounter_variants", [])
	if variants_value is Array:
		for raw_variant in (variants_value as Array):
			if not (raw_variant is Dictionary):
				continue
			var variant: Dictionary = raw_variant
			var requirement: Dictionary = variant.get("requires", {}) if variant.get("requires", {}) is Dictionary else {}
			if bool(GameState.meets_requirement(requirement).get("ok", false)):
				return str(variant.get("encounter", ""))
	return str(event_data.get("encounter", ""))


func _start_workaround_boss() -> void:
	var event_data := _pending_boss_event.duplicate(true)
	_pending_boss_event.clear()
	var encounter_id := _resolve_boss_encounter_safe(event_data)
	if encounter_id.is_empty() or not DataDB.encounters.has(encounter_id):
		_add_issue("high", "boss_encounter_missing", "Boss 事件 %s 的 encounter=%s 不存在" % [
			str(event_data.get("id", "")), encounter_id
		])
		return
	_checkpoint("boss_workaround_start", {
		"room": str(GameState.current_room),
		"event": str(event_data.get("id", "")),
		"encounter": encounter_id,
		"party_levels": _active_levels(),
	})
	_main.pending_boss_event = event_data
	_main._start_battle(encounter_id, {"boss": true, "event": event_data})


func _identify_cutscene(title: String, line_count: int) -> String:
	var cutscenes_value: Variant = DataDB.story.get("cutscenes", {})
	if cutscenes_value is Dictionary:
		var cutscenes: Dictionary = cutscenes_value
		for raw_id in cutscenes.keys():
			var scene: Dictionary = cutscenes[raw_id]
			var scene_title := str(scene.get("title", ""))
			var lines: Array = scene.get("lines", [])
			if scene_title == title and lines.size() == line_count:
				return str(raw_id)
		for raw_id in cutscenes.keys():
			var scene: Dictionary = cutscenes[raw_id]
			if str(scene.get("title", "")) == title:
				return str(raw_id)
	return "unknown:" + title


func _story_flags() -> Array:
	var result: Array = []
	for key in GameState.flags.keys():
		if str(key).begins_with("sigil") or str(key) in [
			"draculaDefeated", "asuraJoined", "williamFreed", "iceApostleDefeated",
			"fireApostleDefeated", "demonCrossDefeated", "aliceDefeated", "timeGateDukeDefeated",
		] or str(key).begins_with("throne"):
			result.append(str(key))
	result.sort()
	return result


func _phase_flags_ok(phase: Dictionary) -> bool:
	var flags_value: Variant = phase.get("flags", [])
	if not (flags_value is Array):
		return true
	for flag in flags_value:
		if not bool(GameState.flags.get(str(flag), false)):
			return false
	return true


# ---------------------------------------------------------------------------
# Level / farming
# ---------------------------------------------------------------------------

func _active_levels() -> Dictionary:
	var levels := {}
	for hero_id in GameState.active_heroes():
		levels[str(hero_id)] = int(GameState.party.get(hero_id, {}).get("level", 1))
	return levels


func _party_snapshot() -> Dictionary:
	var snap := {}
	for hero_id in GameState.party_heroes():
		var hero: Dictionary = GameState.party[hero_id]
		var stats := GameState.effective_hero_stats(str(hero_id))
		snap[str(hero_id)] = {
			"level": int(hero.get("level", 1)),
			"hp": int(hero.get("hp", 0)),
			"max_hp": int(stats.get("hp", 0)),
			"mp": int(hero.get("mp", 0)),
			"max_mp": int(stats.get("mp", 0)),
		}
	return snap


func _party_min_level() -> int:
	var levels: Array = _active_levels().values()
	if levels.is_empty():
		return 1
	var result := 999
	for raw in levels:
		result = mini(result, int(raw))
	return result


func _party_max_level() -> int:
	var levels: Array = _active_levels().values()
	if levels.is_empty():
		return 1
	var result := 1
	for raw in levels:
		result = maxi(result, int(raw))
	return result


func _need_level(phase: Dictionary) -> int:
	return maxi(1, int(phase.get("need_level", 1)))


func _needs_grind(phase: Dictionary) -> bool:
	var need := _need_level(phase)
	if _party_min_level() >= need:
		return false
	if _assist:
		# The natural level curve would require dozens of low-XP battles before
		# some bosses; in assist mode record that and top up deterministically.
		_level_assist(need, "assist_phase_level")
		return false
	return true


func _room_pool_info(room_id: String) -> Dictionary:
	var room_data: Dictionary = DataDB.room(room_id)
	var enemy_ids: Array[String] = []
	var encounters_value: Variant = room_data.get("encounters", [])
	if encounters_value is Array:
		for raw_enc in encounters_value:
			var enc: Dictionary = DataDB.encounters.get(str(raw_enc), {})
			for raw_eid in enc.get("enemies", []):
				enemy_ids.append(str(raw_eid))
	var random_value: Variant = room_data.get("randomEncounter", {})
	if random_value is Dictionary:
		var records_value: Variant = (random_value as Dictionary).get("records", [])
		if records_value is Array:
			for raw_record in records_value:
				if raw_record is Dictionary:
					var eid := str((raw_record as Dictionary).get("enemy", ""))
					if not eid.is_empty() and not enemy_ids.has(eid):
						enemy_ids.append(eid)
	var levels: Array[int] = []
	var unsafe := false
	var unsafe_ids: Array[String] = []
	for eid in enemy_ids:
		var edef: Dictionary = DataDB.enemies.get(eid, {})
		if edef.is_empty():
			continue
		var hp := int(edef.get("hp", 0))
		if hp >= 9999 or eid.begins_with("event-maid"):
			unsafe = true
			unsafe_ids.append(eid)
			continue
		levels.append(maxi(1, int(edef.get("level", 1))))
	var avg := 0.0
	var max_level := 0
	if not levels.is_empty():
		var total := 0
		for lv in levels:
			total += lv
			max_level = maxi(max_level, lv)
		avg = float(total) / float(levels.size())
	return {
		"room": room_id,
		"count": levels.size(),
		"avg_level": avg,
		"max_level": max_level,
		"unsafe": unsafe,
		"unsafe_ids": unsafe_ids,
	}


func _best_farm_room(party_level: int, phase: Dictionary) -> String:
	# Prefer a genuinely safe room (strongest enemy <= party+1) and only widen
	# the tolerance to +2 when nothing safe is reachable.  Choosing purely by
	# average level used to route low-level parties into rooms whose top enemy
	# wiped them and stalled the run.
	for margin in [0, 1, 2]:
		var found := _pick_farm_room(party_level, phase, margin)
		if not found.is_empty():
			return found
	return ""


func _pick_farm_room(party_level: int, phase: Dictionary, margin: int) -> String:
	var from_room := str(GameState.current_room)
	var phase_room := str(phase.get("room", ""))
	var best := ""
	var best_score := -1.0e9
	for raw_room in DataDB.rooms_walk.keys():
		var room_id := str(raw_room)
		if room_id == phase_room:
			continue
		var info := _room_pool_info(room_id)
		if bool(info.get("unsafe", false)):
			continue
		var blacklisted_at := int(_farm_blacklist.get(room_id, -1))
		if blacklisted_at >= 0 and party_level < blacklisted_at + 2:
			continue
		if int(info.get("count", 0)) <= 0:
			continue
		var max_level := int(info.get("max_level", 0))
		if max_level <= 0 or max_level > party_level + margin:
			continue
		var path := _room_bfs(from_room, room_id)
		if path.is_empty() and room_id != from_room:
			continue
		var score := float(info.get("avg_level", 0.0)) * 100.0 + float(max_level) * 8.0 - float(maxi(1, path.size())) * 2.5
		if room_id == from_room:
			score += 12.0
		if score > best_score:
			best_score = score
			best = room_id
	return best


func _respawn_farm_room() -> void:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	var room_data: Dictionary = DataDB.room(_farm_room)
	if not _assist:
		# A real respawn requires a walkable round trip. Never rebuild the map
		# in place in a natural acceptance run.
		for raw in room_data.get("exits", []):
			var door := _effective_exit(_farm_room, raw)
			var next := str(door.get("room", ""))
			if next.is_empty() or next == _farm_room or not _exit_usable(_farm_room, door):
				continue
			if not _room_bfs(next, _farm_room).is_empty():
				await _walk_through_exit(door, next)
				return
		_add_issue("blocker", "farm_no_round_trip", "%s 刷怪区域没有可步行返回的出口" % _farm_room)
		_mark_stuck("farm_no_round_trip", _farm_room)
		_finish("partial")
		return
	var spawn := _tile_from_array(room_data.get("spawn_tile", [0, 0]), Vector2i(0, 0))
	world._activate_room(_farm_room, spawn, "down", false, false, false, false)
	var already_logged := false
	for raw in _assumptions:
		if raw is Dictionary and str(raw.get("kind", "")) == "farm_respawn" and str(raw.get("room", "")) == _farm_room:
			already_logged = true
			break
	if not already_logged:
		_assumptions.append({
			"kind": "farm_respawn",
			"room": _farm_room,
			"reason": "respawn visible roamers in place to keep the single-process simulation fast",
		})


func _start_farm(phase: Dictionary, reason: String) -> void:
	_farm_active = true
	_farm_wait_frames = 0
	_farm_blacklist.clear()
	_farm_retreats = 0
	_farm_goal_level = _need_level(phase)
	var recommended := _best_farm_room(_party_min_level(), phase)
	if not recommended.is_empty():
		_farm_room = recommended
	else:
		# Fall back to the phase's declared farm room, but never into a room
		# whose strongest enemy is more than two levels above the party.
		var fallback := str(phase.get("farm_room", phase.get("room", "")))
		var fallback_max := int(_room_pool_info(fallback).get("max_level", 0))
		_farm_room = fallback if fallback_max <= _party_min_level() + 2 else ""
	_farm_battles = 0
	_farm_reason = reason
	_farm_last_lvl = _party_min_level()
	var danger := _room_pool_info(_farm_room)
	_checkpoint("farm_start", {
		"phase": str(phase.get("key", "")),
		"reason": reason,
		"farm_room": _farm_room,
		"farm_enemy_avg_level": danger.get("avg_level", 0),
		"farm_enemy_max_level": danger.get("max_level", 0),
		"goal_level": _farm_goal_level,
		"current_levels": _active_levels(),
	})


func _farm_step(phase: Dictionary) -> void:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	if _party_min_level() >= _farm_goal_level:
		_stop_farm("goal_reached")
		return
	if _farm_room.is_empty():
		_farm_room = _best_farm_room(_party_min_level(), phase)
		if _farm_room.is_empty():
			_stop_farm("no_farm_room")
			return
	if _farm_battles >= MAX_FARM_BATTLES:
		_add_issue("high", "farm_budget_exhausted", "为 %s 刷了 %d 场仍未达到 Lv.%d（当前 %s）" % [
			str(phase.get("key", "")), _farm_battles, _farm_goal_level, str(_active_levels())
		])
		if _assist:
			_level_assist(_farm_goal_level, "farm_budget_exhausted")
			_stop_farm("assisted")
		else:
			_stop_farm("budget_exhausted")
		return
	if str(world.current_room_id) != _farm_room:
		await _route_to_room(_farm_room)
		return
	var roamers: Array = world._roam_monsters if world._roam_monsters is Array else []
	if roamers.is_empty():
		# Re-evaluate the safest high-value farm room once a wave is cleared.
		var recommended := _best_farm_room(_party_min_level(), phase)
		if not recommended.is_empty() and recommended != _farm_room:
			var old_info := _room_pool_info(_farm_room)
			var new_info := _room_pool_info(recommended)
			if float(new_info.get("avg_level", 0.0)) >= float(old_info.get("avg_level", 0.0)) + 1.0:
				_checkpoint("farm_switch", {
					"from": _farm_room,
					"to": recommended,
					"party_level": _party_min_level(),
				})
				_farm_room = recommended
				await _route_to_room(_farm_room)
				return
		# Re-enter the farming room through the engine's own room builder.  This
		# is a deliberate harness shortcut to respawn visible monsters without
		# paying for a round trip on every wave.
		await _respawn_farm_room()
		return
	var nearest: Dictionary = {}
	var best := 9999
	for raw_m in roamers:
		if not (raw_m is Dictionary):
			continue
		var m: Dictionary = raw_m
		var tile_value: Variant = m.get("tile", Vector2i(-1, -1))
		var tile: Vector2i = tile_value if tile_value is Vector2i else Vector2i(-1, -1)
		if tile.x < 0:
			continue
		var dist := absi(tile.x - world.player_tile.x) + absi(tile.y - world.player_tile.y)
		if dist < best:
			best = dist
			nearest = m
	if nearest.is_empty():
		return
	var target_value: Variant = nearest.get("tile", Vector2i(-1, -1))
	var target: Vector2i = target_value if target_value is Vector2i else Vector2i(-1, -1)
	if target.x < 0:
		return
	if world.player_tile == target:
		# Current contact rule is same tile only; don't idle at neighboring cells.
		world._check_roam_contact()
		await get_tree().process_frame
		return
	var path := _find_tile_path(world.room, world.player_tile, target)
	if path.is_empty():
		# The roamer can sit on a tile this route never reaches.  Give it a few
		# seconds, then rebuild the room so farming cannot stall forever.
		_farm_wait_frames += 1
		if _farm_wait_frames >= 240:
			_farm_wait_frames = 0
			await _respawn_farm_room()
		await get_tree().process_frame
		return
	_farm_wait_frames = 0
	var dir := _dir_from_delta(path[0] - world.player_tile)
	if dir.is_empty():
		return
	world._try_step(dir)
	var frames := 0
	while bool(world._moving) and frames < 120:
		await get_tree().process_frame
		frames += 1
	if _party_min_level() != _farm_last_lvl:
		_farm_last_lvl = _party_min_level()
		_checkpoint("farm_level", {"level": _farm_last_lvl, "battles": _farm_battles, "goal": _farm_goal_level})


func _stop_farm(reason: String) -> void:
	if not _farm_active:
		return
	_checkpoint("farm_stop", {
		"reason": reason,
		"battles": _farm_battles,
		"levels": _active_levels(),
		"goal": _farm_goal_level,
	})
	_farm_active = false


func _level_assist(target_level: int, reason: String) -> void:
	if not _assist:
		return
	var changed: Array = []
	for hero_id in GameState.party_heroes():
		var hero: Dictionary = GameState.party[hero_id]
		var guard := 0
		while int(hero.get("level", 1)) < target_level and guard < 60:
			guard += 1
			GameState.add_experience(GameState.xp_for_next_level(int(hero.get("level", 1)), str(hero_id)))
		changed.append("%s:Lv.%d" % [str(hero_id), int(hero.get("level", 1))])
	_assumptions.append({
		"kind": "level_topup",
		"reason": reason,
		"target_level": target_level,
		"result": changed,
	})
	_stock_consumables(reason)
	_equip_best_gear(reason)
	_checkpoint("level_assist", {"target": target_level, "reason": reason, "result": changed})


func _stock_consumables(reason: String) -> void:
	# A real player spends saved gold on healing and mana before a boss.  The
	# harness buys the same basket at list price so the balance verdict is not
	# distorted by an empty bag.
	var basket := {
		"revive-candle": 3,
		"holy-water": 8,
		"hi-ether": 6,
		"hi-potion": 6,
		"ether": 4,
	}
	var bought: Array = []
	for raw_id in basket.keys():
		var item_id := str(raw_id)
		var item_def: Dictionary = DataDB.items.get(item_id, {})
		var price := int(item_def.get("price", 0))
		if price <= 0:
			continue
		var want := int(basket[raw_id])
		while GameState.item_count(item_id) < want and GameState.gold >= price:
			GameState.gold -= price
			GameState.inventory[item_id] = GameState.item_count(item_id) + 1
			bought.append(item_id)
	if bought.is_empty():
		return
	_assumptions.append({
		"kind": "shop_stock",
		"reason": reason,
		"result": bought,
	})
	_checkpoint("shop_stock", {"reason": reason, "result": bought})


func _prepare_boss_attempt() -> void:
	for raw_id in DataDB.equipment.keys():
		var equipment_id := str(raw_id)
		if GameState.equipment_bag.get(equipment_id, 0) <= 0:
			GameState.equipment_bag[equipment_id] = 1
	# Paid shop items are unconditional in this remake, so the prepared retry
	# grants a full bag instead of assuming the route saved enough gold.
	var supplied := {
		"holy-water": 9,
		"hi-ether": 9,
		"orig-item-109": 4,
		"orig-item-110": 3,
		"orig-item-111": 3,
		"revive-candle": 5,
	}
	for raw_id in supplied.keys():
		var item_id := str(raw_id)
		GameState.inventory[item_id] = maxi(GameState.item_count(item_id), int(supplied[raw_id]))
	_stock_consumables("boss_prepared")
	_equip_best_gear("boss_prepared")
	for hero_id in GameState.party_heroes():
		var hero: Dictionary = GameState.party[hero_id]
		var stats := GameState.effective_hero_stats(str(hero_id))
		hero["hp"] = maxi(1, int(stats.get("hp", 1)))
		hero["mp"] = maxi(0, int(stats.get("mp", 0)))
	GameState.state_changed.emit()
	_assumptions.append({
		"kind": "boss_prepared",
		"reason": "max-level boss retry with every equipment piece and a stocked bag",
	})
	_checkpoint("boss_prepared", {"active": GameState.active_heroes(), "gold": GameState.gold})


func _equip_best_gear(reason: String) -> void:
	# A real player would spend collected gear before the final fights.  The
	# harness otherwise walks into Dracula with starting weapons only, which
	# says nothing about the content's balance.
	var equipped_now: Array = []
	for hero_id in GameState.active_heroes():
		var hero: Dictionary = GameState.party[hero_id]
		for slot in ["weapon", "armor", "relic"]:
			var current := str(hero.get("equipment", {}).get(slot, ""))
			var best_id := current
			var best_score := _equipment_score(current, hero_id)
			for raw_id in GameState.equipment_bag.keys():
				var equipment_id := str(raw_id)
				if int(GameState.equipment_bag.get(equipment_id, 0)) <= 0:
					continue
				var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
				if str(piece.get("slot", "")) != slot:
					continue
				var allowed: Array = piece.get("allowed", [])
				if not allowed.is_empty() and not allowed.has(hero_id):
					continue
				var score := _equipment_score(equipment_id, hero_id)
				if score > best_score:
					best_score = score
					best_id = equipment_id
			if best_id != current:
				var result := GameState.equip_item(hero_id, best_id)
				if bool(result.get("ok", false)):
					equipped_now.append("%s:%s" % [str(hero_id), best_id])
	if equipped_now.is_empty():
		return
	_assumptions.append({
		"kind": "equipment_upgrade",
		"reason": reason,
		"result": equipped_now,
	})
	_checkpoint("equipment_upgrade", {"reason": reason, "result": equipped_now})


func _equipment_score(equipment_id: String, hero_id: String) -> float:
	if equipment_id.is_empty():
		return 0.0
	var piece: Dictionary = DataDB.equipment.get(equipment_id, {})
	var allowed: Array = piece.get("allowed", [])
	if not allowed.is_empty() and not allowed.has(hero_id):
		return -1.0
	var bonus: Dictionary = piece.get("bonus", {})
	var magic_hero := hero_id in ["helen", "barbara"]
	var score := 0.0
	for stat in ["hp", "mp", "atk", "mag", "def", "mdef", "spd", "luck"]:
		var weight := 1.0
		match stat:
			"atk":
				weight = 1.4 if magic_hero else 2.6
			"mag":
				weight = 2.6 if magic_hero else 1.8
			"def", "mdef":
				weight = 1.8
			"mp":
				weight = 0.4
		score += float(bonus.get(stat, 0)) * weight
	for stat in ["hp", "atk", "mag", "def", "mdef", "spd"]:
		var pct_weight := 2.0
		if stat == "atk" and magic_hero:
			pct_weight = 0.5
		elif stat == "mag" and not magic_hero:
			pct_weight = 1.4
		score += float(bonus.get("%s_pct" % stat, 0)) * pct_weight
	score += float(bonus.get("crit", 0)) * 0.6 + float(bonus.get("dodge", 0)) * 0.4
	return score


func _apply_story_assist() -> void:
	if not _assist:
		return
	# The cutscene data for rescuing Barbara/Simpe only grants equipment, and
	# no other effect ever adds them to the party.  Restore the story-implied
	# roster so the rest of the route can still be exercised.
	if bool(GameState.flags.get("sigilIce", false)) and not GameState.party.has("barbara"):
		GameState.recruit_hero("barbara", 20)
		_assumptions.append({
			"kind": "missing_recruit",
			"hero": "barbara",
			"reason": "ice-apostle-post 没有任何 recruit 效果，但剧情文本写的是芭芭拉获救",
		})
		_checkpoint("story_assist_recruit", {"hero": "barbara", "level": int(GameState.party.get("barbara", {}).get("level", 0))})
		_add_issue("blocker", "missing_recruit_effect", "冰魔使徒战后剧情没有 recruit barbara，队伍无法按剧情扩编")
	if bool(GameState.flags.get("sigilFire", false)) and not GameState.party.has("simpe"):
		GameState.recruit_hero("simpe", 20)
		_assumptions.append({
			"kind": "missing_recruit",
			"hero": "simpe",
			"reason": "fire-apostle-post 没有任何 recruit 效果，但剧情文本写的是辛普获救",
		})
		_checkpoint("story_assist_recruit", {"hero": "simpe", "level": int(GameState.party.get("simpe", {}).get("level", 0))})
		_add_issue("blocker", "missing_recruit_effect", "炎魔使徒战后剧情没有 recruit simpe，队伍无法按剧情扩编")
	# 原作 l.java::fight 会把整支队伍加入战斗（t.java 给出六个站位），
	# 因此这里按整队编排出战队列，不再只挑三人。
	var roster: Array = ["kong", "helen"]
	for hero_id in ["asura", "barbara", "simpe"]:
		if GameState.party.has(hero_id):
			roster.append(hero_id)
	if _roster_mode == "canon" and GameState.party.has("asura"):
		# 对照原作最终战阵容：箜 + 海伦 + 阿修罗（芭芭拉/辛普是付费角色）。
		roster = ["kong", "helen", "asura"]
	if GameState.active_party != roster:
		GameState.active_party = roster.duplicate()
		GameState.state_changed.emit()
		_checkpoint("story_assist_party", {"active": roster})
	_stock_consumables("story_assist")
	_equip_best_gear("story_assist")


func _check_chapter_ceiling() -> void:
	var ceiling := GameState.story_chapter_ceiling()
	if GameState.chapter > ceiling + 1:
		_add_issue("high", "chapter_overshoot", "当前章节 %d 超过剧情上限 %d+1（flags=%s）" % [
			GameState.chapter, ceiling, str(_story_flags())
		])


func _probe_prayer_teleport() -> void:
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return
	var before := GameState.chapter
	var room_before := str(world.current_room_id)
	# `allow_chapter_advance=false` is the property under test.
	world._on_prayer_teleport(room_before)
	await get_tree().process_frame
	await get_tree().process_frame
	if GameState.chapter != before:
		_add_issue("high", "prayer_teleport_chapter", "祈祷传送从 %d 章跳到 %d 章" % [before, GameState.chapter])
	else:
		_checkpoint("prayer_teleport_ok", {"room": room_before, "chapter": before})


# ---------------------------------------------------------------------------
# Issue/report plumbing
# ---------------------------------------------------------------------------

func _add_issue(severity: String, code: String, message: String) -> void:
	for raw in _issues:
		if raw is Dictionary and str(raw.get("code", "")) == code and str(raw.get("message", "")) == message:
			return
	var issue := {"severity": severity, "code": code, "message": message}
	_issues.append(issue)
	print("SIM_ISSUE ", JSON.stringify(issue))


func _mark_stuck(kind: String, detail: String) -> void:
	if _stuck != null:
		return
	_stuck = {
		"kind": kind,
		"detail": detail,
		"phase": str(_phases[_phase_index].get("key", "")) if _phase_index < _phases.size() else "",
		"room": str(GameState.current_room),
		"tile": _player_tile_array(),
		"chapter": GameState.chapter,
		"party": _party_snapshot(),
	}
	_checkpoint("stuck", _stuck)


func _player_tile_array() -> Array:
	if _main == null:
		return []
	var world = _main.world
	if world == null or not is_instance_valid(world):
		return []
	var t: Vector2i = world.player_tile
	return [t.x, t.y]


func _backup_save() -> void:
	_had_save = FileAccess.file_exists(SAVE_PATH)
	if _had_save:
		_original_save = FileAccess.get_file_as_string(SAVE_PATH)


func _restore_save() -> void:
	if _had_save and _original_save != null:
		var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if file != null:
			file.store_string(str(_original_save))
			file.close()
	else:
		GameState.clear_save()


func _check_data_issues() -> void:
	for raw_room in DataDB.rooms_walk.keys():
		var room_id := str(raw_room)
		var room_data: Dictionary = DataDB.room(room_id)
		var random_value: Variant = room_data.get("randomEncounter", {})
		if random_value is Dictionary:
			var records_value: Variant = (random_value as Dictionary).get("records", [])
			if records_value is Array:
				for raw_record in records_value:
					if not (raw_record is Dictionary):
						continue
					var eid := str((raw_record as Dictionary).get("enemy", ""))
					var edef: Dictionary = DataDB.enemies.get(eid, {})
					if int(edef.get("hp", 0)) >= 9999 or eid.begins_with("event-maid"):
						_add_issue("high", "event_boss_in_random_pool", "%s 的明雷随机表包含特殊 Boss %s（HP=%d），普通遇敌可能刷出不可击杀目标" % [
							room_id, eid, int(edef.get("hp", 0))
						])
		if bool(room_data.get("safe", false)):
			var enc_value: Variant = room_data.get("encounters", [])
			var rec_value: Variant = (room_data.get("randomEncounter", {}) as Dictionary).get("records", []) if room_data.get("randomEncounter", {}) is Dictionary else []
			if (enc_value is Array and not (enc_value as Array).is_empty()) or (rec_value is Array and not (rec_value as Array).is_empty()):
				_add_issue("medium", "safe_room_roamers", "%s 标记 safe=true 但仍配置了遇敌表和明雷，安全区并不安全" % room_id)
		var spawn := _tile_from_array(room_data.get("spawn_tile", []), Vector2i(-1, -1))
		if spawn.x >= 0 and _tile_is_exit(room_data, spawn):
			_add_issue("medium", "spawn_on_exit_tile", "%s 的出生点 %s 本身是出口触发格，玩家原地折返会被传走" % [
				room_id, str(spawn)
			])
		for raw_exit in room_data.get("exits", []) if room_data.get("exits", []) is Array else []:
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			if _exit_usable(room_id, exit_data, true, true):
				continue
			var tiles: Array[Vector2i] = []
			var main_tile := _tile_from_array(exit_data.get("tile", []), Vector2i(-1, -1))
			if main_tile.x >= 0:
				tiles.append(main_tile)
			for raw_tile in exit_data.get("tiles", []) if exit_data.get("tiles", []) is Array else []:
				var t := _tile_from_array(raw_tile, Vector2i(-1, -1))
				if t.x >= 0 and not tiles.has(t):
					tiles.append(t)
			var blockers := _foreign_exit_tiles_near(room_data, tiles)
			if blockers.is_empty():
				_add_issue("high", "exit_tile_unreachable_static", "%s -> %s 的出口格 %s 在房间内没有可达路径" % [
					room_id, str(exit_data.get("room", "")), str(exit_data.get("tile", []))
				])
			else:
				_add_issue("blocker", "exit_occluded_static", "%s -> %s 的出口格被其他出口 %s 挡住，按正常行走无法到达" % [
					room_id, str(exit_data.get("room", "")), str(blockers)
				])
	# Flags that only a cutscene inside the same room can grant must not also be
	# required to enter that room: that is a progression cycle. Only doors that
	# lead *into* the room count here; an exit that asks for the room's own flag
	# is normal backtracking (pick up the sigil, then open the far door).
	var flag_sources := _cutscene_flag_sources()
	for raw_room in DataDB.rooms_walk.keys():
		var room_id := str(raw_room)
		var room_data: Dictionary = DataDB.room(room_id)
		var self_flags: Array = []
		var event_data: Dictionary = room_data.get("event", {}) if room_data.get("event", {}) is Dictionary else {}
		var post_id := str(event_data.get("post", ""))
		if not post_id.is_empty() and flag_sources.has(post_id):
			for flag in flag_sources[post_id]:
				self_flags.append(str(flag))
		if self_flags.is_empty():
			continue
		for raw_source_room in DataDB.rooms_walk.keys():
			var source_room := str(raw_source_room)
			if source_room == room_id:
				continue
			var source_data: Dictionary = DataDB.room(source_room)
			for raw_exit in source_data.get("exits", []) if source_data.get("exits", []) is Array else []:
				if not (raw_exit is Dictionary):
					continue
				var exit_data: Dictionary = raw_exit
				if str(exit_data.get("room", "")) != room_id:
					continue
				var req_value: Variant = exit_data.get("requires", {})
				var req: Dictionary = req_value if req_value is Dictionary else {}
				var overlap: Array = []
				for flag in req.get("flags", []):
					if self_flags.has(str(flag)):
						overlap.append(str(flag))
				if not overlap.is_empty():
					_add_issue("blocker", "room_entry_cycle", "%s -> %s 的入口要求 %s，但该 flag 只能由 %s 自己的剧情 %s 产出" % [
						source_room, room_id, str(overlap), room_id, post_id
					])
	# Reachability audit with requirements ignored: event rooms that even then
	# have no walkable door chain are hard content that no player can reach.
	var geom_reach := _geometry_reachable_from("gate-approach")
	for raw_room in DataDB.rooms_walk.keys():
		var room_id := str(raw_room)
		var room_data: Dictionary = DataDB.room(room_id)
		var event_data: Dictionary = room_data.get("event", {}) if room_data.get("event", {}) is Dictionary else {}
		if event_data.is_empty():
			continue
		if not geom_reach.has(room_id):
			_add_issue("blocker", "event_room_geometry_unreachable", "%s 的剧情房 %s 即使忽略所有钥匙/flag 也没有可行走的入口链" % [
				room_id, str(event_data.get("id", ""))
			])


func _cutscene_flag_sources() -> Dictionary:
	var result := {}
	var cutscenes_value: Variant = DataDB.story.get("cutscenes", {})
	if not (cutscenes_value is Dictionary):
		return result
	for raw_id in (cutscenes_value as Dictionary).keys():
		var scene: Dictionary = (cutscenes_value as Dictionary)[raw_id]
		var flags: Array = []
		for raw_effect in scene.get("effects", []) if scene.get("effects", []) is Array else []:
			if not (raw_effect is Dictionary):
				continue
			var effect: Dictionary = raw_effect
			if str(effect.get("type", "")) == "flag" and not str(effect.get("id", "")).is_empty():
				flags.append(str(effect.get("id", "")))
		if not flags.is_empty():
			result[str(raw_id)] = flags
	return result


func _geometry_reachable_from(start_room: String) -> Dictionary:
	var reachable := {start_room: true}
	var queue: Array[String] = [start_room]
	var head := 0
	while head < queue.size():
		var room_id := queue[head]
		head += 1
		var room_data: Dictionary = DataDB.room(room_id)
		for raw_exit in room_data.get("exits", []) if room_data.get("exits", []) is Array else []:
			if not (raw_exit is Dictionary):
				continue
			var exit_data: Dictionary = raw_exit
			var next := str(exit_data.get("room", ""))
			if next.is_empty() or reachable.has(next) or DataDB.room(next).is_empty():
				continue
			if not _exit_usable(room_id, exit_data, true, true):
				continue
			reachable[next] = true
			queue.append(next)
	return reachable


func _checkpoint(event: String, data: Dictionary = {}) -> void:
	var record := {
		"t": (Time.get_ticks_msec() - _start_ms) / 1000.0,
		"evt": event,
	}
	for key in data.keys():
		record[key] = data[key]
	print("SIM_CHECK ", JSON.stringify(record))


func _first_unfinished_phase() -> int:
	for index in range(_phases.size()):
		var flags: Array = _phases[index].get("flags", [])
		var complete := true
		for flag in flags:
			if not bool(GameState.flags.get(str(flag), false)):
				complete = false
				break
		if not complete:
			return index
	return _phases.size()


func _write_report(status: String) -> void:
	if not _state_out.is_empty():
		var state_path := ProjectSettings.globalize_path(_state_out)
		DirAccess.make_dir_recursive_absolute(state_path.get_base_dir())
		var state_file := FileAccess.open(state_path, FileAccess.WRITE)
		if state_file != null:
			state_file.store_string(JSON.stringify(GameState._build_save_payload()))
			state_file.close()
	_restore_save()
	Engine.time_scale = 1.0
	var duration := (Time.get_ticks_msec() - _start_ms) / 1000.0
	var all_rooms: Array = DataDB.rooms_walk.keys()
	all_rooms.sort()
	var unvisited: Array = []
	for room_id in all_rooms:
		if not _rooms_visited.has(str(room_id)):
			unvisited.append(str(room_id))
	var report := {
		"schema": "full-flow-sim/v1",
		"status": status,
		"error": _error_text,
		"started_at_unix": Time.get_unix_time_from_system() - duration,
		"duration_sec": duration,
		"time_scale": _time_scale,
		"assist": _assist,
		"started_from_state": _started_from_state,
		"state_out": _state_out,
		"room_sequence": _room_sequence,
		"rooms_visited_unique": _rooms_visited.keys(),
		"rooms_unvisited": unvisited,
		"visited_room_count": _rooms_visited.size(),
		"rooms_total": all_rooms.size(),
		"transitions": _visited_transitions,
		"cutscenes_completed": _cutscene_log,
		"completed_events": _completed_events,
		"battles": {
			"count": _battle_count,
			"victories": _battle_victories,
			"defeats": _battle_defeats,
			"scripted_defeats": _battle_scripted_defeats,
			"fled": _battle_fled,
			"log": _battle_log,
		},
		"battle_events": _battle_events,
		"chapter": GameState.chapter,
		"chapter_ceiling": GameState.story_chapter_ceiling(),
		"party": _party_snapshot(),
		"gold": GameState.gold,
		"flags": _story_flags(),
		"final_room": str(GameState.current_room),
		"stuck": _stuck,
		"deaths": _deaths,
		"issues": _issues,
		"assumptions": _assumptions,
		"phase_index": _phase_index,
		"phase_count": _phases.size(),
		"phase_key": str(_phases[_phase_index].get("key", "")) if _phase_index < _phases.size() else "done",
		"step_timeouts": _step_timeout_count,
	}
	var report_path := ProjectSettings.globalize_path(_report_path)
	DirAccess.make_dir_recursive_absolute(report_path.get_base_dir())
	var file := FileAccess.open(_report_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	print("SIM_REPORT_PATH ", report_path)
	print("SIM_RESULT ", JSON.stringify(report))
	get_tree().quit(0 if status == "completed" else 2)


func _finish(status: String) -> void:
	if _finished:
		return
	_finished = true
	_result_status = status
	_checkpoint("finish", {
		"status": status,
		"chapter": GameState.chapter,
		"room": str(GameState.current_room),
		"party": _party_snapshot(),
		"gold": GameState.gold,
		"battles": _battle_count,
		"visited": _rooms_visited.size(),
		"issues": _issues.size(),
		"stuck": _stuck,
	})
	_write_report(status)


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

func _tile_from_array(value: Variant, fallback: Vector2i) -> Vector2i:
	if value is Array:
		var values: Array = value
		if values.size() >= 2:
			return Vector2i(int(values[0]), int(values[1]))
	return fallback
