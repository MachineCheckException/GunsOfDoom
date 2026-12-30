extends RefCounted
## Device ids are independent from weapon and shield purchase ids.
const Gear = preload("res://logic/ordnance.gd")
const Rules = preload("res://logic/party_rules.gd")
const Icons = preload("res://logic/gear_icons.gd")
const Items = Gear.Items
static var COST := Items.column("price", Items.DEVICES)
static var HINTS := Items.column("hint", Items.DEVICES)

static func price(kind: int) -> int:
	return Items.device(kind).get("price", 0)

static func hint(kind: int) -> String:
	return Items.device(kind).get("hint", "")

static func available(rules: Dictionary, practice := false) -> Array[int]:
	var list: Array[int] = []
	var scenario := Rules.scenario(rules)
	if scenario == Rules.MISSION:
		return list
	var where := 0
	if practice:
		where = Items.Room.PRACTICE
	elif not Rules.heads(rules):
		if scenario == Rules.SURVIVAL:
			where = Items.Room.SURVIVAL
		elif Rules.training(rules) or Rules.charge(rules) or rules.get("devices", false):
			where = Items.Room.CUSTOM if scenario == Rules.CLASSIC else Items.Room.FRIENDS
	if where:
		for item: Dictionary in Items.DEVICE_MENU:
			if item.rooms & where:
				list.append(item.id - Items.DEVICE_BASE)
	return list
