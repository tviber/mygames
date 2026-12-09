extends Node

var weapon_classes: Dictionary = {}
var recipes: Array = []
var recipes_by_id: Dictionary = {}
var materials: Dictionary = {}
var consumables: Dictionary = {}
var accessories: Dictionary = {}
var affixes: Dictionary = {}
var enhance_curve: Array = []
var dismantle_rules: Dictionary = {}
var secret_arts: Dictionary = {}
var guardians: Array = []
var guardians_by_id: Dictionary = {}
var enemies: Dictionary = {}
var tile_size: int = 32
var rooms: Dictionary = {}
var cutscenes: Dictionary = {}


func _ready() -> void:
	load_all()


func load_all() -> void:
	var w_data := _read_json("res://data/weapons.json")
	weapon_classes = w_data.get("weapon_classes", {})
	recipes = w_data.get("recipes", [])
	recipes_by_id.clear()
	for r in recipes:
		recipes_by_id[r["id"]] = r

	var f_data := _read_json("res://data/forge_system.json")
	materials = f_data.get("materials", {})
	consumables = f_data.get("consumables", {})
	accessories = f_data.get("accessories", {})
	affixes = f_data.get("affixes", {})
	enhance_curve = f_data.get("enhance_curve", [])
	dismantle_rules = f_data.get("dismantle_rules", {})
	secret_arts = f_data.get("secret_arts", {})

	var g_data := _read_json("res://data/guardians.json")
	guardians = g_data.get("guardians", [])
	guardians_by_id.clear()
	for g in guardians:
		guardians_by_id[g["id"]] = g

	var e_data := _read_json("res://data/enemies.json")
	enemies = e_data.get("enemies", {})

	var r_data := _read_json("res://data/rooms.json")
	tile_size = int(r_data.get("tile_size", 48))
	rooms = r_data.get("rooms", {})

	var s_data := _read_json("res://data/story.json")
	cutscenes = s_data.get("cutscenes", {})


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("DataDB missing file: %s" % path)
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("DataDB failed to parse JSON: %s" % path)
		return {}
	return parsed
