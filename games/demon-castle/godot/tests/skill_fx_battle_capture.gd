extends Node

var _main: Node


func _ready() -> void:
	var out_dir := OS.get_environment("SKILL_FX_CAPTURE_DIR")
	if out_dir.is_empty():
		out_dir = "/tmp/skill-fx-capture"
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	await get_tree().process_frame
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().create_timer(1.5).timeout
	print("MAIN_READY world=%s overlay=%s" % [str(_main.world), str(_main.active_overlay)])
	_main._begin_new_game()
	await get_tree().create_timer(0.5).timeout
	for _index in range(4):
		_main._next_intro_slide()
	await get_tree().create_timer(0.8).timeout
	if _main.world != null and _main.world._paused and not _main.cutscene_lines.is_empty():
		_main._finish_cutscene()
		await get_tree().create_timer(0.3).timeout
	print("BEFORE_BATTLE world=%s overlay=%s" % [str(_main.world), str(_main.active_overlay)])
	_main._start_battle("catacomb-depths", {"pacing": 1.0, "auto_battle": false, "apply_rewards": false})
	await get_tree().create_timer(3.2).timeout
	print("AFTER_BATTLE battle=%s" % str(_main.battle_scene))
	var battle: Control = _main.battle_scene
	if battle == null:
		push_error("battle missing")
		get_tree().quit(1)
		return
	var enemies: Array[Dictionary] = battle._living_enemies()
	if enemies.is_empty():
		push_error("no enemies")
		get_tree().quit(1)
		return
	var target_view: Control = enemies[0].get("view", null)
	var kinds := ["slash", "dark", "ice", "star", "holy", "axe", "thrust"]
	for kind in kinds:
		battle._spawn_skill_effect(kind, target_view, Color("#e8d8ff"))
		await get_tree().create_timer(0.13).timeout
		var image := get_viewport().get_texture().get_image()
		image.save_png("%s/%s.png" % [out_dir, kind])
		await get_tree().create_timer(0.45).timeout
	print("SKILL_FX_CAPTURE_OK")
	get_tree().quit(0)
