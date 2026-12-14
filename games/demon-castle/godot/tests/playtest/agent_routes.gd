extends Node

const MAIN := preload("res://scenes/main.tscn")
const FEEDBACK := preload("res://tests/playtest/feedback_route.gd")
const KEYS := {"up": KEY_UP, "down": KEY_DOWN, "left": KEY_LEFT, "right": KEY_RIGHT}

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var user_dir := OS.get_environment("DEMON_CASTLE_PLAYTEST_USER_DIR")
	if user_dir.is_empty() or OS.get_user_data_dir().simplify_path() != user_dir.simplify_path():
		push_error("Playtest must use an isolated profile")
		get_tree().quit(2)
		return
	var routes := _routes()
	var only := OS.get_environment("DC_PLAYTEST_CASE")
	var results: Array = []
	var ok := true
	for route in routes:
		if not only.is_empty() and route["id"] != only and route["group"] != only:
			continue
		var result := await _replay(route)
		results.append(result)
		print("PLAYTEST_CASE " + JSON.stringify(result))
		ok = bool(result["passed"]) and ok
	var feedback_cases := {
		"escort-library-wood-door": "run", "hut-vendors": "run_hut", "hidden-reward": "run_hidden_reward",
		"healing-light": "run_healing_light",
		"original-table-book": "run_original_book", "original-foyer": "run_original_foyer",
		"magic-door-first-open": "run_magic_door",
	}
	for id in feedback_cases:
		if only not in ["", "feedback", id]:
			continue
		var feedback: Dictionary = await FEEDBACK.new().call(feedback_cases[id], self, OS.get_environment("DC_PLAYTEST_SCREENSHOT"))
		results.append(feedback)
		print("PLAYTEST_CASE " + JSON.stringify(feedback))
		ok = bool(feedback["passed"]) and ok
	if results.is_empty():
		ok = false
	var report := {
		"schema_version": 1, "track": "agent", "passed": ok, "build": OS.get_environment("DEMON_CASTLE_PLAYTEST_BUILD"),
		"godot": Engine.get_version_info().get("string", ""), "platform": OS.get_name(),
		"provenance": "direct initial save/world fixture; subsequent discrete keyboard presses use production input",
		"selected": only, "coverage": results, "fixture_count": routes.size() + feedback_cases.size(), "executed_count": results.size(),
		"omissions": ["not a natural playthrough", "no touch/gamepad, combat or UI fidelity assertion"],
	}
	if results.is_empty():
		report["error"] = "unknown case; use furnace, left-hall, hut, ice-prison, gallery-library or feedback"
	var path := OS.get_environment("DC_PLAYTEST_REPORT")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write report: " + path)
		report["passed"] = false
		report["report_error"] = "cannot_write_report"
		ok = false
	else:
		file.store_string(JSON.stringify(report, "  ") + "\n")
		file.close()
	print("PLAYTEST_RESULT " + JSON.stringify(report))
	get_tree().quit(0 if ok else 1)

func _case(group: String, id: String, initial: Array, steps: Array) -> Dictionary:
	return {"group": group, "id": id, "initial": initial, "steps": steps}

func _routes() -> Array:
	var routes := [
		_case("gallery-library", "gallery-library-no-key-roundtrip", ["gallery-rest", 24, 5, 13],
			[["up", ["gallery-portrait-hall", 25, 14, 31]], ["down", ["gallery-rest", 24, 5, 13]]]),
		_case("gallery-library", "gallery-library-left-return", ["gallery-portrait-hall", 25, 13, 31],
			[["down", ["gallery-rest", 24, 5, 13]]]),
		_case("furnace", "furnace-bell-roundtrip", ["clock-bell", 10, 4, 7],
			[["up", ["clock-sanctum", 12, 12, 15]], ["down", ["clock-bell", 10, 4, 7]]]),
		_case("furnace", "furnace-library-roundtrip", ["clock-sanctum", 12, 7, 6],
			[["up", ["library-atrium", 27, 13, 19]], ["right", ["clock-sanctum", 12, 7, 6]]]),
		_case("hut", "hut-104-roundtrip", ["clock-bridge", 11, 13, 7],
			[["up", ["orig-50", 104, 10, 13]], ["down", ["clock-bridge", 11, 13, 7]]]),
		_case("hut", "hut-106-roundtrip", ["orig-42", 42, 20, 7],
			[["up", ["orig-50", 106, 10, 13]], ["down", ["orig-42", 42, 20, 7]]]),
		_case("additional-doors", "alchemy-room-arch", ["gallery-approach", 22, 1, 12],
			[["left", ["gallery-mirror-hall", 23, 20, 10]], ["right", ["gallery-approach", 22, 1, 12]]]),
		_case("additional-doors", "tower-north-arch", ["orig-6", 6, 6, 9],
			[["up", ["orig-32", 32, 8, 16]], ["down", ["orig-6", 6, 6, 9]]]),
		_case("gallery-library", "chapel-approach-free", ["clock-bridge", 11, 27, 8],
			[["up", ["clock-bridge", 11, 27, 7]], ["up", ["orig-40", 40, 13, 28]], ["down", ["clock-bridge", 11, 27, 7]]]),
		_case("ice-prison", "ice-prison-no-throne-seal", ["library-observatory", 30, 21, 20],
			[["down", ["library-seal", 31, 34, 15]], ["left", ["library-seal", 31, 33, 15]]]),
	]
	for x in [6, 7, 8]:
		routes.append(_case("left-hall", "left-hall-south-%d" % x, ["clock-gears", 8, x, 39],
			[["down", ["gate-hall", 7, 6, 9]], ["up", ["clock-gears", 8, 7, 39]]]))
	for gate in [["ossuary", 11, 15, 18, 22], ["cistern", 21, 14, 18, 13], ["stairs", 31, 13, 16, 11]]:
		for y in [int(gate[1]), int(gate[1]) + 1]:
			routes.append(_case("left-hall", "left-hall-%s-%d" % [gate[0], y], ["clock-gears", 8, 1, y],
				[["left", ["catacomb-" + str(gate[0]), gate[2], gate[3], gate[4]]], ["right", ["clock-gears", 8, 1, gate[1]]]]))
	return routes

func _snapshot(world: Node) -> Array:
	return [world.current_room_id, DataDB.active_scene_for_room(world.current_room_id), world.player_tile.x, world.player_tile.y]

func _replay(route: Dictionary) -> Dictionary:
	seed(20261214)
	var initial: Array = route["initial"]
	GameState.new_game()
	var fixture_flags: Array[String] = []
	if str(route["id"]).begins_with("left-hall-south-"):
		# Model revisiting the foyer after its one-time opening mission.
		fixture_flags.assign(["original-event-96"])
	for flag in fixture_flags:
		GameState.flags[flag] = true
	GameState.enter_room(str(initial[0]), Vector2i(int(initial[2]), int(initial[3])), false, int(initial[1]))
	var main: Node = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	main._start_world()
	await get_tree().process_frame
	var world: Node = main.world
	var evidence := {"id": route["id"], "group": route["group"], "fixture": initial, "fixture_flags": fixture_flags, "steps": [], "passed": false}
	if world == null or not await _ready_for_input(main, world) or _snapshot(world) != initial:
		evidence["failure"] = "fixture_not_ready"
		if world != null:
			evidence["actual_fixture"] = _snapshot(world)
	else:
		evidence["passed"] = true
		for step in route["steps"]:
			var row := {"input": step[0], "from": _snapshot(world), "expected": step[1]}
			_key(int(KEYS[step[0]]), true)
			await get_tree().process_frame
			_key(int(KEYS[step[0]]), false)
			await get_tree().process_frame
			var settled := await _ready_for_input(main, world)
			row["actual"] = _snapshot(world)
			row["overlay"] = main.overlay_kind
			row["input_ready"] = settled
			if not settled:
				row["blocked"] = {"message": world._hud != null and world._hud.is_message_open(), "paused": world._paused, "moving": world._moving, "transitioning": world._transitioning, "overlay_open": world._overlay_open, "encounter": world._encounter_locked}
			row["passed"] = settled and row["actual"] == row["expected"]
			evidence["steps"].append(row)
			if not row["passed"]:
				evidence["passed"] = false
				break
	var screenshots := OS.get_environment("DC_PLAYTEST_SCREENSHOT")
	if not screenshots.is_empty():
		if DisplayServer.get_name() == "headless":
			evidence["screenshot"] = "headless_unavailable"
			evidence["passed"] = false
		else:
			await RenderingServer.frame_post_draw
			var path := screenshots.path_join(str(route["id"]) + ".png")
			var image := get_viewport().get_texture().get_image()
			evidence["screenshot"] = path if image != null and image.save_png(path) == OK else "write_failed"
			if evidence["screenshot"] == "write_failed":
				evidence["passed"] = false
	main.queue_free()
	await get_tree().process_frame
	return evidence

func _ready_for_input(main: Node, world: Node) -> bool:
	var deadline := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < deadline:
		if main.overlay_kind == "cutscene" or main.battle_scene != null:
			return false
		if world._can_accept_world_input():
			return true
		await get_tree().process_frame
	return false

func _key(key: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
