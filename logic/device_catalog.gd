extends RefCounted
## Device ids are independent from weapon and shield purchase ids.
const Gear = preload("res://logic/ordnance.gd")
const Rules = preload("res://logic/party_rules.gd")
const Icons = preload("res://logic/gear_icons.gd")
const COST := [75, 50, 50, 75, 100, 50, 100, 125]
const HINTS := ["Взрыв через 2,5 с · радиус 4 м", "Укрывает от взгляда на 10 с",
		"Через 1,4 с · отвернитесь", "До 35 HP за 2 с без стрельбы", "Огонь на 5 с · тушится дымом",
		"Бросок · подобрать может любой", "Одна на бойца · взвод 1,5 с", "Укрытие на 18 с · 180 HP"]

static func price(kind: int) -> int:
	return COST[kind - Gear.FRAG] if Icons.NAMES.has(kind) else 0

static func hint(kind: int) -> String:
	return HINTS[kind - Gear.FRAG] if Icons.NAMES.has(kind) else ""

static func available(rules: Dictionary, practice := false) -> Array[int]:
	var list: Array[int] = []
	if Rules.scenario(rules) == Rules.MISSION:
		return list
	if practice or (not Rules.heads(rules) and (Rules.training(rules) or Rules.co_op(rules) or Rules.charge(rules) or rules.get("devices", false))):
		list.assign([Gear.SMOKE, Gear.FRAG, Gear.FLASH])
		var scenario := Rules.scenario(rules)
		if not practice and (scenario == Rules.SURVIVAL or (scenario == Rules.CLASSIC and (Rules.training(rules) or rules.get("devices", false)))):
			list.append(Gear.BARRIER)
			if scenario == Rules.SURVIVAL:
				list.append(Gear.MINE)
		list.append(Gear.FIRE)
		list.append(Gear.KNIFE)
		list.append(Gear.MEDKIT)
	return list
