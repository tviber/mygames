extends SceneTree

const GATE := preload("res://scripts/faithful/sc2_gameplay_gate.gd")
var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)


func _initialize() -> void:
	var free := PackedByteArray()
	free.resize(GATE.GROUPS_SIZE)
	free[0] = 1
	free[GATE.FIRST_TASK] = 8
	free.encode_u16(GATE.FIRST_TASK + 2, 1)
	var accepted: Dictionary = GATE.inspect_groups(free)
	check(accepted["ok"], "Accept observed free-field task")
	check(accepted["guards"][0]["before"] == free and accepted["guards"][0]["after"] == free, "Return immutable full-group CAS guard")
	for pair in [[0, 0], [0, 3], [GATE.GROUP_SIZE, 1], [GATE.FIRST_TASK, 3], [GATE.FIRST_TASK, 5], [GATE.FIRST_TASK + 2, 2]]:
		var changed := free.duplicate()
		changed[pair[0]] = pair[1]
		check(not GATE.inspect_groups(changed)["ok"], "Reject unobserved/battle/dialogue task state")
	check(not GATE.inspect_groups(PackedByteArray())["ok"], "Reject unavailable memory")
	check(not GATE.inspect(null, true)["ok"] and not GATE.inspect(null, false)["ok"], "Reject missing or running core")
	if failures.is_empty():
		print("SC2_GAMEPLAY_GATE_PASS positive_allowlist=true fail_closed=true cas_guards=true")
		quit(0)
	else:
		quit(1)
