extends Node

# Regression for cutscene staging: actors must walk into / across / out of a
# scene instead of teleporting between stage lines.

var _main: Node
var _failures: Array[String] = []


func _check(ok: bool, label: String) -> void:
	print("STAGE_WALK_CHECK=%s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_failures.append(label)


func _actor_y(actor_id: String) -> float:
	var holder: Node2D = _main._cutscene_actor_holders.get(actor_id)
	if holder == null or not is_instance_valid(holder):
		return -1.0
	return holder.position.y


func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	await get_tree().process_frame
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().create_timer(0.8).timeout

	_main._play_cutscene("intro-gate")
	# Sample every 40ms across the four staging beats of the prologue.
	var samples: Array = []
	for _i in range(85):
		await get_tree().create_timer(0.04).timeout
		samples.append({
			"idx": int(_main.cutscene_index),
			"william": _actor_y("william"),
			"simpe": _actor_y("simpe"),
		})

	for idx in [0, 1]:
		var ys: Dictionary = {}
		for s in samples:
			if int(s["idx"]) == idx and float(s["william"]) >= 0.0:
				ys[str(roundf(float(s["william"])))] = true
		_check(ys.size() >= 3, "intro-gate line %d: William walks in (distinct y=%d)" % [idx, ys.size()])

	var simpe_ys: Dictionary = {}
	for s in samples:
		if int(s["idx"]) == 2 and float(s["simpe"]) >= 0.0:
			simpe_ys[str(roundf(float(s["simpe"])))] = true
	_check(simpe_ys.size() >= 3, "intro-gate line 2: new cast member walks in (distinct y=%d)" % [simpe_ys.size()])

	var simpe_walk_ys: Dictionary = {}
	for s in samples:
		if int(s["idx"]) == 3 and float(s["simpe"]) >= 0.0:
			simpe_walk_ys[str(roundf(float(s["simpe"])))] = true
	_check(simpe_walk_ys.size() >= 3, "intro-gate line 3: Simpe walks to position (distinct y=%d)" % [simpe_walk_ys.size()])

	_main._finish_cutscene()
	if _failures.is_empty():
		print("STAGE_WALK_OK")
	else:
		push_error("STAGE_WALK_FAIL: %d checks failed" % _failures.size())
	get_tree().quit(0 if _failures.is_empty() else 1)
