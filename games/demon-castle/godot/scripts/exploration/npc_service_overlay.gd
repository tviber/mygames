extends Control

signal closed
signal service_committed(result: Dictionary)

const UIStyle = preload("res://scripts/exploration/ui_style.gd")
const UILayout = preload("res://scripts/core/ui_layout.gd")

var _npc: Dictionary
var _feedback: Label


func show_npc(npc: Dictionary) -> void:
	_npc = npc
	var design := UILayout.design_size(self)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	add_child(UIStyle.make_scrim(0.62))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(minf(630.0, design.x - 30.0), minf(520.0, design.y - 35.0))
	panel.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(18, UIStyle.GLASS_ELEVATED, true))
	center.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	panel.add_child(stack)
	stack.add_child(UIStyle.make_heading(str(npc.get("label", "小精灵")), 28, UIStyle.TEXT))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	stack.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(body)
	var intro := UIStyle.make_body_label(_intro_text(npc), 18, UIStyle.TEXT)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(intro)
	_feedback = UIStyle.make_body_label("", 16, UIStyle.SAGE)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_feedback)
	var options: Array = npc.get("options", [])
	var first_button: Button
	for i in range(options.size()):
		var button := _button(str(options[i].get("label", "确认")))
		body.add_child(button)
		button.pressed.connect(_select.bind(i))
		if first_button == null:
			first_button = button
	var close_button := _button("返回")
	close_button.pressed.connect(_close)
	stack.add_child(close_button)
	if first_button != null:
		first_button.grab_focus()
	else:
		close_button.grab_focus()


func _intro_text(npc: Dictionary) -> String:
	var initial: Array[String] = []
	for cmd in npc.get("commands", []):
		if not _intro_guards_match(cmd.get("guards", [])):
			continue
		var op := str(cmd.get("op", ""))
		if op == "halt":
			break
		if op != "say":
			continue
		var args: Array = cmd.get("args", [])
		if args.size() >= 3 and not str(args[2]).is_valid_int():
			initial.append(str(args[2]))
	if initial.is_empty() and str(npc.get("service", "")) == "dialogue":
		for line in npc.get("lines", []):
			initial.append(str(line))
	return "\n".join(initial) if not initial.is_empty() else "请选择。"


func _intro_guards_match(raw_guards: Array) -> bool:
	for raw_guard in raw_guards:
		for raw_term in str(raw_guard).split("&", false):
			var term := str(raw_term)
			if term.contains("=") or term.begins_with("item[") or term.begins_with("money<"):
				return false
			var negated := term.begins_with("!")
			if negated:
				term = term.substr(1)
			if not term.begins_with("event[") or not term.ends_with("]"):
				return false
			var event_id := int(term.trim_prefix("event[").trim_suffix("]"))
			var active := bool(GameState.flags.get("original-event-%d" % event_id, false))
			if active == negated:
				return false
	return true


func _button(label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(0, 44)
	button.add_theme_font_size_override("font_size", 18)
	return button


func _select(index: int) -> void:
	var director := get_node_or_null("/root/MissionDirector")
	if director == null:
		return
	var result: Dictionary = director.call("commit_npc", str(_npc.get("id", "")), index)
	var message := str(result.get("message", ""))
	_feedback.text = message if not message.is_empty() else ("已完成。" if bool(result.get("ok", false)) else "条件不符。")
	_feedback.add_theme_color_override("font_color", UIStyle.SAGE if bool(result.get("ok", false)) else UIStyle.BLOOD_SOFT)
	if bool(result.get("ok", false)):
		AudioManager.play_sfx("confirm")
		service_committed.emit(result)
		if result.has("destination_room"):
			_close()


func _close() -> void:
	hide()
	closed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
