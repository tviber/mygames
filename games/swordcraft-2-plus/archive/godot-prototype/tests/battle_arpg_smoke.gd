extends Node

var _failures: Array[String] = []
var _ended_summary: Dictionary = {}


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: %s" % msg)


func _ready() -> void:
	call_deferred("_run_tests")


func _step(b: SideBattleScene, seconds: float) -> void:
	var dt := 1.0 / 60.0
	var steps := int(ceil(seconds / dt))
	for _i in range(steps):
		if not b.battle_active:
			break
		b.step_simulation(dt)


func _run_tests() -> void:
	GameState.start_new_game("male")
	GameState.contract_guardian("kuuya")
	GameState.gold = 5000
	GameState.add_material("sc3_ore_00", 20)
	GameState.add_material("sc3_ore_01", 10)
	GameState.add_material("sc3_mat_14", 10)
	GameState.add_material("sc3_mat_06", 10)

	# Forge authentic SC3 axe & drill (sword & bow already owned)
	var axe: Dictionary = GameState.forge_weapon("sc3_w040", "sc3_ore_01")["weapon"]
	var drill: Dictionary = GameState.forge_weapon("sc3_w160", "sc3_ore_01")["weapon"]
	GameState.equip_weapon_to_slot(drill["uid"], 2)

	var battle := SideBattleScene.new()
	add_child(battle)
	battle.battle_ended.connect(func(res: Dictionary) -> void:
		_ended_summary = res
	)

	# 1. Test 3rd-gen Bow ranged arrow hit from far away
	GameState.active_slot_idx = 1 # hunter_bow
	battle.start_battle("slime_knight", "b1_r1", false, "")
	battle.hero_pos.x = 300.0
	battle.enemy_pos.x = 640.0
	var hp_before := battle.enemy_hp
	_assert(battle.trigger_attack(), "Bow attack should trigger")
	_step(battle, 1.0)
	_assert(battle.enemy_hp < hp_before, "Bow arrow projectile must damage enemy at range")

	# 2. Test Guardian Beast offensive & support spells
	GameState.hp = 80
	var mp_before := GameState.mp
	_assert(battle.trigger_guardian_spell(false), "Guardian support spell should succeed")
	_assert(GameState.hp > 80 and GameState.mp < mp_before, "Support spell must heal HP and spend MP")
	_assert(battle.trigger_guardian_spell(true), "Guardian attack spell should fire projectile")
	_step(battle, 0.8)

	# 3. Test Perfect Parry against enemy attack
	battle.hero_pos.x = 560.0
	battle.enemy_pos.x = 620.0
	battle.hero_state = "idle"
	battle.trigger_guard_start()
	var hero_hp_pre_parry := GameState.hp
	var enemy_dur_pre_parry := battle.enemy_weapon_dur
	battle._apply_player_hit()
	_assert(GameState.hp == hero_hp_pre_parry, "Perfect parry must block 100% HP damage")
	_assert(battle.enemy_weapon_dur < enemy_dur_pre_parry, "Perfect parry must damage enemy weapon durability")

	# 4. Test Boss Weapon Break + Victory using high-break Drill + Secret Art
	_ended_summary.clear()
	GameState.full_restore()
	GameState.equip_weapon_to_slot(drill["uid"], 0)
	GameState.equip_weapon_to_slot(axe["uid"], 1)
	GameState.active_slot_idx = 0
	battle.start_battle("boss_vanguard_knight", "", true, "boss_vanguard_knight_defeated")

	# Fight loop until boss defeated (use secret arts + drill melee)
	var safety := 0
	while battle.battle_active and safety < 140:
		safety += 1
		battle.hero_pos.x = battle.enemy_pos.x - 68.0
		battle.hero_facing = 1
		GameState.hp = GameState.max_hp # keep hero alive in deterministic boss break test
		var w := GameState.get_active_weapon()
		if int(w["dur"]) < 10:
			w["dur"] = 50
			w["broken"] = false
		if safety % 4 == 0:
			battle.trigger_secret_art()
		else:
			battle.trigger_attack()
		_step(battle, 0.45)

	_assert(not _ended_summary.is_empty(), "Boss battle must emit battle_ended")
	_assert(_ended_summary.get("victory", false), "Boss battle should end in victory")
	_assert(_ended_summary.get("weapon_broken", false), "Boss weapon must break during fight")
	_assert(GameState.unlocked_secret_arts.get("art_weapon_shatter", false), "Breaking Boss weapon must unlock art_weapon_shatter")

	if _failures.is_empty():
		print("BATTLE_ARPG_SMOKE_PASS")
		get_tree().quit(0)
	else:
		print("BATTLE_ARPG_SMOKE_FAIL count=%d" % _failures.size())
		get_tree().quit(1)
