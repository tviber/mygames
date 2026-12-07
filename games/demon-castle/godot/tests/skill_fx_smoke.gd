extends Node

const BattleFxScript := preload("res://scripts/battle/battle_fx.gd")
const KINDS := ["slash", "dark", "ice", "star", "holy", "axe", "thrust"]


func _ready() -> void:
	var host := Control.new()
	host.size = Vector2(1280, 720)
	add_child(host)
	var stage := Control.new()
	stage.size = host.size
	host.add_child(stage)
	var fx_layer := Control.new()
	fx_layer.size = host.size
	host.add_child(fx_layer)
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0)
	flash.size = host.size
	host.add_child(flash)
	var target := Control.new()
	target.position = Vector2(620, 300)
	target.size = Vector2(180, 180)
	host.add_child(target)

	var fx = BattleFxScript.new()
	fx.bind(host, stage, fx_layer, flash)
	for kind in KINDS:
		fx.spawn_skill_effect(kind, target, Color.WHITE, 1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var sprites: Array[Sprite2D] = []
	for child in fx_layer.get_children():
		if child is Sprite2D:
			sprites.append(child)
	print("SKILL_FX_COUNT=%d" % sprites.size())
	if sprites.size() < KINDS.size():
		push_error("Not all skill effects spawned")
		get_tree().quit(1)
		return
	for sprite in sprites:
		if sprite.texture == null:
			push_error("Skill effect texture failed to load")
			get_tree().quit(1)
			return
		print("SKILL_FX_TEXTURE=%s" % sprite.texture.resource_path)
	await get_tree().create_timer(0.9).timeout
	var remaining := 0
	for child in fx_layer.get_children():
		if child is Sprite2D:
			remaining += 1
	print("SKILL_FX_REMAINING=%d" % remaining)
	if remaining != 0:
		push_error("Skill effect nodes did not clean up")
		get_tree().quit(1)
		return
	print("SKILL_FX_OK")
	get_tree().quit(0)
