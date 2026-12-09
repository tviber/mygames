extends SceneTree

const QUEUE_SCRIPT := preload("res://scripts/faithful/sc3_skill_queue.gd")
const COMPANION_SCRIPT := preload("res://scripts/faithful/sc3_companion_state.gd")
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(value: bool, text: String) -> void:
	if not value:
		failures.append(text)
		push_error("SC3_SKILL_QUEUE_FAIL: " + text)


func _run() -> void:
	var queue: RefCounted = QUEUE_SCRIPT.new()
	var companion: RefCounted = COMPANION_SCRIPT.new()
	companion.progression["2"] = {"level": 4, "xp": 0}
	companion.materials = {"100": 4}
	companion.learned_skills = {"15": true}
	_check(queue.catalogue_error().is_empty(), "Catalogue is valid")
	_check(queue.art(43).get("dur_cost") == 20, "HP conversion retains original DUR20")
	_check(queue.art(44).is_empty(), "Enemy/guardian records are excluded")
	_check(queue.read(companion.progression)["entries"].is_empty(), "Uninitialized queue is empty")
	_check(queue.add(companion.progression, 42, "sword")["ok"], "Prepare unique DUR transfer")
	_check(queue.add(companion.progression, 43, "sword")["ok"], "Prepare unique HP conversion")
	_check(queue.add(companion.progression, 21, "sword")["ok"], "Prepare sword-only art")
	var snapshot: Dictionary = companion.to_dict()
	for invalid in [[999, "sword"], [44, "sword"], [21, "axe"], [42, "wand"], [42, "sword"]]:
		_check(not queue.add(companion.progression, invalid[0], invalid[1])["ok"], "Reject invalid/duplicate preparation %s" % str(invalid))
		_check(companion.to_dict() == snapshot, "Rejected preparation leaves all companion data unchanged")
	_check(queue.move(companion.progression, 2, 0)["ok"], "Move prepared art")
	_check(queue.read(companion.progression)["entries"][0]["art_id"] == 21, "Move preserves intended order")
	_check(queue.remove(companion.progression, 1)["ok"], "Remove preparation")
	for art_id in [0, 1, 2, 3, 4, 5]:
		_check(queue.add(companion.progression, art_id, "sword")["ok"], "Fill bounded queue")
	_check(not queue.add(companion.progression, 6, "sword")["ok"], "Queue capacity enforced")
	var restored: RefCounted = COMPANION_SCRIPT.new()
	_check(restored.from_dict(JSON.parse_string(JSON.stringify(companion.to_dict()))), "Companion JSON round trip")
	_check(queue.read(restored.progression) == queue.read(companion.progression), "Queue order survives full companion save round trip")
	_check(restored.materials == {"100": 4} and restored.learned_skills == {"15": true}, "Preparation neither charges materials nor grants learning")
	var old_class: Dictionary = restored.progression.get("2", {})
	_check(int(old_class.get("level", -1)) == 4 and int(old_class.get("xp", -1)) == 0, "Unrelated progression is preserved")
	var corruptions := [
		{"schema": 2, "entries": []},
		{"schema": "1", "entries": []},
		{"schema": 1, "entries": [{"art_id": 1.5, "weapon_kind": "sword"}]},
		{"schema": 1, "entries": [{"art_id": "1", "weapon_kind": "sword"}]},
		{"schema": 1, "entries": [{"art_id": 21, "weapon_kind": "axe"}]},
		{"schema": 1, "entries": [{"art_id": 42, "weapon_kind": "sword"}, {"art_id": 42, "weapon_kind": "sword"}]},
		{"schema": 1, "entries": "invalid"},
	]
	for value: Dictionary in corruptions:
		var invalid := {QUEUE_SCRIPT.PROGRESSION_KEY: value.duplicate(true), "2": {"level": 4, "xp": 0}}
		var original := invalid.duplicate(true)
		_check(not queue.read(invalid)["ok"], "Damaged schema/entry is rejected")
		_check(not queue.clear(invalid)["ok"] and not queue.add(invalid, 42, "sword")["ok"], "Damaged data cannot be silently replaced")
		_check(invalid == original, "Damaged data remains available for recovery")
	if failures.is_empty():
		print("SC3_SKILL_QUEUE_PASS catalogue=44 bounded=true weapon_masks=true roundtrip=true no_native_access=true production_ui=false")
		quit(0)
	else:
		print("SC3_SKILL_QUEUE_FAIL count=%d" % failures.size())
		quit(1)
