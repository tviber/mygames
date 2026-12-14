extends RefCounted
## Tests using one initial save fixture, then actual gameplay input. No event flag or loot
## is granted by the test. Scene 15 sprite 1 and the scene-24/25 thresholds are from
## reference/scene-events.json, not from runtime exit/mission data.

const MAIN := preload("res://scenes/main.tscn")
const KEY_BY_STEP := {"U": KEY_UP, "D": KEY_DOWN, "L": KEY_LEFT, "R": KEY_RIGHT}
var host: Node
var main: Node
var world: Node
var rows: Array = []
var failed := false

func run(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	seed(20261214)
	GameState.new_game()
	# The story prerequisite is done; the escort, reward and door are unmodified.
	GameState.flags["original-event-96"] = true
	GameState.enter_room("catacomb-ossuary", Vector2i(6, 20), false, 15)
	var speed := Engine.time_scale
	Engine.time_scale = 2.0 if screenshots.is_empty() else 1.0
	await _boot()
	await _story(screenshots)
	main.queue_free()
	await host.get_tree().process_frame
	Engine.time_scale = speed
	return {"id": "escort-library-wood-door", "group": "feedback", "fixture": ["catacomb-ossuary", 15, 6, 20],
		"fixture_flags": ["original-event-96"], "no_wandering": true, "steps": rows, "passed": not failed}

func _story(screenshots: String) -> void:
	if not _expect("fixture", await _ready() and _where("catacomb-ossuary", 15, 6, 20)):
		return
	await _tap(KEY_E)
	if not _expect("legacy interact key is not a world action", not world._overlay_open and not world._hud.is_message_open()):
		return
	await _tap(KEY_LEFT)
	if not _expect("step toward red fairy opens original question", world._overlay_open and _contains(world._active_overlay, "安全送回去")):
		return
	await _shot(screenshots, "feedback-escort-question")
	if not await _choose("否"):
		return
	if not _expect("decline does not accept or grant key", GameState.mission_state("2") == 0 and GameState.item_count("wood-key") == 0):
		return
	await _dismiss()
	await _tap(KEY_LEFT)
	if not _expect("directional retry still offers original question", world._overlay_open and _contains(world._active_overlay, "安全送回去")):
		return
	if not await _choose("是"):
		return
	if not _expect("accept records escort but does not grant reward", GameState.mission_state("2") == 1 and
			bool(GameState.flags.get("original-event-12", false)) and GameState.item_count("wood-key") == 0):
		return
	await _dismiss()
	if not _expect("can move after accepting", await _ready()):
		return
	var red_fairy := false
	for marker in world.room.get("interactables", []):
		if str(marker.get("id", "")) == "npc-s015-01":
			red_fairy = DataDB.npc_active("catacomb-ossuary", marker)
	if not _expect("accepted fairy no longer has a blank interaction page", not red_fairy):
		return
	if not await _walk("DDDDRRRRRURRRURRRRR", "clock-gears", 8, 1, 11):
		return
	if not await _walk("RRRUUUURRR", "clock-gears", 8, 7, 7):
		return
	await _shot(screenshots, "feedback-wood-door-locked")
	await _tap(KEY_UP)
	if not _expect("wood door stops before the arch without key", await _ready() and _where("clock-gears", 8, 7, 7) and
			not bool(GameState.flags.get("door-wood-14", false)) and GameState.item_count("wood-key") == 0):
		return
	if not await _walk("D".repeat(33), "gate-hall", 7, 6, 9):
		return
	if not await _walk("DDDDDDDRRRRRRRRRRUUUUUUUUUUUUUURU", "gallery-rest", 24, 16, 22):
		return
	if not await _walk("UUUULLLLLLLLUUUUULLL", "gallery-rest", 24, 5, 13):
		return
	var before := GameState.gold
	await _tap(KEY_UP)
	await _shot_blinds(screenshots)
	if not _expect("walk into drawn arch from below", await _wait_for_room("gallery-portrait-hall") and
			_where("gallery-portrait-hall", 25, 14, 31)):
		return
	if not _expect("delivery grants exactly one reusable key and 1000 gold", GameState.mission_state("2") == 2 and
			bool(GameState.flags.get("original-event-13", false)) and GameState.item_count("wood-key") == 1 and
			GameState.gold == before + 1000):
		return
	await _shot(screenshots, "feedback-library-delivery")
	await _dismiss()
	if not await _walk("D", "gallery-rest", 24, 5, 13):
		return
	await _tap(KEY_UP)
	if not _expect("walking in again cannot farm delivery reward", await _wait_for_room("gallery-portrait-hall") and
			GameState.item_count("wood-key") == 1 and GameState.gold == before + 1000 and not world._hud.is_message_open()):
		return
	if not await _walk("D", "gallery-rest", 24, 5, 13):
		return
	if not await _walk("DDDDDDRRRRDRRRRRRDDRD", "gate-hall", 7, 17, 2):
		return
	if not await _walk("DDDDDDDDDDDDDDLLLLLLLLUUUUUUULLLU", "clock-gears", 8, 7, 39):
		return
	if not await _walk("U".repeat(33), "clock-bell", 10, 25, 12):
		return
	if not _expect("door opens with key and does not consume it", bool(GameState.flags.get("door-wood-14", false)) and GameState.item_count("wood-key") == 1):
		return
	if not _expect("escort, item and lock survive a save/load", GameState.save_game() and GameState.load_game() and
			GameState.mission_state("2") == 2 and GameState.item_count("wood-key") == 1 and bool(GameState.flags.get("door-wood-14", false))):
		return

func _boot() -> void:
	main = MAIN.instantiate()
	host.add_child(main)
	await host.get_tree().process_frame
	main._start_world()
	await host.get_tree().process_frame
	world = main.world
	world.debug_suppress_wandering = true
	world._spawn_roam_monsters()

func _walk(keys: String, room: String, scene: int, x: int, y: int) -> bool:
	var start := _location()
	for letter in keys:
		if not await _ready():
			return _expect("world input blocked in " + keys, false, {"from": start, "next_input": letter})
		await _tap(int(KEY_BY_STEP[letter]))
	return _expect("walk " + keys, await _ready() and _where(room, scene, x, y),
		{"from": start, "expected": [room, scene, x, y]})

func _choose(value: String) -> bool:
	if not world._overlay_open or not is_instance_valid(world._active_overlay):
		return _expect("missing choice " + value, false)
	for node in world._active_overlay.find_children("*", "Button", true, false):
		if node.text == value:
			node.grab_focus()
			await _tap(KEY_ENTER)
			return _expect("selected " + value + " with Enter", true)
	return _expect("missing choice " + value, false)

func _contains(node: Node, word: String) -> bool:
	if not is_instance_valid(node):
		return false
	for label in node.find_children("*", "Label", true, false):
		if str(label.text).contains(word):
			return true
	return false

func _dismiss() -> void:
	if world._overlay_open or world._hud.is_message_open():
		await _tap(KEY_ESCAPE)

func _where(room: String, scene: int, x: int, y: int) -> bool:
	return _location() == [room, scene, x, y]

func _location() -> Array:
	return [world.current_room_id, GameState.current_original_scene, world.player_tile.x, world.player_tile.y]

func _expect(action: String, ok: bool, extra: Dictionary = {}) -> bool:
	rows.append({"action": action, "actual": _location(), "mission": GameState.mission_state("2"),
		"key": GameState.item_count("wood-key"), "passed": ok}.merged(extra))
	failed = failed or not ok
	return ok

func _tap(code: int) -> void:
	host._key(code, true)
	Input.flush_buffered_events()
	host._key(code, false)
	Input.flush_buffered_events()
	await host.get_tree().process_frame

func _ready() -> bool:
	var deadline := Time.get_ticks_msec() + 2300
	while Time.get_ticks_msec() < deadline:
		if main.overlay_kind == "cutscene" or main.battle_scene != null:
			return false
		if world._can_accept_world_input():
			return true
		await host.get_tree().process_frame
	return false

func _wait_for_room(room: String) -> bool:
	var deadline := Time.get_ticks_msec() + 2300
	while Time.get_ticks_msec() < deadline:
		if world.current_room_id == room and not world._transitioning:
			return true
		if main.battle_scene != null or main.overlay_kind == "cutscene":
			return false
		await host.get_tree().process_frame
	return false

func _shot(path: String, name: String) -> void:
	if path.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var file := path.path_join(name + ".png")
	var image := host.get_viewport().get_texture().get_image()
	_expect("screenshot " + name, image != null and image.save_png(file) == OK, {"screenshot": file})

func run_hut(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	seed(20261214)
	GameState.new_game()
	GameState.enter_room("orig-50", Vector2i(10, 13), false, 50)
	await _boot()
	await _hut(screenshots)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "hut-vendors", "group": "feedback", "fixture": ["orig-50", 50, 10, 13],
		"fixture_flags": [], "steps": rows, "passed": not failed}

func _hut(screenshots: String) -> void:
	if not _expect("hut fixture", await _ready() and _where("orig-50", 50, 10, 13)):
		return
	var extra_blue := false
	for marker in world.room.get("interactables", []):
		if int(marker.get("art", -1)) == 17 and DataDB.npc_active("orig-50", marker):
			extra_blue = true
	if not _expect("no extra blue fairy in scene 50", not extra_blue):
		return
	if not _expect("two orange vendor sprites are rendered", world._marker_layer.find_children("Fairy19", "Sprite2D", true, false).size() == 2):
		return
	if not await _walk("URRRUUUUR", "orig-50", 50, 14, 8):
		return
	await _shot(screenshots, "feedback-hut-vendors")
	await _tap(KEY_UP)
	if not _expect("left orange vendor opens actual potion stock", _shop_has("scene-50-potions")):
		return
	await _dismiss()
	if not await _walk("RRRR", "orig-50", 50, 18, 8):
		return
	await _tap(KEY_UP)
	_expect("right orange vendor opens separate equipment stock", _shop_has("scene-50-gear"))

func _shop_has(reference: String) -> bool:
	var overlay: Control = world._active_overlay
	return (is_instance_valid(overlay) and overlay.get("_shop_ref") == reference
		and is_instance_valid(overlay.get("_stock_list")) and overlay.get("_stock_list").get_child_count() > 0)

func run_hidden_reward(runner: Node, screenshots: String) -> Dictionary:
	host = runner
	seed(20261214)
	GameState.new_game()
	# Scene 13 sprite 2: investigate a bedroom tile; no chest art, +100 gold once.
	GameState.enter_room("catacomb-stairs", Vector2i(2, 12), false, 13)
	await _boot()
	if _expect("reward fixture", await _ready() and _where("catacomb-stairs", 13, 2, 12)):
		var gold := GameState.gold
		var visible_prop := false
		for marker in world._marker_layer.get_children():
			if marker is Node2D and marker.position.is_equal_approx(world._tile_center(Vector2i(2, 11))):
				visible_prop = marker.get_child_count() > 0
		_expect("no drawn chest, glint or advance reward prompt", not visible_prop and
			world._hud.find_child("ContextPrompt", true, false) == null)
		await _shot(screenshots, "feedback-hidden-reward")
		_expect("adjacency alone does not grant reward", GameState.gold == gold)
		await _tap(KEY_UP)
		_expect("step toward hidden event grants its original reward", GameState.gold == gold + 100)
		await _dismiss()
		await _tap(KEY_UP)
		_expect("repeated approach cannot claim gold again", GameState.gold == gold + 100)
	main.queue_free()
	await host.get_tree().process_frame
	return {"id": "hidden-reward", "group": "feedback", "fixture": ["catacomb-stairs", 13, 2, 12],
		"fixture_flags": [], "steps": rows, "passed": not failed}

func _shot_blinds(path: String) -> void:
	if path.is_empty() or DisplayServer.get_name() == "headless":
		return
	var deadline := Time.get_ticks_msec() + 1700
	while Time.get_ticks_msec() < deadline:
		if is_instance_valid(world._shutter):
			var coverage: float = world._shutter.coverage
			if coverage > 0.18 and coverage < 0.82:
				await _shot(path, "feedback-room-shutter")
				return
		await host.get_tree().process_frame
	_expect("capture blinds during movement", false)
