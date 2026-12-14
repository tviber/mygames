extends Control

# Paid fairy service from the original game: 保存 | 回复 | 传送 | 取消.
# The original lets you pay a fairy to teleport back to the memory hut; the
# hut is the canonical destination (scene 8/104/106 all resolve to orig-50).

signal closed
signal rested
signal teleport_requested(room_id: String)

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")

const HUT_ROOM_ID := "orig-50"

var _cost := 0
var _label := ""
var _target_room_id := HUT_ROOM_ID
var _feedback: Label
var _gold_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_interface()


func open_service(cost: int, label: String, target_room_id: String = HUT_ROOM_ID) -> void:
	_cost = maxi(0, cost)
	_label = label
	_target_room_id = target_room_id
	visible = true
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	_set_feedback(_label + "会为你恢复全队并保存，也可以送你回到忆之小屋。", true)
	move_to_front()


func close_service() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _build_interface() -> void:
	var design := UILayout.design_size(self)
	add_child(UIStyle.make_scrim(0.62))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(
		minf(600.0, design.x - 32.0),
		minf(400.0, design.y - 32.0)
	)
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(
		18, UIStyle.GLASS_ELEVATED, true
	))
	center.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)

	var header := HBoxContainer.new()
	content.add_child(header)
	header.add_child(UIStyle.make_icon("moon", 24, UIStyle.GOLD))
	var title := UIStyle.make_heading("小精灵的服务", 30, UIStyle.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_gold_label = UIStyle.make_label("", 17, UIStyle.GOLD)
	header.add_child(_gold_label)
	content.add_child(HSeparator.new())

	_feedback = UIStyle.make_body_label("", 18, UIStyle.TEXT_MUTED)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.custom_minimum_size = Vector2(0, 52)
	content.add_child(_feedback)

	var rest_button := _make_button("恢复全队并存档")
	UIStyle.apply_button_icon(rest_button, "moon", 18)
	rest_button.pressed.connect(_rest_party)
	content.add_child(rest_button)

	var teleport_button := _make_button("传送回小屋")
	UIStyle.apply_button_icon(teleport_button, "save", 18)
	teleport_button.pressed.connect(_teleport_to_hut)
	content.add_child(teleport_button)

	var cancel_button := _make_button("取消")
	cancel_button.pressed.connect(close_service)
	content.add_child(cancel_button)


func _make_button(text_value: String) -> Button:
	var button := Button.new()
	button.text = text_value
	button.custom_minimum_size = Vector2(0, 46)
	button.add_theme_font_size_override("font_size", 19)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return button


func _pay() -> bool:
	if GameState.gold < _cost:
		_set_feedback("金币不足，需要 %d G。" % _cost, false)
		return false
	GameState.gold -= _cost
	_gold_label.text = "%d G" % maxi(GameState.gold, 0)
	GameState.state_changed.emit()
	return true


func _rest_party() -> void:
	if not _pay():
		return
	GameState.rest_party()
	GameState.save_game()
	AudioManager.play_sfx("confirm")
	_set_feedback("全队 HP/MP 已恢复，游戏已保存。", true)
	rested.emit()
	close_service()


func _teleport_to_hut() -> void:
	if DataDB.room(_target_room_id).is_empty():
		_set_feedback("小屋的召唤暂时无法回应。", false)
		return
	if not _pay():
		return
	GameState.save_game()
	AudioManager.play_sfx("confirm")
	_set_feedback("小精灵的魔法把你送回了忆之小屋。", true)
	teleport_requested.emit(_target_room_id)
	close_service()


func _set_feedback(message: String, success: bool) -> void:
	_feedback.text = message
	_feedback.add_theme_color_override(
		"font_color",
		UIStyle.SAGE if success else UIStyle.BLOOD_SOFT
	)
