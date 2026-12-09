class_name Sc3SkillQueuePanel
extends VBoxContainer

## Reusable companion menu section. The host pauses gameplay while this panel
## is open, binds the companion again after a load, and saves on queue_changed.
signal queue_changed

const QUEUE_SCRIPT := preload("res://scripts/faithful/sc3_skill_queue.gd")
const WEAPON_LABELS := ["剑", "斧", "枪", "拳", "钻", "弓"]
var queue: RefCounted = QUEUE_SCRIPT.new()
var companion: RefCounted
var _weapons: OptionButton
var _arts: OptionButton
var _add: Button
var _feedback: Label
var _queue_list: VBoxContainer
var _textures: Dictionary = {}


func _ready() -> void:
	_build()
	refresh()


func bind_companion(value: RefCounted) -> void:
	companion = value
	if is_node_ready():
		refresh()


func _label(text: String, size: int = 16) -> Label:
	var result := Label.new()
	result.text = text
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.add_theme_font_size_override("font_size", size)
	return result


func _button(text: String, action: Callable) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = Vector2(38, 38)
	result.add_theme_font_size_override("font_size", 16)
	result.pressed.connect(action)
	return result


func _build() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_label("技能准备", 21))
	var picker := HBoxContainer.new()
	picker.add_theme_constant_override("separation", 8)
	add_child(picker)
	_weapons = OptionButton.new()
	_weapons.name = "WeaponFilter"
	_weapons.custom_minimum_size = Vector2(70, 38)
	for label: String in WEAPON_LABELS:
		_weapons.add_item(label)
	_weapons.item_selected.connect(func(_index: int) -> void: _refresh_arts())
	picker.add_child(_weapons)
	_arts = OptionButton.new()
	_arts.name = "SourceSkillPicker"
	_arts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_arts.custom_minimum_size.y = 38
	_arts.add_theme_font_size_override("font_size", 15)
	_arts.fit_to_longest_item = false
	picker.add_child(_arts)
	_add = _button("加入准备队列", _add_selected)
	_add.name = "PrepareSkillButton"
	add_child(_add)
	_feedback = _label("", 14)
	_feedback.name = "SkillQueueFeedback"
	add_child(_feedback)
	_queue_list = VBoxContainer.new()
	_queue_list.name = "PreparedSkillList"
	_queue_list.add_theme_constant_override("separation", 8)
	add_child(_queue_list)
	_refresh_arts()


func _texture(record: Dictionary) -> Texture2D:
	var art_id := int(record["id"])
	if not _textures.has(art_id):
		var source_path: String = record.get("name_texture", "")
		var texture := load(source_path) as Texture2D
		if texture == null:
			return null
		var image := texture.get_image()
		image.resize(image.get_width() * 2, 24, Image.INTERPOLATE_NEAREST)
		_textures[art_id] = ImageTexture.create_from_image(image)
	return _textures[art_id]


func _refresh_arts() -> void:
	_arts.clear()
	var kind: String = QUEUE_SCRIPT.WEAPON_KINDS[_weapons.selected]
	for record: Dictionary in queue.arts_for_weapon(kind):
		_arts.add_icon_item(_texture(record), "  耐久 %d" % int(record["dur_cost"]), int(record["id"]))
	_arts.disabled = _arts.item_count == 0
	_add.disabled = _arts.disabled or companion == null
	if companion != null:
		_add.disabled = _add.disabled or not queue.read(companion.progression)["ok"]


func refresh() -> void:
	if not is_node_ready():
		return
	for child: Node in _queue_list.get_children():
		_queue_list.remove_child(child)
		child.queue_free()
	if companion == null or not companion.get("progression") is Dictionary:
		_feedback.text = "进入游戏后可准备技能。"
		_add.disabled = true
		return
	var state: Dictionary = queue.read(companion.progression)
	_add.disabled = not state["ok"] or _arts.item_count == 0
	if not state["ok"]:
		_feedback.text = state["error"]
		return
	var entries: Array = state["entries"]
	_feedback.text = "已准备 %d / %d · 按顺序发动" % [entries.size(), QUEUE_SCRIPT.MAX_ENTRIES]
	if entries.is_empty():
		_queue_list.add_child(_label("尚未准备技能。", 15))
		return
	for index: int in entries.size():
		var entry: Dictionary = entries[index]
		var record: Dictionary = queue.art(int(entry["art_id"]))
		var section := VBoxContainer.new()
		section.add_theme_constant_override("separation", 2)
		_queue_list.add_child(section)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		section.add_child(row)
		var order := _label(str(index + 1), 16)
		order.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		order.custom_minimum_size.x = 20
		row.add_child(order)
		var name_image := TextureRect.new()
		name_image.texture = _texture(record)
		name_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		name_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		name_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		name_image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_image.custom_minimum_size = Vector2(90, 28)
		row.add_child(name_image)
		var up := _button("↑", func() -> void: _move(index, index - 1))
		up.tooltip_text = "上移准备顺序"
		up.disabled = index == 0
		row.add_child(up)
		var down := _button("↓", func() -> void: _move(index, index + 1))
		down.tooltip_text = "下移准备顺序"
		down.disabled = index == entries.size() - 1
		row.add_child(down)
		row.add_child(_button("移除", func() -> void: _remove(index)))
		var weapon_index: int = QUEUE_SCRIPT.WEAPON_KINDS.find(entry["weapon_kind"])
		section.add_child(_label("%s · 耐久消耗 %d" % [WEAPON_LABELS[weapon_index], int(record["dur_cost"])], 14))


func _show_result(result: Dictionary) -> void:
	if result["ok"]:
		refresh()
		queue_changed.emit()
	else:
		_feedback.text = result["error"]


func _add_selected() -> void:
	if companion == null or _arts.selected < 0:
		return
	_show_result(queue.add(companion.progression, _arts.get_selected_id(), QUEUE_SCRIPT.WEAPON_KINDS[_weapons.selected]))


func _remove(index: int) -> void:
	if companion != null:
		_show_result(queue.remove(companion.progression, index))


func _move(index: int, destination: int) -> void:
	if companion != null:
		_show_result(queue.move(companion.progression, index, destination))
