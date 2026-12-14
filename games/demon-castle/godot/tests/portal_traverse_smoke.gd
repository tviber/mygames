extends Node

# End-to-end door traversal test for the clock tower / furnace seat fix.
# Boots the real game, drops the player at the two doorways that used to
# misbehave, and checks the actual landing room and tile.

var _failures: Array[String] = []


func _ready() -> void:
	GameState.new_game()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main._begin_new_game()
	await get_tree().process_frame
	for _index in range(4):
		main._next_intro_slide()
	await get_tree().create_timer(0.8).timeout
	var world: Node = main.world
	if world == null:
		_failures.append("exploration world did not start")
		_finish()
		return

	# Enter the furnace seat from the bell tower's upper-left archway.
	await _place(main, world, "clock-bell", Vector2i(4, 7), "up")
	world._try_step("up")
	await get_tree().create_timer(0.4).timeout
	await _settle(main, world)
	_check(world.current_room_id == "clock-sanctum", "bell tower archway did not enter the furnace seat")
	_check(world.player_tile == Vector2i(12, 15), "furnace seat arrival should be the landing tile (12,15)")

	# Walking back down must return to the bell tower, not the molten bridge.
	await _place(main, world, "clock-sanctum", Vector2i(12, 15), "down")
	world._try_step("down")
	await get_tree().create_timer(0.4).timeout
	await _settle(main, world)
	_check(world.current_room_id == "clock-bell", "leaving the furnace seat downward should return to the bell tower")
	_check(world.player_tile == Vector2i(4, 7), "bell tower arrival should be in front of the archway door (4,7)")

	# The upper archway must lead to the library atrium.
	await _place(main, world, "clock-sanctum", Vector2i(7, 6), "up")
	world._try_step("up")
	await get_tree().create_timer(0.4).timeout
	await _settle(main, world)
	_check(world.current_room_id == "library-atrium", "furnace seat upper archway should lead to the library atrium")

	# And the library atrium door must lead back into the furnace seat.
	await _place(main, world, "library-atrium", Vector2i(13, 19), "right")
	world._try_step("right")
	await get_tree().create_timer(0.4).timeout
	await _settle(main, world)
	_check(world.current_room_id == "clock-sanctum", "library atrium door should return to the furnace seat")
	_check(world.player_tile == Vector2i(7, 6), "furnace seat arrival from the library should be (7,6)")

	# Gate hall must be able to return from the gear room.
	await _place(main, world, "clock-gears", Vector2i(7, 39), "down")
	world._try_step("down")
	await get_tree().create_timer(0.4).timeout
	await _settle(main, world)
	_check(world.current_room_id == "gate-hall", "gear room south door should return to gate hall")

	# gate-bailey's north archway is four tiles wide: every column must switch
	# rooms, not only the middle one that used to hold the single trigger.
	for arch_x in [9, 10, 11, 12]:
		await _place(main, world, "gate-bailey", Vector2i(arch_x, 10), "up")
		world._try_step("up")
		await get_tree().create_timer(0.4).timeout
		await _settle(main, world)
		_check(
			world.current_room_id == "gate-hall",
			"gate-bailey archway column %d did not enter gate hall" % arch_x
		)

	_finish()


func _place(main: Node, world: Node, room_id: String, tile: Vector2i, direction: String) -> void:
	world._activate_room(room_id, tile, direction, false, false, false)
	await get_tree().process_frame
	await _settle(main, world)


func _settle(main: Node, world: Node) -> void:
	var waited := 0.0
	while (world._paused or not world._can_accept_world_input()) and waited < 2.0:
		if world._paused and not main.cutscene_lines.is_empty():
			main._finish_cutscene()
		# The repair branch shows the foyer's first-entry mission message.
		# Acknowledge that expected prompt; this legacy test checks door geometry.
		elif world.current_room_id == "gate-hall" and world._hud.is_message_open():
			world._hud.close_message()
		await get_tree().create_timer(0.05).timeout
		waited += 0.05


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)


func _finish() -> void:
	if _failures.is_empty():
		print("PORTAL_TRAVERSE_OK")
		get_tree().quit(0)
	else:
		for failure in _failures:
			push_error("PORTAL_TRAVERSE_FAIL: " + failure)
		get_tree().quit(1)
