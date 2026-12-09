class_name SideBattleScene
extends Node2D

signal battle_ended(result: Dictionary)

const ARENA_LEFT := 110.0
const ARENA_RIGHT := 1170.0
const GROUND_Y := 520.0
const GRAVITY := 1480.0

var enemy_id: String = ""
var enemy_data: Dictionary = {}
var roamer_id: String = ""
var is_boss: bool = false
var boss_flag: String = ""

# Hero physics & state
var hero_pos: Vector2 = Vector2(300.0, GROUND_Y)
var hero_vel: Vector2 = Vector2.ZERO
var hero_facing: int = 1
var hero_state: String = "idle" # idle, startup, active, recovery, guard, hurt
var hero_state_timer: float = 0.0
var hero_hit_done: bool = false
var hero_multihit_remaining: int = 0
var hero_multihit_tick: float = 0.0
var hero_invuln: float = 0.0
var hero_guard_window: float = 0.0
var hero_atk_buff_timer: float = 0.0
var hero_is_art_attack: bool = false
var hero_current_art: Dictionary = {}

# Enemy physics & state
var enemy_pos: Vector2 = Vector2(920.0, GROUND_Y)
var enemy_vel: Vector2 = Vector2.ZERO
var enemy_facing: int = -1
var enemy_hp: int = 100
var enemy_max_hp: int = 100
var enemy_weapon_dur: int = 40
var enemy_max_weapon_dur: int = 40
var enemy_weapon_broken: bool = false
var enemy_state: String = "idle" # idle, telegraph, active, recovery, hurt
var enemy_state_timer: float = 0.0
var enemy_cooldown: float = 1.0
var enemy_hit_done: bool = false

var hitstop_timer: float = 0.0
var battle_active: bool = false
var projectiles: Array = []
var floating_texts: Array = []
var slash_fx_timer: float = 0.0
var slash_fx_rect: Rect2 = Rect2()
var slash_fx_color: Color = Color.WHITE

# Visual nodes
var _arena_bg_tex: Texture2D = null
var _hero_sprite: Sprite2D
var _enemy_sprite: Sprite2D
var _hud_layer: CanvasLayer
var _hero_hp_bar: ProgressBar
var _hero_mp_bar: ProgressBar
var _hero_dur_bar: ProgressBar
var _hero_weapon_lbl: Label
var _enemy_name_lbl: Label
var _enemy_hp_bar: ProgressBar
var _enemy_dur_bar: ProgressBar
var _banner_lbl: Label
var _slot_buttons: Array[Button] = []

# Touch / virtual hold flags
var _hold_left: bool = false
var _hold_right: bool = false
var _hold_guard: bool = false


func _ready() -> void:
	_build_visuals()


func _build_visuals() -> void:
	_hero_sprite = Sprite2D.new()
	_hero_sprite.texture = _load_tex("res://assets/sprites/hero_walk.png")
	_hero_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hero_sprite.scale = Vector2(1.85, 1.85)
	_hero_sprite.offset = Vector2(0, -24)
	add_child(_hero_sprite)

	_enemy_sprite = Sprite2D.new()
	_enemy_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_enemy_sprite.scale = Vector2(1.45, 1.45)
	_enemy_sprite.offset = Vector2(0, -34)
	add_child(_enemy_sprite)

	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 10
	_hud_layer.visible = false
	add_child(_hud_layer)

	# Top Left: Hero HP / MP (stacked directly) + Active Weapon DUR
	var left_panel := PanelContainer.new()
	left_panel.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(14, 10, 10))
	left_panel.position = Vector2(20, 16)
	left_panel.custom_minimum_size = Vector2(360, 0)
	_hud_layer.add_child(left_panel)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 5)
	left_panel.add_child(lv)

	_hero_weapon_lbl = Label.new()
	_hero_weapon_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	_hero_weapon_lbl.add_theme_font_size_override("font_size", 18)
	lv.add_child(_hero_weapon_lbl)

	_hero_hp_bar = _make_bar(UIStyle.HP_GREEN, 16)
	lv.add_child(_hero_hp_bar)
	_hero_mp_bar = _make_bar(UIStyle.MP_BLUE, 10)
	lv.add_child(_hero_mp_bar)
	_hero_dur_bar = _make_bar(UIStyle.DUR_AMBER, 12)
	lv.add_child(_hero_dur_bar)

	# Weapon Hot-Swap 3 slots
	var slot_row := HBoxContainer.new()
	slot_row.add_theme_constant_override("separation", 6)
	lv.add_child(slot_row)
	for i in range(3):
		var sb := Button.new()
		sb.text = "武器%d" % (i + 1)
		UIStyle.style_button(sb)
		sb.add_theme_font_size_override("font_size", 14)
		var idx := i
		sb.pressed.connect(func() -> void: switch_weapon_slot(idx))
		slot_row.add_child(sb)
		_slot_buttons.append(sb)

	# Top Right: Enemy HP + Enemy Weapon DUR (Weapon Break gauge)
	var right_panel := PanelContainer.new()
	right_panel.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(14, 10, 10))
	right_panel.position = Vector2(880, 16)
	right_panel.custom_minimum_size = Vector2(380, 0)
	_hud_layer.add_child(right_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right_panel.add_child(rv)

	_enemy_name_lbl = Label.new()
	_enemy_name_lbl.add_theme_color_override("font_color", UIStyle.IVORY)
	_enemy_name_lbl.add_theme_font_size_override("font_size", 18)
	rv.add_child(_enemy_name_lbl)

	_enemy_hp_bar = _make_bar(UIStyle.DANGER_RED, 16)
	rv.add_child(_enemy_hp_bar)
	_enemy_dur_bar = _make_bar(UIStyle.DUR_AMBER, 12)
	rv.add_child(_enemy_dur_bar)

	# Center event banner (Weapon Break / Parry / Victory)
	_banner_lbl = Label.new()
	_banner_lbl.position = Vector2(340, 125)
	_banner_lbl.custom_minimum_size = Vector2(600, 44)
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_lbl.add_theme_color_override("font_color", UIStyle.GOLD_BRIGHT)
	_banner_lbl.add_theme_font_size_override("font_size", 30)
	_hud_layer.add_child(_banner_lbl)

	# Bottom compact action bar (works for touch + mouse + shows keybind)
	var bottom := PanelContainer.new()
	bottom.add_theme_stylebox_override("panel", UIStyle.make_glass_panel(12, 8, 10))
	bottom.position = Vector2(180, 628)
	_hud_layer.add_child(bottom)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	bottom.add_child(act_row)

	var b_left := _make_hold_btn("← [A]", func(p: bool) -> void: _hold_left = p)
	var b_right := _make_hold_btn("→ [D]", func(p: bool) -> void: _hold_right = p)
	var b_jump := _make_tap_btn("跳跃 [K]", func() -> void: trigger_jump())
	var b_atk := _make_tap_btn("攻击 [J]", func() -> void: trigger_attack())
	var b_guard := _make_hold_btn("防御/弹反 [L]", func(p: bool) -> void:
		if p and not _hold_guard:
			trigger_guard_start()
		_hold_guard = p
	)
	var b_art := _make_tap_btn("秘传 [U]", func() -> void: trigger_secret_art())
	var b_g_atk := _make_tap_btn("护卫攻击 [I]", func() -> void: trigger_guardian_spell(true))
	var b_g_sup := _make_tap_btn("护卫支援 [O]", func() -> void: trigger_guardian_spell(false))

	for b in [b_left, b_right, b_jump, b_atk, b_guard, b_art, b_g_atk, b_g_sup]:
		act_row.add_child(b)


func _make_bar(fill_color: Color, height: int) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, height)
	bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.14, 0.12, 0.18, 0.95)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill_color
	fg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	return bar


func _make_tap_btn(label: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label
	UIStyle.style_button(b)
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	return b


func _make_hold_btn(label: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label
	UIStyle.style_button(b)
	b.add_theme_font_size_override("font_size", 15)
	b.button_down.connect(func() -> void: cb.call(true))
	b.button_up.connect(func() -> void: cb.call(false))
	return b


func set_battle_visible(v: bool) -> void:
	visible = v
	if _hud_layer != null:
		_hud_layer.visible = v


func start_battle(p_enemy_id: String, p_roamer_id: String = "", p_is_boss: bool = false, p_boss_flag: String = "", p_arena_bg: String = "ruins") -> void:
	var bg_path := "res://assets/cg/battle_outdoor_cg.png" if p_arena_bg == "outdoor" else "res://assets/cg/battle_ruins_cg.png"
	_arena_bg_tex = _load_tex(bg_path)
	enemy_id = p_enemy_id
	roamer_id = p_roamer_id
	is_boss = p_is_boss
	boss_flag = p_boss_flag
	enemy_data = DataDB.enemies[enemy_id]

	hero_pos = Vector2(300.0, GROUND_Y)
	hero_vel = Vector2.ZERO
	hero_facing = 1
	hero_state = "idle"
	hero_state_timer = 0.0
	hero_invuln = 0.0
	hero_atk_buff_timer = 0.0
	hero_is_art_attack = false

	enemy_pos = Vector2(920.0, GROUND_Y)
	enemy_vel = Vector2.ZERO
	enemy_facing = -1
	enemy_max_hp = int(enemy_data["hp"])
	enemy_hp = enemy_max_hp
	enemy_max_weapon_dur = int(enemy_data["weapon_dur"])
	enemy_weapon_dur = enemy_max_weapon_dur
	enemy_weapon_broken = false
	enemy_state = "idle"
	enemy_state_timer = 0.0
	enemy_cooldown = 0.9

	_hero_sprite.texture = _load_tex(GameState.get_hero_walk_sprite())
	_enemy_sprite.texture = _load_tex(enemy_data["sprite"])
	_enemy_sprite.scale = Vector2(1.75, 1.75) if is_boss else Vector2(1.45, 1.45)

	projectiles.clear()
	floating_texts.clear()
	_banner_lbl.text = ""
	hitstop_timer = 0.0
	battle_active = true
	_refresh_hud()


func switch_weapon_slot(idx: int) -> void:
	if idx < 0 or idx >= 3:
		return
	if GameState.equipped_weapon_uids[idx] != "":
		GameState.active_slot_idx = idx
		AudioManager.play_sfx("ui_click")
		_refresh_hud()


func trigger_jump() -> void:
	if not battle_active:
		return
	if hero_pos.y >= GROUND_Y - 1.0 and hero_state in ["idle", "guard"]:
		hero_vel.y = -580.0


func trigger_guard_start() -> void:
	if not battle_active:
		return
	if hero_state == "idle":
		hero_state = "guard"
		hero_guard_window = 0.20 # Perfect parry window


func trigger_attack() -> bool:
	if not battle_active or hero_state not in ["idle", "guard"]:
		return false
	var w := GameState.get_active_weapon()
	var wc: Dictionary = DataDB.weapon_classes[w.get("weapon_class", "sword")]
	hero_is_art_attack = false
	hero_state = "startup"
	hero_state_timer = float(wc["startup_s"])
	hero_hit_done = false
	hero_multihit_remaining = int(wc.get("multi_hit", 1))
	hero_multihit_tick = 0.0
	_consume_player_dur(int(wc.get("dur_cost_attack", 1)))
	AudioManager.play_sfx("swing")
	return true


func trigger_secret_art() -> bool:
	if not battle_active or hero_state not in ["idle", "guard"]:
		return false
	var w := GameState.get_active_weapon()
	if w.is_empty():
		return false
	var aid: String = w.get("secret_art_id", "art_gale_slash")
	var art: Dictionary = DataDB.secret_arts.get(aid, DataDB.secret_arts["art_gale_slash"])
	if int(w["dur"]) < int(art["dur_cost"]):
		_spawn_text(hero_pos + Vector2(0, -90), "耐久不足!", UIStyle.DANGER_RED)
		return false
	_consume_player_dur(int(art["dur_cost"]))
	hero_is_art_attack = true
	hero_current_art = art
	hero_state = "startup"
	hero_state_timer = 0.10
	hero_hit_done = false
	hero_multihit_remaining = int(art.get("hits", 2))
	hero_multihit_tick = 0.0
	_banner_lbl.text = "秘传 · %s!" % art["name"]
	AudioManager.play_sfx("magic")
	return true


func trigger_guardian_spell(is_offensive: bool) -> bool:
	if not battle_active:
		return false
	if not GameState.has_guardian():
		_spawn_text(hero_pos + Vector2(0, -90), "尚未契约护卫兽", UIStyle.MUTED)
		return false
	var g := GameState.get_guardian()
	if is_offensive:
		var sp: Dictionary = g["attack_spell"]
		var cost := int(sp["mp_cost"])
		if GameState.mp < cost:
			_spawn_text(hero_pos + Vector2(0, -90), "MP不足!", UIStyle.MP_BLUE)
			return false
		GameState.mp -= cost
		projectiles.append({
			"pos": hero_pos + Vector2(hero_facing * 44.0, -48.0),
			"vel": Vector2(hero_facing * 560.0, 0.0),
			"damage": int(sp["power"]) + GameState.level * 5,
			"break_dmg": int(sp["break_power"]),
			"color": Color(g["accent_color"]),
			"radius": 20.0,
			"life": 1.6,
		})
		_banner_lbl.text = "%s · %s!" % [g["name"], sp["name"]]
		AudioManager.play_sfx("magic")
		_refresh_hud()
		return true
	else:
		var sp: Dictionary = g["support_spell"]
		var cost := int(sp["mp_cost"])
		if GameState.mp < cost:
			_spawn_text(hero_pos + Vector2(0, -90), "MP不足!", UIStyle.MP_BLUE)
			return false
		GameState.mp -= cost
		GameState.hp = min(GameState.max_hp, GameState.hp + int(sp["heal_hp"]))
		var w := GameState.get_active_weapon()
		if not w.is_empty():
			var st := GameState.get_weapon_stats(w)
			w["broken"] = false
			w["dur"] = min(st["max_dur"], int(w["dur"]) + int(sp["restore_dur"]))
		hero_atk_buff_timer = max(hero_atk_buff_timer, float(sp["atk_buff_s"]))
		_spawn_text(hero_pos + Vector2(0, -95), "+%d HP / +%d DUR" % [int(sp["heal_hp"]), int(sp["restore_dur"])], UIStyle.HP_GREEN)
		_banner_lbl.text = "%s · %s!" % [g["name"], sp["name"]]
		AudioManager.play_sfx("magic")
		_refresh_hud()
		return true


func _unhandled_input(event: InputEvent) -> void:
	if not battle_active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_J, KEY_Z]:
			trigger_attack()
		elif event.keycode in [KEY_K, KEY_X, KEY_SPACE]:
			trigger_jump()
		elif event.keycode in [KEY_L, KEY_C]:
			trigger_guard_start()
		elif event.keycode in [KEY_U, KEY_V]:
			trigger_secret_art()
		elif event.keycode in [KEY_I, KEY_B]:
			trigger_guardian_spell(true)
		elif event.keycode in [KEY_O, KEY_N]:
			trigger_guardian_spell(false)
		elif event.keycode == KEY_1:
			switch_weapon_slot(0)
		elif event.keycode == KEY_2:
			switch_weapon_slot(1)
		elif event.keycode == KEY_3:
			switch_weapon_slot(2)
		elif event.keycode in [KEY_Q, KEY_TAB]:
			switch_weapon_slot((GameState.active_slot_idx + 1) % 3)


func _process(delta: float) -> void:
	if not battle_active:
		return
	step_simulation(delta)
	queue_redraw()


func step_simulation(delta: float) -> void:
	if hitstop_timer > 0.0:
		hitstop_timer = max(0.0, hitstop_timer - delta)
		return

	if hero_invuln > 0.0:
		hero_invuln = max(0.0, hero_invuln - delta)
	if hero_atk_buff_timer > 0.0:
		hero_atk_buff_timer = max(0.0, hero_atk_buff_timer - delta)
	if slash_fx_timer > 0.0:
		slash_fx_timer = max(0.0, slash_fx_timer - delta)

	_step_hero(delta)
	_step_enemy(delta)
	_step_projectiles(delta)
	_step_floating_texts(delta)

	_hero_sprite.position = hero_pos
	_hero_sprite.flip_h = (hero_facing < 0)
	_hero_sprite.modulate = Color(1.0, 0.55, 0.55, 1.0) if hero_state == "hurt" else Color.WHITE

	_enemy_sprite.position = enemy_pos
	_enemy_sprite.flip_h = (enemy_facing > 0)
	if enemy_state == "telegraph":
		_enemy_sprite.modulate = Color(1.3, 0.85, 0.55, 1.0)
	elif enemy_state == "hurt":
		_enemy_sprite.modulate = Color(1.4, 0.5, 0.5, 1.0)
	else:
		_enemy_sprite.modulate = Color.WHITE

	_refresh_hud()


func _step_hero(delta: float) -> void:
	var move_x := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) or _hold_left:
		move_x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) or _hold_right:
		move_x += 1.0
	var guard_held := Input.is_key_pressed(KEY_L) or Input.is_key_pressed(KEY_C) or _hold_guard

	if hero_state == "idle":
		if move_x != 0.0:
			hero_facing = 1 if move_x > 0.0 else -1
			hero_vel.x = move_x * 290.0
		else:
			hero_vel.x = move_toward(hero_vel.x, 0.0, 1400.0 * delta)
		if guard_held:
			hero_state = "guard"
			hero_guard_window = 0.20
	elif hero_state == "guard":
		hero_vel.x = move_toward(hero_vel.x, 0.0, 1600.0 * delta)
		hero_guard_window = max(0.0, hero_guard_window - delta)
		if not guard_held:
			hero_state = "idle"
	elif hero_state == "startup":
		hero_vel.x = move_toward(hero_vel.x, 0.0, 1400.0 * delta)
		hero_state_timer -= delta
		if hero_state_timer <= 0.0:
			var w := GameState.get_active_weapon()
			var wc: Dictionary = DataDB.weapon_classes[w.get("weapon_class", "sword")]
			hero_state = "active"
			hero_state_timer = 0.24 if hero_is_art_attack else float(wc["active_s"])
			if hero_is_art_attack and hero_current_art.get("is_ranged", false):
				_fire_art_projectiles()
			elif not hero_is_art_attack and wc.get("is_ranged", false):
				_fire_bow_arrow()
	elif hero_state == "active":
		hero_state_timer -= delta
		var w := GameState.get_active_weapon()
		var wc: Dictionary = DataDB.weapon_classes[w.get("weapon_class", "sword")]
		var is_ranged_now: bool = (hero_is_art_attack and hero_current_art.get("is_ranged", false)) or (not hero_is_art_attack and wc.get("is_ranged", false))
		if not is_ranged_now:
			hero_multihit_tick -= delta
			if hero_multihit_remaining > 0 and hero_multihit_tick <= 0.0:
				_check_melee_hit()
				hero_multihit_remaining -= 1
				hero_multihit_tick = 0.065
		if hero_state_timer <= 0.0:
			hero_state = "recovery"
			hero_state_timer = 0.20 if hero_is_art_attack else float(wc["recovery_s"])
	elif hero_state == "recovery" or hero_state == "hurt":
		hero_vel.x = move_toward(hero_vel.x, 0.0, 1200.0 * delta)
		hero_state_timer -= delta
		if hero_state_timer <= 0.0:
			hero_state = "idle"

	hero_vel.y += GRAVITY * delta
	hero_pos += hero_vel * delta
	if hero_pos.y >= GROUND_Y:
		hero_pos.y = GROUND_Y
		hero_vel.y = 0.0
	hero_pos.x = clampf(hero_pos.x, ARENA_LEFT, ARENA_RIGHT)


func _fire_bow_arrow() -> void:
	var w := GameState.get_active_weapon()
	var wc: Dictionary = DataDB.weapon_classes["bow"]
	var dmg_info := _calc_player_damage(1.0, 1.0)
	projectiles.append({
		"pos": hero_pos + Vector2(hero_facing * 36.0, -44.0),
		"vel": Vector2(hero_facing * float(wc.get("projectile_speed", 640.0)), 0.0),
		"damage": dmg_info["damage"],
		"break_dmg": dmg_info["break_dmg"],
		"lifesteal": dmg_info["lifesteal"],
		"color": Color("#81c784"),
		"radius": 11.0,
		"life": 1.2,
	})


func _fire_art_projectiles() -> void:
	var hits := int(hero_current_art.get("hits", 3))
	var mult := float(hero_current_art.get("damage_mult", 2.2)) / float(max(1, hits))
	var bmult := float(hero_current_art.get("break_mult", 1.5)) / float(max(1, hits))
	for i in range(hits):
		var dmg_info := _calc_player_damage(mult, bmult)
		projectiles.append({
			"pos": hero_pos + Vector2(hero_facing * (34.0 + i * 24.0), -46.0 - (i - 1) * 14.0),
			"vel": Vector2(hero_facing * 680.0, 0.0),
			"damage": dmg_info["damage"],
			"break_dmg": dmg_info["break_dmg"],
			"lifesteal": dmg_info["lifesteal"],
			"color": UIStyle.GOLD_BRIGHT,
			"radius": 14.0,
			"life": 1.3,
		})


func _check_melee_hit() -> void:
	var w := GameState.get_active_weapon()
	var wc: Dictionary = DataDB.weapon_classes[w.get("weapon_class", "sword")]
	var hb: Dictionary = wc["hitbox"]
	var reach_w := float(hero_current_art.get("range", hb["w"])) if hero_is_art_attack else float(hb["w"])
	var rect_x := hero_pos.x + (float(hb["x"]) if hero_facing > 0 else -(float(hb["x"]) + reach_w))
	var atk_rect := Rect2(rect_x, hero_pos.y + float(hb["y"]) - 20.0, reach_w, float(hb["h"]) + 20.0)
	slash_fx_rect = atk_rect
	slash_fx_timer = 0.12
	slash_fx_color = UIStyle.GOLD_BRIGHT if hero_is_art_attack else Color(wc["accent_color"])

	var enemy_rect := Rect2(enemy_pos.x - 42.0, enemy_pos.y - 96.0, 84.0, 96.0)
	if atk_rect.intersects(enemy_rect):
		var mult := 1.0
		var bmult := 1.0
		if hero_is_art_attack:
			var hits := float(max(1, int(hero_current_art.get("hits", 1))))
			mult = float(hero_current_art.get("damage_mult", 2.0)) / hits
			bmult = float(hero_current_art.get("break_mult", 1.5)) / hits
		else:
			var mh := float(max(1, int(wc.get("multi_hit", 1))))
			mult = 1.0 / mh * (1.28 if mh > 1.0 else 1.0)
		var dmg_info := _calc_player_damage(mult, bmult)
		_apply_enemy_hit(dmg_info["damage"], dmg_info["break_dmg"], dmg_info["lifesteal"], float(wc["hitstop_s"]), float(wc["knockback"]))


func _calc_player_damage(skill_mult: float, skill_break_mult: float) -> Dictionary:
	var w := GameState.get_active_weapon()
	var wc: Dictionary = DataDB.weapon_classes[w.get("weapon_class", "sword")]
	var st := GameState.get_weapon_stats(w)
	var acc := GameState.get_accessory_bonus()
	var raw_atk := float(GameState.base_atk + int(st["atk"]) + int(acc.get("atk", 0)))
	if hero_atk_buff_timer > 0.0:
		raw_atk *= 1.25
	var edef := float(enemy_data["def"])
	var base_dmg := maxf(6.0, (raw_atk - edef * 0.48) * skill_mult)
	var crit_chance := 0.10 + float(st["crit_bonus"]) + float(acc.get("crit", 0.0))
	if randf() < crit_chance:
		base_dmg *= 1.45
	var break_dmg := int(round(maxf(3.0, (8.0 + raw_atk * 0.12) * float(wc["weapon_break_mult"]) * (1.0 + float(st["break_bonus"]) + float(acc.get("break_bonus", 0.0))) * skill_break_mult)))
	return {
		"damage": int(round(base_dmg)),
		"break_dmg": break_dmg,
		"lifesteal": float(st["lifesteal"]),
	}


func _apply_enemy_hit(dmg: int, break_dmg: int, lifesteal: float, hitstop: float, kb: float) -> void:
	enemy_hp = max(0, enemy_hp - dmg)
	if lifesteal > 0.0:
		var heal: int = maxi(1, int(round(dmg * lifesteal)))
		GameState.hp = min(GameState.max_hp, GameState.hp + heal)
	_spawn_text(enemy_pos + Vector2(randf_range(-16, 16), -100), "-%d" % dmg, UIStyle.GOLD_BRIGHT)
	AudioManager.play_sfx("hit")
	hitstop_timer = max(hitstop_timer, hitstop)
	enemy_vel.x = hero_facing * kb * (0.45 if is_boss else 0.85)
	if not is_boss or enemy_state == "idle":
		enemy_state = "hurt"
		enemy_state_timer = 0.22

	# Weapon Break check!
	if not enemy_weapon_broken:
		enemy_weapon_dur = max(0, enemy_weapon_dur - break_dmg)
		if enemy_weapon_dur <= 0:
			enemy_weapon_broken = true
			enemy_state = "hurt"
			enemy_state_timer = 0.95
			hitstop_timer = 0.14
			_banner_lbl.text = "武器破坏! %s 的武器折断了!" % enemy_data["name"]
			_spawn_text(enemy_pos + Vector2(0, -135), "WEAPON BREAK!", UIStyle.DANGER_RED)
			AudioManager.play_sfx("break")

	if enemy_hp <= 0:
		_finish_battle(true)


func _step_enemy(delta: float) -> void:
	enemy_facing = -1 if hero_pos.x < enemy_pos.x else 1
	var dist := absf(hero_pos.x - enemy_pos.x)
	var atk_range := float(enemy_data["attack_range"])

	if enemy_state == "idle":
		enemy_cooldown = max(0.0, enemy_cooldown - delta)
		if dist > atk_range - 12.0:
			enemy_vel.x = enemy_facing * float(enemy_data["speed"])
		else:
			enemy_vel.x = move_toward(enemy_vel.x, 0.0, 1200.0 * delta)
			if enemy_cooldown <= 0.0:
				enemy_state = "telegraph"
				enemy_state_timer = float(enemy_data["telegraph_s"])
				enemy_hit_done = false
	elif enemy_state == "telegraph":
		enemy_vel.x = move_toward(enemy_vel.x, 0.0, 1400.0 * delta)
		enemy_state_timer -= delta
		if enemy_state_timer <= 0.0:
			enemy_state = "active"
			enemy_state_timer = 0.16
	elif enemy_state == "active":
		enemy_state_timer -= delta
		if not enemy_hit_done and dist <= atk_range + 22.0 and absf(hero_pos.y - enemy_pos.y) <= 74.0:
			enemy_hit_done = true
			_apply_player_hit()
		if enemy_state_timer <= 0.0:
			enemy_state = "recovery"
			enemy_state_timer = 0.35
			enemy_cooldown = float(enemy_data["attack_cooldown"])
	elif enemy_state == "recovery" or enemy_state == "hurt":
		enemy_vel.x = move_toward(enemy_vel.x, 0.0, 1200.0 * delta)
		enemy_state_timer -= delta
		if enemy_state_timer <= 0.0:
			enemy_state = "idle"

	enemy_pos.x = clampf(enemy_pos.x + enemy_vel.x * delta, ARENA_LEFT, ARENA_RIGHT)
	enemy_pos.y = GROUND_Y


func _apply_player_hit() -> void:
	if hero_invuln > 0.0:
		return
	var eatk := float(enemy_data["atk"])
	if enemy_weapon_broken:
		eatk *= 0.55 # Broken enemy weapon hits much weaker
	var w := GameState.get_active_weapon()
	var st := GameState.get_weapon_stats(w)
	var acc_def := int(GameState.get_accessory_bonus().get("def", 0))
	var pdef := float(GameState.base_def + int(st["def"]) + acc_def)
	var dmg: int = maxi(4, int(round(eatk - pdef * 0.45)))

	if hero_state == "guard":
		if hero_guard_window > 0.0:
			# PERFECT PARRY!
			AudioManager.play_sfx("parry")
			hitstop_timer = 0.10
			_banner_lbl.text = "精准弹反! 敌方武器受损!"
			_spawn_text(hero_pos + Vector2(0, -105), "PARRY!", UIStyle.GOLD_BRIGHT)
			enemy_state = "hurt"
			enemy_state_timer = 0.70
			enemy_vel.x = -enemy_facing * 240.0
			_apply_enemy_hit(maxi(8, int(dmg * 0.6)), 18, 0.0, 0.08, 220.0)
			return
		else:
			# Normal Guard
			var reduced: int = maxi(1, int(round(dmg * 0.30)))
			GameState.hp = max(0, GameState.hp - reduced)
			var wc: Dictionary = DataDB.weapon_classes[w.get("weapon_class", "sword")]
			_consume_player_dur(int(wc.get("dur_cost_guard", 2)))
			_spawn_text(hero_pos + Vector2(0, -90), "格挡 -%d" % reduced, UIStyle.MP_BLUE)
			AudioManager.play_sfx("parry")
			hero_invuln = 0.35
			if GameState.hp <= 0:
				_finish_battle(false)
			return

	GameState.hp = max(0, GameState.hp - dmg)
	hero_state = "hurt"
	hero_state_timer = 0.25
	hero_invuln = 0.55
	hero_vel.x = enemy_facing * 200.0
	_spawn_text(hero_pos + Vector2(0, -95), "-%d" % dmg, UIStyle.DANGER_RED)
	AudioManager.play_sfx("hit")
	if GameState.hp <= 0:
		_finish_battle(false)


func _consume_player_dur(amount: int) -> void:
	var w := GameState.get_active_weapon()
	if w.is_empty():
		return
	w["dur"] = max(0, int(w["dur"]) - amount)
	if int(w["dur"]) <= 0 and not w.get("broken", false):
		w["broken"] = true
		_banner_lbl.text = "警告：%s 耐久耗尽已破损！可按 [Q] 切换武器" % w["name"]
		AudioManager.play_sfx("break")


func _step_projectiles(delta: float) -> void:
	var enemy_rect := Rect2(enemy_pos.x - 42.0, enemy_pos.y - 96.0, 84.0, 96.0)
	for i in range(projectiles.size() - 1, -1, -1):
		var p: Dictionary = projectiles[i]
		p["pos"] += p["vel"] * delta
		p["life"] -= delta
		if enemy_rect.has_point(p["pos"]):
			_apply_enemy_hit(int(p["damage"]), int(p["break_dmg"]), float(p.get("lifesteal", 0.0)), 0.03, 120.0)
			projectiles.remove_at(i)
			continue
		if p["life"] <= 0.0 or p["pos"].x < ARENA_LEFT - 60.0 or p["pos"].x > ARENA_RIGHT + 60.0:
			projectiles.remove_at(i)


func _step_floating_texts(delta: float) -> void:
	for i in range(floating_texts.size() - 1, -1, -1):
		floating_texts[i]["pos"].y -= 42.0 * delta
		floating_texts[i]["life"] -= delta
		if floating_texts[i]["life"] <= 0.0:
			floating_texts.remove_at(i)


func _spawn_text(pos: Vector2, text: String, color: Color) -> void:
	floating_texts.append({ "pos": pos, "text": text, "color": color, "life": 0.85 })


func _finish_battle(victory: bool) -> void:
	battle_active = false
	var summary := {
		"victory": victory,
		"enemy_id": enemy_id,
		"enemy_name": enemy_data["name"],
		"roamer_id": roamer_id,
		"is_boss": is_boss,
		"boss_flag": boss_flag,
		"weapon_broken": enemy_weapon_broken,
		"exp": 0,
		"gold": 0,
		"leveled_up": false,
		"drops": [],
		"unlocked_art": "",
		"unlocked_recipe": "",
	}
	if victory:
		var exp_gain := int(enemy_data["exp"])
		var gold_gain := int(enemy_data["gold"])
		GameState.gold += gold_gain
		GameState.guardian_affinity += 3 if is_boss else 1
		summary["exp"] = exp_gain
		summary["gold"] = gold_gain
		summary["leveled_up"] = GameState.gain_exp(exp_gain)

		for d in enemy_data.get("drops", []):
			if randf() <= float(d["chance"]):
				GameState.add_material(d["item"], int(d["qty"]))
				summary["drops"].append("%s ×%d" % [DataDB.materials[d["item"]]["name"], int(d["qty"])])

		if enemy_weapon_broken:
			var bm: String = enemy_data.get("break_drop_material", "")
			var bq := int(enemy_data.get("break_drop_qty", 1))
			if bm != "":
				GameState.add_material(bm, bq)
				summary["drops"].append("[破武] %s ×%d" % [DataDB.materials[bm]["name"], bq])
			var bart: String = enemy_data.get("break_secret_art", "")
			if bart != "" and not GameState.unlocked_secret_arts.get(bart, false):
				GameState.unlocked_secret_arts[bart] = true
				summary["unlocked_art"] = DataDB.secret_arts[bart]["name"]
			var urec: String = enemy_data.get("unlock_recipe", "")
			if urec != "" and not GameState.unlocked_recipes.get(urec, false):
				GameState.unlocked_recipes[urec] = true
				summary["unlocked_recipe"] = DataDB.recipes_by_id[urec]["name"]
		elif enemy_data.get("unlock_recipe", "") != "":
			var urec2: String = enemy_data["unlock_recipe"]
			GameState.unlocked_recipes[urec2] = true
			summary["unlocked_recipe"] = DataDB.recipes_by_id[urec2]["name"]
	else:
		# Defeat sends hero back to smithery with full HP
		GameState.hp = GameState.max_hp
		GameState.mp = GameState.max_mp

	battle_ended.emit(summary)


func _refresh_hud() -> void:
	var w := GameState.get_active_weapon()
	var st := GameState.get_weapon_stats(w)
	_hero_weapon_lbl.text = "%s  Lv.%d" % [GameState.get_weapon_display_name(w), GameState.level]
	_hero_hp_bar.max_value = GameState.max_hp
	_hero_hp_bar.value = GameState.hp
	_hero_mp_bar.max_value = GameState.max_mp
	_hero_mp_bar.value = GameState.mp
	_hero_dur_bar.max_value = max(1, int(st["max_dur"]))
	_hero_dur_bar.value = int(w.get("dur", 0))

	for i in range(3):
		var uid: String = GameState.equipped_weapon_uids[i]
		var sw := GameState.get_weapon_by_uid(uid)
		if sw.is_empty():
			_slot_buttons[i].text = "[%d] 空" % (i + 1)
			_slot_buttons[i].disabled = true
		else:
			var mark := "★" if i == GameState.active_slot_idx else ""
			_slot_buttons[i].text = "%s[%d]%s" % [mark, i + 1, sw["name"]]
			_slot_buttons[i].disabled = false

	var wstatus := " (已破坏)" if enemy_weapon_broken else " · %s" % enemy_data.get("weapon_name", "")
	_enemy_name_lbl.text = "%s%s" % [enemy_data.get("name", ""), wstatus]
	_enemy_hp_bar.max_value = max(1, enemy_max_hp)
	_enemy_hp_bar.value = enemy_hp
	_enemy_dur_bar.max_value = max(1, enemy_max_weapon_dur)
	_enemy_dur_bar.value = enemy_weapon_dur


func _draw() -> void:
	# Authentic original SC2 Battle CG backdrop
	if _arena_bg_tex != null:
		draw_texture_rect(_arena_bg_tex, Rect2(0, 0, 1280, GROUND_Y + 24.0), false, Color(0.88, 0.88, 0.94, 1.0))
	else:
		draw_rect(Rect2(0, 0, 1280, 720), Color(0.06, 0.05, 0.09, 1.0))
	draw_rect(Rect2(0, GROUND_Y, 1280, 200), Color(0.11, 0.09, 0.14, 1.0))
	draw_line(Vector2(0, GROUND_Y), Vector2(1280, GROUND_Y), UIStyle.GOLD_BORDER, 3.0)
	# Subtle stone pillars in background
	for px in [160, 420, 680, 940, 1140]:
		draw_rect(Rect2(px, 120, 36, GROUND_Y - 120), Color(0.10, 0.08, 0.15, 0.65))

	# Guard shield aura
	if hero_state == "guard":
		var col := UIStyle.GOLD_BRIGHT if hero_guard_window > 0.0 else UIStyle.MP_BLUE
		draw_arc(hero_pos + Vector2(hero_facing * 26.0, -44.0), 34.0, -1.2, 1.2, 16, col, 4.0)

	# Active melee slash hitbox flash
	if slash_fx_timer > 0.0:
		var c := slash_fx_color
		c.a = 0.42
		draw_rect(slash_fx_rect, c)
		draw_rect(slash_fx_rect, slash_fx_color, false, 2.0)

	# Projectiles (Arrows & Guardian Spells)
	for p in projectiles:
		draw_circle(p["pos"], float(p["radius"]), p["color"])
		draw_circle(p["pos"], float(p["radius"]) * 0.55, Color.WHITE)

	# Floating combat numbers
	var font := ThemeDB.fallback_font
	for ft in floating_texts:
		draw_string(font, ft["pos"], ft["text"], HORIZONTAL_ALIGNMENT_CENTER, -1, 22, ft["color"])


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path)
	return null
