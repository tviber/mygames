extends Control

signal closed
signal slot_loaded
signal new_game_requested(slot: int)
signal active_slot_deleted

const UIStyle = preload("res://scripts/exploration/ui_style.gd")

var in_world := false
var _rows: VBoxContainer
var _status: Label
var _close_button: Button
var _confirm_box: VBoxContainer
var _confirm_label: Label
var _accept: Button
var _pending := Callable()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UIStyle.make_scrim(0.78))
	var layout := MarginContainer.new()
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right", "top", "bottom"]:
		layout.add_theme_constant_override("margin_" + edge, 16)
	add_child(layout)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(18, UIStyle.GLASS_ELEVATED, true))
	layout.add_child(card)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	card.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var heading := UIStyle.make_heading("换档", 26, UIStyle.GOLD_BRIGHT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	_close_button = UIStyle.make_button("返回", Callable(self, "handle_back"), 16)
	header.add_child(_close_button)
	body.add_child(UIStyle.make_body_label("自动存档只写入当前槽。保存到其他槽不会切换。", 15, UIStyle.TEXT_MUTED))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIStyle.apply_scroll_theme(scroll)
	UIStyle.enable_touch_scroll(scroll)
	body.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_rows)
	_status = UIStyle.make_body_label("", 15, UIStyle.TEXT_MUTED)
	body.add_child(_status)
	_confirm_box = VBoxContainer.new()
	_confirm_label = UIStyle.make_body_label("", 16, UIStyle.TEXT)
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_box.add_child(_confirm_label)
	var buttons := HBoxContainer.new()
	_confirm_box.add_child(buttons)
	buttons.add_child(UIStyle.make_button("取消", Callable(self, "_cancel_confirm"), 16))
	_accept = UIStyle.make_button("确认", Callable(self, "_apply_confirm"), 16)
	buttons.add_child(_accept)
	body.add_child(_confirm_box)
	_confirm_box.hide()
	_refresh()
	_close_button.grab_focus()


func handle_back() -> bool:
	if _pending.is_valid():
		_cancel_confirm()
	else:
		closed.emit()
	return true


func _refresh() -> void:
	UIStyle.clear_children(_rows)
	for slot in GameState.SLOT_COUNT:
		var summary := GameState.slot_summary(slot)
		var available := bool(summary.get("exists", false))
		var corrupted := bool(summary.get("corrupted", false))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIStyle.glass_panel_style(12, UIStyle.GLASS_SOFT, true))
		_rows.add_child(card)
		var column := VBoxContainer.new()
		card.add_child(column)
		var current := " · 当前槽" if slot == GameState.current_slot else ""
		column.add_child(UIStyle.make_heading("存档 %d%s" % [slot + 1, current], 19, UIStyle.TEXT))
		var detail := "存档损坏，未找到可用备份" if corrupted else "空槽"
		if available:
			var level := 1
			for hero in summary.get("heroes", []):
				level = maxi(level, int(hero.get("level", 1)))
			var seconds := maxi(0, int(summary.get("play_seconds", 0.0)))
			detail = "%s   Lv.%d   %d G   %02d:%02d:%02d" % [
				str(summary.get("room_name", "")), level, int(summary.get("gold", 0)),
				seconds / 3600, (seconds / 60) % 60, seconds % 60,
			]
			if summary.get("recovered", false):
				detail += "  · 可从备份恢复"
		var description := UIStyle.make_body_label(detail, 16, UIStyle.TEXT_MUTED)
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(description)
		var actions := HFlowContainer.new()
		column.add_child(actions)
		if available:
			actions.add_child(UIStyle.make_button("载入", Callable(self, "_request_load").bind(slot), 16))
		if in_world:
			actions.add_child(UIStyle.make_button("保存到此槽", Callable(self, "_request_save").bind(slot, available or corrupted), 16))
		elif not available and not corrupted:
			actions.add_child(UIStyle.make_button("在此槽开始", Callable(self, "_new_game").bind(slot), 16))
		if available or corrupted:
			actions.add_child(UIStyle.make_button("删除", Callable(self, "_request_delete").bind(slot), 16))


func _request_load(slot: int) -> void:
	if in_world:
		_confirm("载入存档 %d？当前进度若未保存将丢失。" % (slot + 1), "载入", Callable(self, "_load_slot").bind(slot))
	else:
		_load_slot(slot)


func _load_slot(slot: int) -> void:
	if GameState.load_slot(slot):
		slot_loaded.emit()
	else:
		_status.text = "未能读取此存档，当前旅途未改变。"
		_refresh()


func _request_save(slot: int, overwrite: bool) -> void:
	if overwrite:
		_confirm("覆盖存档 %d？" % (slot + 1), "覆盖", Callable(self, "_save_slot").bind(slot))
	else:
		_save_slot(slot)


func _save_slot(slot: int) -> void:
	_status.text = "已保存到存档 %d。" % (slot + 1) if GameState.save_slot(slot) else "保存失败，原存档未被覆盖。"
	_refresh()


func _request_delete(slot: int) -> void:
	var detail := "删除存档 %d 及其备份？" % (slot + 1)
	if in_world and slot == GameState.current_slot:
		detail += " 删除当前槽后将返回标题，不会重新自动保存。"
	_confirm(detail, "删除", Callable(self, "_delete_slot").bind(slot))


func _delete_slot(slot: int) -> void:
	GameState.delete_slot(slot)
	if not bool(GameState.slot_summary(slot).get("corrupted", false)) and not bool(GameState.slot_summary(slot).get("exists", false)):
		if in_world and slot == GameState.current_slot:
			active_slot_deleted.emit()
			return
		_status.text = "已删除存档 %d。" % (slot + 1)
	else:
		_status.text = "未能删除此存档。"
	_refresh()


func _new_game(slot: int) -> void:
	new_game_requested.emit(slot)


func _confirm(message: String, action: String, callback: Callable) -> void:
	_pending = callback
	_confirm_label.text = message
	_accept.text = action
	_rows.hide()
	_confirm_box.show()
	_close_button.grab_focus()


func _cancel_confirm() -> void:
	_pending = Callable()
	_confirm_box.hide()
	_rows.show()
	_close_button.grab_focus()


func _apply_confirm() -> void:
	var callback := _pending
	_cancel_confirm()
	if callback.is_valid():
		callback.call()
