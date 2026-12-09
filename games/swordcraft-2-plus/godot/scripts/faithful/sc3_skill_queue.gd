class_name Sc3SkillQueue
extends RefCounted

## Preparation only: no core access, native writes, learned-skill grants, cost
## deductions or execution. Only PROGRESSION_KEY is owned by this module.
## Invalid state is preserved and rejected; the host owns persistence timing.

const PROGRESSION_KEY := "sc3_skill_queue_v1"
const SCHEMA_VERSION := 1
const MAX_ENTRIES := 8
const CATALOGUE_PATH := "res://data/sc3_skill_catalogue.json"
const WEAPON_KINDS := ["sword", "axe", "spear", "knuckle", "drill", "bow"]
var _catalogue: Dictionary = {}
var _catalogue_error := ""


func _init(source: Dictionary = {}) -> void:
	if source.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOGUE_PATH))
		if parsed is Dictionary:
			source = parsed
	if source.get("schema_version") != 1 or not source.get("arts") is Array:
		_catalogue_error = "技能资料版本无效"
		return
	for value: Variant in source["arts"]:
		if not value is Dictionary or not _whole_number(value.get("id")):
			_catalogue_error = "技能资料损坏"
			_catalogue.clear()
			return
		var art_id := int(value["id"])
		if art_id < 0 or art_id >= 44 or _catalogue.has(art_id) or value.get("source_player_usable") != true:
			_catalogue_error = "技能资料包含无效玩家技能"
			_catalogue.clear()
			return
		if not value.get("weapons") is Array or value["weapons"].is_empty() or not _whole_number(value.get("dur_cost")):
			_catalogue_error = "技能武器或耐久资料损坏"
			_catalogue.clear()
			return
		for kind: Variant in value["weapons"]:
			if kind not in WEAPON_KINDS:
				_catalogue_error = "技能武器类别无效"
				_catalogue.clear()
				return
		_catalogue[art_id] = value.duplicate(true)


static func _whole_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floor(value))


func catalogue_error() -> String:
	return _catalogue_error


func art(art_id: int) -> Dictionary:
	return _catalogue.get(art_id, {}).duplicate(true)


func arts_for_weapon(kind: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for art_id: int in _catalogue:
		var record: Dictionary = _catalogue[art_id]
		if kind in record["weapons"]:
			result.append(record.duplicate(true))
	return result


func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "entries": []}


func read(progression: Dictionary) -> Dictionary:
	if not _catalogue_error.is_empty():
		return _failure(_catalogue_error)
	if not progression.has(PROGRESSION_KEY):
		return {"ok": true, "error": "", "entries": []}
	var saved: Variant = progression[PROGRESSION_KEY]
	if not saved is Dictionary or not _whole_number(saved.get("schema")) or int(saved["schema"]) != SCHEMA_VERSION:
		return _failure("技能准备队列版本不支持，已保留原数据")
	var entries: Variant = saved.get("entries")
	if not entries is Array or entries.size() > MAX_ENTRIES:
		return _failure("技能准备队列长度无效，已保留原数据")
	var checked: Array[Dictionary] = []
	var seen: Dictionary = {}
	for value: Variant in entries:
		if not value is Dictionary or not _whole_number(value.get("art_id")) or not value.get("weapon_kind") is String:
			return _failure("技能准备记录损坏，已保留原数据")
		var art_id := int(value["art_id"])
		var kind: String = value["weapon_kind"]
		if not _catalogue.has(art_id) or kind not in _catalogue[art_id]["weapons"]:
			return _failure("技能或适用武器无效，已保留原数据")
		var identity := "%d:%s" % [art_id, kind]
		if seen.has(identity):
			return _failure("技能准备记录重复，已保留原数据")
		seen[identity] = true
		checked.append({"art_id": art_id, "weapon_kind": kind})
	return {"ok": true, "error": "", "entries": checked}


func _commit(progression: Dictionary, entries: Array) -> Dictionary:
	var candidate := {PROGRESSION_KEY: {"schema": SCHEMA_VERSION, "entries": entries.duplicate(true)}}
	var verified := read(candidate)
	if not verified["ok"]:
		return verified
	progression[PROGRESSION_KEY] = candidate[PROGRESSION_KEY]
	return verified


func add(progression: Dictionary, art_id: int, weapon_kind: String) -> Dictionary:
	var current := read(progression)
	if not current["ok"]:
		return current
	if not _catalogue.has(art_id):
		return _failure("未知的玩家技能")
	if weapon_kind not in _catalogue[art_id]["weapons"]:
		return _failure("这项技能不适用于所选武器")
	var entries: Array = current["entries"]
	var entry := {"art_id": art_id, "weapon_kind": weapon_kind}
	if entry in entries:
		return _failure("这项技能已在该武器的准备队列中")
	if entries.size() >= MAX_ENTRIES:
		return _failure("准备队列最多保存%d项" % MAX_ENTRIES)
	entries.append(entry)
	return _commit(progression, entries)


func remove(progression: Dictionary, index: int) -> Dictionary:
	var current := read(progression)
	if not current["ok"]:
		return current
	var entries: Array = current["entries"]
	if index < 0 or index >= entries.size():
		return _failure("准备队列位置无效")
	entries.remove_at(index)
	return _commit(progression, entries)


func move(progression: Dictionary, index: int, destination: int) -> Dictionary:
	var current := read(progression)
	if not current["ok"]:
		return current
	var entries: Array = current["entries"]
	if index < 0 or destination < 0 or index >= entries.size() or destination >= entries.size():
		return _failure("准备队列位置无效")
	var entry: Dictionary = entries[index]
	entries.remove_at(index)
	entries.insert(destination, entry)
	return _commit(progression, entries)


func clear(progression: Dictionary) -> Dictionary:
	var current := read(progression)
	if not current["ok"]:
		return current
	return _commit(progression, [])
