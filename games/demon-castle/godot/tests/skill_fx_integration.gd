extends Node

var _main: Node


func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	await get_tree().process_frame
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().create_timer(1.5).timeout
	_main._begin_new_game()
	await get_tree().create_timer(0.5).timeout
	for _index in range(4):
		_main._next_intro_slide()
	await get_tree().create_timer(0.8).timeout
	if _main.world != null and _main.world._paused and not _main.cutscene_lines.is_empty():
		_main._finish_cutscene()
		await get_tree().create_timer(0.3).timeout
	_main._start_battle("catacomb-depths", {"pacing": 1.0, "auto_battle": false, "apply_rewards": false})
	await get_tree().create_timer(3.0).timeout
	var battle: Control = _main.battle_scene
	if battle == null:
		push_error("battle missing")
		get_tree().quit(1)
		return
	var actor: Dictionary = battle.allies[0]
	var enemy: Dictionary = battle._living_enemies()[0]
	var cases := [
		["crimson-echo", str(enemy.get("uid", ""))],
		["frost-star", str(enemy.get("uid", ""))],
		["earth-cleaver", str(enemy.get("uid", ""))],
		["judgment-spear", str(enemy.get("uid", ""))],
		["dawn-slash", str(enemy.get("uid", ""))],
		["starlight-heal", str(actor.get("uid", ""))],
		["saint-light", str(actor.get("uid", ""))],
	]
	for item in cases:
		actor["mp"] = 999
		enemy["hp"] = int(enemy.get("max_hp", 9999))
		await battle._perform_skill(actor, str(item[0]), str(item[1]))
	print("SKILL_FX_INTEGRATION_OK")
	get_tree().quit(0)
