extends SceneTree

const SESSION := preload("res://scripts/faithful/rom_session.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var session: Control = SESSION.new()
	root.add_child(session)
	await process_frame
	await process_frame
	session.set_paused(true)
	await process_frame
	await process_frame
	_capture("res://../analysis/playtest_ui/iterated-1280-menu.png")
	root.size = Vector2i(800, 600)
	session.call("_layout")
	await process_frame
	await process_frame
	_capture("res://../analysis/playtest_ui/iterated-800-menu.png")
	session.queue_free()
	await process_frame
	quit(0)


func _capture(path: String) -> void:
	var image := root.get_texture().get_image()
	var absolute := ProjectSettings.globalize_path(path)
	var error := image.save_png(absolute)
	print("MENU_CAPTURE %s result=%d" % [absolute, error])
