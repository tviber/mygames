extends Node

# Headless smoke test for the visible-monster (明雷) contact rectangle.
# Uses a minimal fake host instead of the full exploration scene so contact
# geometry can be checked deterministically from every direction.

const ROAM_CONTROLLER := preload("res://scripts/exploration/roam_controller.gd")
const TILE_SIZE := 64.0
const ROAM_ID := 7

var _failures: Array[String] = []


class FakeHost extends RefCounted:
	var tile_size: int = 64
	var player_tile: Vector2i = Vector2i(3, 3)
	var _player: Node2D
	var _roam_monsters: Array[Dictionary] = []
	var _roam_grace_timer: float = 0.0
	var _paused: bool = false
	var _transitioning: bool = false
	var _overlay_open: bool = false
	var _encounter_locked: bool = false
	var _hud = null
	var _clock: float = 0.0
	var triggered: Array[int] = []

	func _trigger_room_encounter(roam_id: int) -> void:
		triggered.append(roam_id)


func _ready() -> void:
	var host := FakeHost.new()
	host._player = Node2D.new()
	host._player.position = Vector2(TILE_SIZE * 3.0, TILE_SIZE * 3.0)
	var holder := Node2D.new()
	host._roam_monsters.append({
		"id": ROAM_ID,
		"node": holder,
		"sprite": null,
		"tile": Vector2i(3, 3),
		"home": Vector2i(3, 3),
		"moving": true,
		"cooldown": 99.0,
		"phase": 0.0,
		"encounter": "",
	})
	var controller = ROAM_CONTROLLER.new(host)

	# Stepping onto the roamer's own tile must engage, through both the
	# landing-time check and the per-frame update.
	holder.position = host._player.position
	_check(_fires_sync(controller, host), "same tile: landing contact must fire")
	_check(_fires_on_update(controller, host), "same tile: per-frame contact must fire")

	# The surrounding 3x3 ring must stay quiet: battles used to start with a
	# whole tile of space still visible between the player and the roamer.
	for entry in [
		["up", Vector2(0.0, -64.0)],
		["down", Vector2(0.0, 64.0)],
		["left", Vector2(-64.0, 0.0)],
		["right", Vector2(64.0, 0.0)],
		["up-left", Vector2(-64.0, -64.0)],
		["down-right", Vector2(64.0, 64.0)],
		["two-up", Vector2(0.0, -128.0)],
	]:
		holder.position = host._player.position + entry[1]
		_check(
			not _fires_sync(controller, host),
			str(entry[0]) + ": adjacent ring must not fire"
		)
		_check(
			not _fires_on_update(controller, host),
			str(entry[0]) + ": adjacent ring must not fire on update"
		)

	# Existing guards must still block contact even on the same tile.
	holder.position = host._player.position
	_reset(host)
	host._roam_grace_timer = 1.0
	_check(
		not controller._check_player_contact() and host.triggered.is_empty(),
		"grace timer must still block landing contact"
	)
	_check(
		not _fires_on_update(controller, host, 1.0),
		"grace timer must still block per-frame contact"
	)

	holder.free()
	host._player.free()

	if _failures.is_empty():
		print("ROAM_CONTACT_OK")
		get_tree().quit(0)
	else:
		for failure in _failures:
			push_error("ROAM_CONTACT_FAIL: " + failure)
		get_tree().quit(1)


func _reset(host: FakeHost) -> void:
	host._roam_grace_timer = 0.0
	host._paused = false
	host._transitioning = false
	host._overlay_open = false
	host._encounter_locked = false
	host.triggered.clear()


func _fires_sync(controller, host: FakeHost) -> bool:
	_reset(host)
	var fired: bool = controller._check_player_contact()
	return fired and host.triggered.size() == 1 and host.triggered[0] == ROAM_ID


func _fires_on_update(controller, host: FakeHost, grace: float = 0.0) -> bool:
	_reset(host)
	host._roam_grace_timer = grace
	controller._update_roam_monsters(0.016)
	return host.triggered.size() == 1 and host.triggered[0] == ROAM_ID


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)
	else:
		print("ROAM_CONTACT_CHECK=" + description)
