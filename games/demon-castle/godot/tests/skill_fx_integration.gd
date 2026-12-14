extends Node

# Runs real skills through a real battle scene.  skill_fx_smoke already checks
# that the effect nodes spawn and clean up; this probe checks that the battle
# pipeline actually resolves the skills: damage lowers HP, heal restores it.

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
	# catacomb-depths enemies carry no dodge bonus, so a damaging hit always
	# lands.  Give the target a huge HP pool so no skill can end the battle.
	enemy["max_hp"] = 999999
	enemy["hp"] = 999999
	for skill_id in ["blood-summon", "ice-bolt", "savage-impact", "prayer-halo", "asura-flash"]:
		actor["mp"] = 999
		enemy["hp"] = int(enemy.get("max_hp", 1))
		await battle._perform_skill(actor, str(skill_id), str(enemy.get("uid", "")))
		if not is_instance_valid(battle):
			push_error("battle scene vanished while casting %s" % skill_id)
			get_tree().quit(1)
			return
		if int(enemy.get("hp", 0)) >= int(enemy.get("max_hp", 1)):
			push_error("%s did not damage the enemy through the battle pipeline" % skill_id)
			get_tree().quit(1)
			return
	for skill_id in ["kong-mend", "holy-rain"]:
		actor["mp"] = 999
		for ally in battle.allies:
			ally["hp"] = 1
		await battle._perform_skill(actor, str(skill_id), str(actor.get("uid", "")))
		if not is_instance_valid(battle):
			push_error("battle scene vanished while casting %s" % skill_id)
			get_tree().quit(1)
			return
		if int(battle.allies[0].get("hp", 0)) <= 1:
			push_error("%s did not heal the party through the battle pipeline" % skill_id)
			get_tree().quit(1)
			return
	print("SKILL_FX_INTEGRATION_OK")
	get_tree().quit(0)
