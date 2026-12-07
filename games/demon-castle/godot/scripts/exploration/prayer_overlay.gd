extends Control

signal closed
signal teleport_requested(room_id: String)

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")

var _current_room_id := ""
var _current_room_label: Label
var _prayer_list: VBoxContainer
var _teleport_list: VBoxContainer
var _feedback: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_prayer(room_id: String = "") -> void:
	_current_room_id = room_id
	if _current_room_id.is_empty():
		_current_room_id = GameState.current_room
	visible = true
	_feedback.text = ""
	_refresh()
	move_to_front()


func close_prayer() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _build_interface() -> void:
	var compact := UILayout.is_compact(self)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.30, 0.23, 0.11, 0.32)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var outer_margin := MarginContainer.new()
	outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_theme_constant_override("margin_left", 20 if compact else 72)
	outer_margin.add_theme_constant_override("margin_top", 12 if compact else 24)
	outer_margin.add_theme_constant_override("margin_right", 20 if compact else 72)
	outer_margin.add_theme_constant_override("margin_bottom", 12 if compact else 24)
	add_child(outer_margin)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
		Color(1.0, 0.98, 0.91, 0.99),
		UIStyle.SKY,
		19,
		true
	))
	outer_margin.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	panel.add_child(content)

	var header := HBoxContainer.new()
	content.add_child(header)
	var title := UIStyle.make_label("祈祷与传送", 29, UIStyle.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(UIStyle.make_label("圣坛仍在回应", 15, UIStyle.SKY))
	var close_button := Button.new()
	close_button.text = "离开祈祷  ESC"
	close_button.custom_minimum_size = Vector2(142, 44)
	close_button.pressed.connect(close_prayer)
	header.add_child(close_button)

	var rule := HSeparator.new()
	content.add_child(rule)
	_current_room_label = UIStyle.make_label("", 18, UIStyle.HONEY_DARK)
	content.add_child(_current_room_label)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)
	var rest_button := Button.new()
	rest_button.text = "休息 · 恢复全体 HP/MP"
	rest_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rest_button.custom_minimum_size = Vector2(0, 44)
	rest_button.add_theme_font_size_override("font_size", 22)
	rest_button.pressed.connect(_rest_party)
	actions.add_child(rest_button)
	var save_button := Button.new()
	save_button.text = "保存旅途"
	save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_button.custom_minimum_size = Vector2(0, 44)
	save_button.add_theme_font_size_override("font_size", 22)
	save_button.pressed.connect(_save_game)
	actions.add_child(save_button)

	_feedback = UIStyle.make_label("", 16, UIStyle.LEAF)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_feedback)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var service_list := VBoxContainer.new()
	service_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	service_list.add_theme_constant_override("separation", 8)
	scroll.add_child(service_list)

	_prayer_list = VBoxContainer.new()
	_prayer_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prayer_list.add_theme_constant_override("separation", 6)
	service_list.add_child(_prayer_list)

	_teleport_list = VBoxContainer.new()
	_teleport_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_teleport_list.add_theme_constant_override("separation", 6)
	service_list.add_child(_teleport_list)


func _refresh() -> void:
	var room: Dictionary = DataDB.room(_current_room_id)
	_current_room_label.text = "当前圣坛：%s" % str(
		room.get("name", _current_room_id)
	)
	UIStyle.clear_children(_prayer_list)
	UIStyle.clear_children(_teleport_list)
	_refresh_prayers()
	_refresh_teleports()


func _refresh_prayers() -> void:
	var prayers := DataDB.prayers_for_room(_current_room_id)
	if prayers.is_empty():
		return
	_prayer_list.add_child(UIStyle.make_label("原版祈祷服务", 18, UIStyle.LEAF))
	for raw_prayer in prayers:
		if not (raw_prayer is Dictionary):
			continue
		var prayer: Dictionary = raw_prayer
		var prayer_id := str(prayer.get("id", ""))
		if prayer_id.is_empty():
			continue
		var availability := _prayer_availability(prayer)
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", UIStyle.panel_style(
			Color("f2fbff"),
			UIStyle.SKY_LIGHT,
			12,
			false
		))
		_prayer_list.add_child(row_panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)
		var text_content := VBoxContainer.new()
		text_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_content.add_theme_constant_override("separation", 2)
		row.add_child(text_content)
		text_content.add_child(UIStyle.make_label(
			str(prayer.get("label", prayer_id)),
			17,
			UIStyle.INK
		))
		var description := str(prayer.get("description", ""))
		if not bool(availability.get("ok", false)):
			description += "  " + str(availability.get("message", "不可用。"))
		var description_label := UIStyle.make_label(description, 15, UIStyle.INK_SOFT)
		description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_content.add_child(description_label)
		var action_button := Button.new()
		action_button.custom_minimum_size = Vector2(112, 42)
		action_button.add_theme_font_size_override("font_size", 20)
		action_button.text = str(availability.get("button", "祈愿"))
		action_button.disabled = not bool(availability.get("ok", false))
		action_button.tooltip_text = str(availability.get("message", ""))
		action_button.pressed.connect(_perform_prayer.bind(prayer_id))
		row.add_child(action_button)


func _refresh_teleports() -> void:
	_teleport_list.add_child(UIStyle.make_label("已访问的圣坛", 18, UIStyle.LEAF))
	var raw_rooms: Variant = DataDB.data.get("prayerRooms", [])
	if not (raw_rooms is Array):
		_teleport_list.add_child(UIStyle.make_label("尚无可传送记录。", 16, UIStyle.INK_SOFT))
		return
	var prayer_rooms: Array = raw_rooms
	var visited_count := 0
	for raw_room_id in prayer_rooms:
		var room_id := str(raw_room_id)
		if not bool(GameState.visited.get(room_id, false)):
			continue
		var destination: Dictionary = DataDB.room(room_id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_teleport_list.add_child(row)
		var label := UIStyle.make_label(
			"%s  ·  %s" % [
				str(destination.get("name", room_id)),
				str(destination.get("subtitle", "")),
			],
			16,
			UIStyle.INK
		)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := Button.new()
		button.text = "当前" if room_id == GameState.current_room else "传送"
		button.disabled = room_id == GameState.current_room
		button.custom_minimum_size = Vector2(92, 44)
		button.add_theme_font_size_override("font_size", 22)
		button.pressed.connect(_teleport.bind(room_id))
		row.add_child(button)
		visited_count += 1
	if visited_count == 0:
		_teleport_list.add_child(UIStyle.make_label("尚无可传送记录。", 16, UIStyle.INK_SOFT))


func _prayer_availability(prayer: Dictionary) -> Dictionary:
	if not bool(prayer.get("enabled", true)):
		return {
			"ok": false,
			"button": "不可用",
			"message": str(prayer.get("unavailable_reason", "此服务尚未迁移。")),
		}
	var once_flag := str(prayer.get("once_flag", ""))
	if not once_flag.is_empty() and bool(GameState.flags.get(once_flag, false)):
		return {
			"ok": false,
			"button": "已领取",
			"message": "这份一次性祝福已经领取。",
		}
	var prerequisites_value: Variant = prayer.get("prerequisite_flags", [])
	if prerequisites_value is Array:
		var prerequisites: Array = prerequisites_value
		for raw_flag in prerequisites:
			var flag := str(raw_flag)
			if not bool(GameState.flags.get(flag, false)):
				return {
					"ok": false,
					"button": "未解锁",
					"message": "需要先完成前一项原版祝福。",
				}
	var requirements_value: Variant = prayer.get("requires_original_items", [])
	if requirements_value is Array:
		var requirements: Array = requirements_value
		for raw_requirement in requirements:
			if not (raw_requirement is Dictionary):
				continue
			var requirement: Dictionary = raw_requirement
			var original_id := str(requirement.get("original_item_id", ""))
			var target := DataDB.original_item_target(original_id)
			if target.is_empty() or str(target.get("kind", "")) != "item":
				return {
					"ok": false,
					"button": "不可用",
					"message": "所需原版道具尚未映射到当前物品系统。",
				}
			var count := int(requirement.get("quantity", 1))
			if GameState.item_count(str(target.get("target_id", ""))) < count:
				return {
					"ok": false,
					"button": "缺道具",
					"message": "缺少启动此祈祷所需的物品。",
				}
	var button_text := "祈愿"
	if int(prayer.get("cost", 0)) > 0:
		button_text = "%d G" % int(prayer.get("cost", 0))
	return {"ok": true, "button": button_text, "message": ""}


func _perform_prayer(prayer_id: String, rolls: Array = []) -> Dictionary:
	var prayer := _find_prayer(prayer_id)
	if prayer.is_empty():
		return _prayer_failure("未找到对应的祈祷服务。", "unknown_prayer")
	var availability := _prayer_availability(prayer)
	if not bool(availability.get("ok", false)):
		return _prayer_failure(str(availability.get("message", "此祈祷不可用。")), "unavailable")
	var cost := maxi(int(prayer.get("cost", 0)), 0)
	if GameState.gold < cost:
		return _prayer_failure(
			"金币不足，还需要 %d G。" % maxi(cost - GameState.gold, 0),
			"insufficient_gold"
		)
	var cursor := [0]
	var roll_path: Array = []
	var branch := prayer
	if prayer.has("tree"):
		branch = _resolve_prayer_branch(prayer.get("tree", {}), rolls, cursor, roll_path)
	var effects_value: Variant = branch.get("effects", [])
	if not (effects_value is Array):
		return _prayer_failure("祈祷结果缺少奖励定义。", "invalid_effect")
	var effects: Array = effects_value
	var validation := _validate_prayer_effects(effects)
	if not bool(validation.get("ok", false)):
		return _prayer_failure(
			str(validation.get("message", "本次结果包含尚未迁移的奖励。")),
			str(validation.get("reason", "unresolved_reward"))
		)

	if cost > 0:
		GameState.gold -= cost
	var messages: Array[String] = []
	for raw_effect in effects:
		if raw_effect is Dictionary:
			_apply_prayer_effect(raw_effect, messages)
	var once_flag := str(prayer.get("once_flag", ""))
	if not once_flag.is_empty():
		GameState.flags[once_flag] = true
	GameState.state_changed.emit()
	GameState.save_game()
	var message := "祈祷应验。"
	if not messages.is_empty():
		message += " " + " ".join(messages)
	_set_feedback(message, true)
	_refresh()
	return {
		"ok": true,
		"prayer_id": prayer_id,
		"cost": cost,
		"effects": effects.duplicate(true),
		"roll_path": roll_path,
		"message": message,
	}


func _find_prayer(prayer_id: String) -> Dictionary:
	for raw_prayer in DataDB.prayers_for_room(_current_room_id):
		if not (raw_prayer is Dictionary):
			continue
		var prayer: Dictionary = raw_prayer
		if str(prayer.get("id", "")) == prayer_id:
			return prayer
	return {}


func _resolve_prayer_branch(
	node_value: Variant,
	rolls: Array,
	cursor: Array,
	path: Array
) -> Dictionary:
	if not (node_value is Dictionary):
		return {}
	var node: Dictionary = node_value
	var choices_value: Variant = node.get("choices", [])
	if choices_value is Array:
		var choices: Array = choices_value
		if not choices.is_empty():
			var choice_index := -1
			if int(cursor[0]) < rolls.size():
				choice_index = int(rolls[int(cursor[0])])
			else:
				choice_index = randi_range(0, choices.size() - 1)
			cursor[0] = int(cursor[0]) + 1
			choice_index = posmod(choice_index, choices.size())
			path.append(choice_index)
			return _resolve_prayer_branch(
				choices[choice_index],
				rolls,
				cursor,
				path
			)
	var leaf := node.duplicate(true)
	leaf["roll_path"] = path.duplicate()
	return leaf


func _validate_prayer_effects(effects: Array) -> Dictionary:
	for raw_effect in effects:
		if not (raw_effect is Dictionary):
			return {"ok": false, "message": "奖励定义无效。", "reason": "invalid_effect"}
		var effect: Dictionary = raw_effect
		var effect_type := str(effect.get("type", ""))
		match effect_type:
			"gold":
				continue
			"item":
				if not DataDB.items.has(str(effect.get("target_id", ""))):
					return {
						"ok": false,
						"message": "本次结果包含尚未迁移的物品。",
						"reason": "unresolved_item",
					}
			"equipment":
				if not DataDB.equipment.has(str(effect.get("target_id", ""))):
					return {
						"ok": false,
						"message": "本次结果包含尚未迁移的装备。",
						"reason": "unresolved_equipment",
					}
			"original_item":
				var mapping := DataDB.original_item_target(
					effect.get("original_item_id", "")
				)
				if mapping.is_empty():
					return {
						"ok": false,
						"message": "本次结果包含尚未迁移的原版奖励，未扣除金币。",
						"reason": "unresolved_reward",
					}
			_:
				return {
					"ok": false,
					"message": "奖励类型无效。",
					"reason": "invalid_effect",
				}
	return {"ok": true}


func _apply_prayer_effect(effect: Dictionary, messages: Array[String]) -> void:
	match str(effect.get("type", "")):
		"gold":
			var amount := int(effect.get("amount", 0))
			GameState.gold += amount
			messages.append("金币 %+d。" % amount)
		"item":
			var item_id := str(effect.get("target_id", ""))
			var quantity := maxi(int(effect.get("quantity", 1)), 1)
			GameState.inventory[item_id] = GameState.item_count(item_id) + quantity
			messages.append("%s ×%d。" % [
				str(DataDB.items.get(item_id, {}).get("name", item_id)),
				quantity,
			])
		"equipment":
			var equipment_id := str(effect.get("target_id", ""))
			GameState.equipment_bag[equipment_id] = int(
				GameState.equipment_bag.get(equipment_id, 0)
			) + 1
			messages.append("装备：%s。" % str(
				DataDB.equipment.get(equipment_id, {}).get("name", equipment_id)
			))
		"original_item":
			var mapping := DataDB.original_item_target(
				effect.get("original_item_id", "")
			)
			if mapping.is_empty():
				return
			var target_id := str(mapping.get("target_id", ""))
			if str(mapping.get("kind", "")) == "equipment":
				GameState.equipment_bag[target_id] = int(
					GameState.equipment_bag.get(target_id, 0)
				) + 1
			else:
				GameState.inventory[target_id] = GameState.item_count(target_id) + 1


func _prayer_failure(message: String, reason: String) -> Dictionary:
	_set_feedback(message, false)
	return {
		"ok": false,
		"reason": reason,
		"message": message,
	}


func _set_feedback(message: String, success: bool) -> void:
	_feedback.text = message
	_feedback.add_theme_color_override(
		"font_color",
		UIStyle.LEAF if success else UIStyle.ROSE
	)


func _rest_party() -> void:
	GameState.rest_party()
	GameState.save_game()
	_set_feedback("全队 HP 与 MP 已恢复，旅途已保存。", true)


func _save_game() -> void:
	var saved := GameState.save_game()
	_set_feedback("旅途记录已写入圣坛。" if saved else "保存失败。", saved)


func _teleport(room_id: String) -> void:
	if room_id == GameState.current_room:
		return
	GameState.save_game()
	_set_feedback("圣坛之光照亮了前路。", true)
	teleport_requested.emit(room_id)
