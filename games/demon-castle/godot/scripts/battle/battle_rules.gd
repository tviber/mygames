extends RefCounted

const STATUS_NAMES := {
	"burn": "灼烧",
	"weaken": "虚弱",
	"might": "战意",
	"focus": "魔力",
	"shield": "护盾",
	"haste": "加速",
	"chill": "霜缓",
	"sunder": "破防",
}

const ELEMENT_NAMES := {
	"physical": "物理",
	"ice": "冰霜",
	"fire": "火焰",
	"holy": "神圣",
	"dark": "暗影",
	"arcane": "奥术",
}


static func status_value(unit: Dictionary, status_id: String) -> int:
	var statuses: Dictionary = unit.get("statuses", {})
	return int(statuses.get(status_id, 0))


static func status_text(unit: Dictionary) -> String:
	var parts: Array[String] = []
	var statuses: Dictionary = unit.get("statuses", {})
	for status_id_variant in statuses.keys():
		var status_id := str(status_id_variant)
		var turns := int(statuses[status_id])
		if turns > 0:
			parts.append("%s%d" % [str(STATUS_NAMES.get(status_id, status_id)), turns])
	if bool(unit.get("guarding", false)):
		parts.append("防御")
	return " · ".join(parts)


static func effective_atk(unit: Dictionary) -> float:
	var value := float(unit.get("atk", 0))
	# 魂 raises physical attack only (original effect [6,2,30,3]).
	if status_value(unit, "might") > 0:
		value *= 1.30
	if status_value(unit, "weaken") > 0:
		value *= 0.76
	return value


static func effective_mag(unit: Dictionary) -> float:
	var value := float(unit.get("mag", 0))
	# 狂暴 / 热血 raise magic only (original effect [7,2,30,3]).
	if status_value(unit, "focus") > 0:
		value *= 1.30
	if status_value(unit, "weaken") > 0:
		value *= 0.76
	return value


static func effective_def(unit: Dictionary) -> float:
	var value := float(unit.get("def", 0))
	if status_value(unit, "shield") > 0:
		value *= 1.45
	if status_value(unit, "sunder") > 0:
		value *= 0.85
	if bool(unit.get("guarding", false)):
		value *= 1.55
	return value


static func effective_mdef(unit: Dictionary) -> float:
	var value := float(unit.get("mdef", unit.get("def", 0)))
	if status_value(unit, "shield") > 0:
		value *= 1.45
	if status_value(unit, "sunder") > 0:
		value *= 0.85
	if bool(unit.get("guarding", false)):
		value *= 1.55
	return value


static func effective_spd(unit: Dictionary) -> float:
	var value := float(unit.get("spd", 0))
	if status_value(unit, "haste") > 0:
		value *= 1.28
	if status_value(unit, "chill") > 0:
		value *= 0.72
	return value


static func calculate_damage(attacker: Dictionary, defender: Dictionary, power: float, magic: bool) -> Dictionary:
	var dodge_chance := clampf(float(defender.get("dodge_bonus", 0)) / 100.0, 0.0, 0.7)
	if dodge_chance > 0.0 and randf() < dodge_chance:
		return {"amount": 0, "critical": false, "missed": true}
	var offense := effective_mag(attacker) if magic else effective_atk(attacker)
	var defense := effective_mdef(defender) if magic else effective_def(defender)
	# Exact original Java ME formula (a.class):
	# Physical: ((ATK - DEF) * 12) / 10, min rand(1..3)
	# Magic: (MAG * power * 1.2 - MDEF * 1.44), min 1
	var raw := (offense * power * 1.2 - defense * 1.44) if magic else ((offense * power - defense) * 1.2)
	var low_floor := raw < 1.0
	if low_floor:
		raw = float(randi_range(1, 3))
	var variance := 1.0 if low_floor else randf_range(0.94, 1.06)
	var luck := maxi(0, int(attacker.get("luck", 0)))
	var critical_chance := clampf(
		0.045 + float(luck) * 0.0035 + float(attacker.get("crit_bonus", 0)) / 100.0,
		0.03,
		0.75
	)
	var critical := randf() < critical_chance
	var amount := roundi(raw * variance * (1.62 if critical else 1.0))
	if bool(defender.get("guarding", false)):
		amount = roundi(float(amount) * 0.5)
	return {"amount": maxi(1, amount), "critical": critical}


static func pick_enemy_move(enemy: Dictionary, moves: Array) -> Dictionary:
	var available: Array[Dictionary] = []
	for raw_move in moves:
		var move: Dictionary = raw_move
		var kind := str(move.get("kind", "physical"))
		if kind == "buff":
			var status_id := str(move.get("status", ""))
			if not status_id.is_empty() and status_value(enemy, status_id) > 0:
				continue
		elif kind == "heal":
			var ratio := float(enemy.get("hp", 0)) / float(maxi(1, int(enemy.get("max_hp", 1))))
			if ratio >= 0.55:
				continue
		available.append(move)
	if available.is_empty():
		for raw_move in moves:
			available.append(raw_move)
	var total_weight := 0.0
	for move in available:
		total_weight += maxf(0.01, float(move.get("weight", 1.0)))
	var roll := randf() * total_weight
	for move in available:
		roll -= maxf(0.01, float(move.get("weight", 1.0)))
		if roll <= 0.0:
			return move
	return available[available.size() - 1]


static func empty_rewards() -> Dictionary:
	return {
		"xp": 0,
		"gold": 0,
		"items": {},
		"equipment": [],
		"levels": [],
		"applied": false,
	}


static func collect_rewards(enemies: Array[Dictionary], known_items: Dictionary, known_equipment: Dictionary) -> Dictionary:
	var xp := 0
	var gold := 0
	var items: Dictionary = {}
	var equipment: Array[String] = []
	for enemy in enemies:
		xp += int(enemy.get("xp", 0))
		gold += int(enemy.get("gold", 0))
		var definition: Dictionary = enemy.get("definition", {})
		collect_definition_drops(definition, items, equipment, known_items, known_equipment)
	return {
		"xp": xp,
		"gold": gold,
		"items": items,
		"equipment": equipment,
	}


static func collect_definition_drops(
	definition: Dictionary,
	items: Dictionary,
	equipment: Array[String],
	known_items: Dictionary,
	known_equipment: Dictionary
) -> void:
	var raw_drops: Variant = definition.get("drops", definition.get("loot", {}))
	if raw_drops is Array:
		for raw_entry in raw_drops:
			if not (raw_entry is Dictionary):
				continue
			var entry: Dictionary = raw_entry
			var chance := clampf(float(entry.get("chance", 1.0)), 0.0, 1.0)
			if randf() > chance:
				continue
			var item_id := str(entry.get("item", entry.get("id", "")))
			var amount := maxi(0, int(entry.get("amount", 1)))
			if known_items.has(item_id) and amount > 0:
				items[item_id] = int(items.get(item_id, 0)) + amount
			elif known_equipment.has(item_id) and amount > 0:
				for _index in range(amount):
					equipment.append(item_id)
	elif raw_drops is Dictionary:
		var drops: Dictionary = raw_drops
		if drops.has("items") or drops.has("equipment"):
			var drop_items: Dictionary = drops.get("items", {})
			for item_id_variant in drop_items.keys():
				var item_id := str(item_id_variant)
				var amount := maxi(0, int(drop_items[item_id_variant]))
				if not known_items.has(item_id) or amount <= 0:
					continue
				var chance := clampf(float(drops.get("chance", 1.0)), 0.0, 1.0)
				if randf() <= chance:
					items[item_id] = int(items.get(item_id, 0)) + amount
			var drop_equipment: Array = drops.get("equipment", [])
			for equipment_id_variant in drop_equipment:
				var equipment_id := str(equipment_id_variant)
				if known_equipment.has(equipment_id):
					equipment.append(equipment_id)
		else:
			for item_id_variant in drops.keys():
				var item_id := str(item_id_variant)
				var amount := maxi(0, int(drops[item_id_variant]))
				if known_items.has(item_id) and amount > 0:
					items[item_id] = int(items.get(item_id, 0)) + amount


static func enemy_color(enemy_id: String) -> String:
	match enemy_id:
		"bone-knight", "boss-bone-sentinel":
			return "#aeb7c9"
		"gargoyle":
			return "#b79a73"
		"wraith":
			return "#9d88c8"
		"mirror-knight", "boss-william":
			return "#7d9ec7"
		"ember-gargoyle", "boss-fire-apostle":
			return "#e4884f"
		"abyss-wraith":
			return "#6f79b8"
		"boss-ice-apostle":
			return "#72b7d2"
		"boss-dracula":
			return "#b95168"
		_:
			return "#c78a78"


static func element_color(element: String) -> Color:
	match element:
		"ice":
			return Color("#75c9e6")
		"fire":
			return Color("#ef8a4c")
		"holy":
			return Color("#f2cd67")
		"dark":
			return Color("#a481d0")
		"arcane":
			return Color("#73b9dd")
		_:
			return Color("#f2b35e")
