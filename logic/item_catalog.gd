extends RefCounted
## Immutable item definitions shared by rules, input, presentation and tools.
## No PackedScene, texture or audio preload here. Servers only need the values.
## Clients can preload the paths directly, e.g. preload(Items.PULSE.model).
enum Kind { WEAPON, SHIELD, DEVICE }
enum Slot { PRIMARY, SIDEARM, MELEE, ARMOR, GEAR }
enum Trigger { AUTO, SINGLE, BURST }
enum Delivery { TRACE, MELEE, PROJECTILE }
enum Access { SHOP = 1, GROUP = 2, FIXED = 4, HEADS = 8, FLOOR = 16 }
enum Room { PRACTICE = 1, CUSTOM = 2, SURVIVAL = 4, FRIENDS = 8 }
const GROUP_TITLES := ["Винтовки", "Пистолеты", "Дробовики", "Пулемёты"]
const STANDARD := Access.SHOP | Access.GROUP | Access.FIXED | Access.HEADS | Access.FLOOR
const UTILITY := Room.PRACTICE | Room.CUSTOM | Room.SURVIVAL | Room.FRIENDS
# Separate namespaces on the wire. The inventory and the device channel
# both have values 16/17. Use the UI's existing offset for unique local ids.
const DEVICE_BASE := 100
const MODELS := "res://art/arsenal/"
const ICONS := "res://art/ui/weapons/"
const CLASSIC := "res://art/effects/"
const REPORTS := CLASSIC + "arsenal/"
const THROWN := CLASSIC + "ordnance/"
const FIELD := CLASSIC + "devices/"
const PROJECTILE := "res://logic/ordnance_mesh.gd"
const DEPLOYABLE := "res://logic/device_visual.gd"

# Weapon cadence is expressed in simulation ticks at 70 Hz. Damage uses
# torso, head, legs in that order. Advice is independent of trace distance.
const PULSE := {
	"id": 1, "kind": Kind.WEAPON, "name": "PULSE", "label": "Автомат", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Винтовки", "price": 150, "capacity": 30,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 10, "reload": 126, "pellets": 1,
	"damage": [22, 55, 15], "reach": 180.0, "kick": 1.0,
	"zoom": 1.45, "aim_ticks": 12, "aim_speed": 3.45, "aim_spread": 0.58, "aim_kick": 0.72,
	"model": MODELS + "pulse.glb", "icon": ICONS + "pulse.png",
	"shot": CLASSIC + "pulse.wav",
	"sound": &"rifle", "radius": 62.0, "db": -2.0,
	"advice": ["10–35 м", "Выйдите после", "третьей пули"],
}
const SCATTER := {
	"id": 2, "kind": Kind.WEAPON, "name": "SCATTER", "label": "Дробовик", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Дробовики", "price": 100, "capacity": 30,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 43, "reload": 168, "pellets": 9,
	"damage": [16, 22, 11], "reach": 15.0, "kick": 1.6,
	"zoom": 1.18, "aim_ticks": 14, "aim_speed": 3.05, "aim_spread": 0.75, "aim_kick": 0.85,
	"model": MODELS + "scatter.glb", "icon": ICONS + "scatter.png",
	"shot": CLASSIC + "scatter.wav",
	"sound": &"shotgun", "radius": 68.0, "db": -4.0,
	"advice": ["до 5 м", "Держитесь", "дальше 15 м"],
}
const VIPER := {
	"id": 3, "kind": Kind.WEAPON, "name": "VIPER", "label": "Пистолет-пулемёт", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Пулемёты", "price": 200, "capacity": 30,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 5, "reload": 98, "pellets": 1,
	"damage": [14, 28, 10], "reach": 46.0, "kick": 0.61,
	"zoom": 1.32, "aim_ticks": 9, "aim_speed": 4.1, "aim_spread": 0.68, "aim_kick": 0.7,
	"model": MODELS + "viper.glb", "icon": ICONS + "viper.png",
	"shot": CLASSIC + "viper.wav",
	"sound": &"smg", "radius": 48.0, "db": -5.0,
	"advice": ["до 10 м", "Отойдите", "метров на 25"],
}
const PIKE := {
	"id": 4, "kind": Kind.WEAPON, "name": "PIKE", "label": "Снайперская", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Винтовки", "price": 350, "capacity": 30,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 31, "reload": 147, "pellets": 1,
	"damage": [43, 100, 30], "reach": 225.0, "kick": 1.8,
	"zoom": 3.2, "aim_ticks": 18, "aim_speed": 2.45, "aim_spread": 0.8, "aim_kick": 0.78,
	"model": MODELS + "pike.glb", "icon": ICONS + "pike.png",
	"shot": CLASSIC + "pike.wav",
	"sound": &"precision", "radius": 90.0, "db": -3.0,
	"advice": ["от 25 м", "Сближайтесь", "через дым"],
}
const DART := {
	"id": 5, "kind": Kind.WEAPON, "name": "DART", "label": "Пистолет", "slot": Slot.SIDEARM,
	"access": STANDARD & ~Access.FLOOR, "group": "Пистолеты", "price": 0, "capacity": 30,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 17, "reload": 70, "pellets": 1,
	"damage": [9, 17, 6], "reach": 36.0, "kick": 0.52,
	"zoom": 1.16, "aim_ticks": 8, "aim_speed": 4.55, "aim_spread": 0.72, "aim_kick": 0.8,
	"model": MODELS + "dart.glb", "icon": ICONS + "dart.png",
	"shot": CLASSIC + "dart.wav",
	"sound": &"pistol", "radius": 41.0, "db": -4.5,
	"advice": ["до 9 м", "Берите щит", "и наступайте"],
}
const RIVET := {
	"id": 6, "kind": Kind.WEAPON, "name": "RIVET", "label": "Пулемёт", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Пулемёты", "price": 400, "capacity": 100,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 8, "reload": 245, "pellets": 1, "ramp_step": 6, "ramp_max": 36,
	"damage": [18, 40, 12], "reach": 110.0, "kick": 1.22,
	"zoom": 1.38, "aim_ticks": 16, "aim_speed": 2.25, "aim_spread": 0.48, "aim_kick": 0.59,
	"model": MODELS + "rivet.glb", "icon": ICONS + "rivet.png",
	"shot": CLASSIC + "rivet.wav",
	"sound": &"heavy", "radius": 82.0, "db": -5.0,
	"advice": ["10–26 м", "Обойдите", "с фланга"],
}
const BLADE := {
	"id": 7, "kind": Kind.WEAPON, "name": "BLADE", "label": "Нож", "slot": Slot.MELEE,
	"access": Access.GROUP | Access.FIXED, "group": "", "price": 0, "capacity": 1,
	"delivery": Delivery.MELEE, "trigger": Trigger.AUTO, "interval": 39, "reload": 0, "pellets": 1,
	"damage": [45, 45, 45], "reach": 1.6, "kick": 0.28,
	"zoom": 1.0, "aim_ticks": 1, "aim_speed": 7.6, "aim_spread": 1.0, "aim_kick": 1.0,
	"model": MODELS + "blade.glb", "icon": ICONS + "blade.png",
	"shot": REPORTS + "blade.wav", "world": REPORTS + "blade_world.wav",
	"sound": &"blade", "radius": 6.0, "db": -7.0,
	"impact": REPORTS + "blade_impact.wav", "impact_db": -5.0, "impact_radius": 8.0,
	"advice": ["до 1,6 м", "Отступайте", "лицом к врагу"],
}
const JUDGE := {
	"id": 8, "kind": Kind.WEAPON, "name": "JUDGE", "label": "Револьвер", "slot": Slot.SIDEARM,
	"access": STANDARD, "group": "Пистолеты", "price": 175, "capacity": 6,
	"delivery": Delivery.TRACE, "trigger": Trigger.SINGLE, "interval": 34, "reload": 147, "pellets": 1,
	"damage": [42, 100, 29], "reach": 72.0, "kick": 1.5,
	"zoom": 1.33, "aim_ticks": 11, "aim_speed": 3.8, "aim_spread": 0.48, "aim_kick": 0.76,
	"model": MODELS + "judge.glb", "icon": ICONS + "judge.png",
	"shot": REPORTS + "judge.wav", "world": REPORTS + "judge_world.wav",
	"sound": &"pistol", "radius": 54.0, "db": -3.5,
	"advice": ["до 18 м", "Атакуйте", "после промаха"],
}
const TRIDENT := {
	"id": 9, "kind": Kind.WEAPON, "name": "TRIDENT", "label": "Очередь по 3", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Винтовки", "price": 250, "capacity": 30,
	"delivery": Delivery.TRACE, "trigger": Trigger.BURST, "interval": 21, "reload": 126, "pellets": 1, "burst": 3, "gap": 5,
	"damage": [19, 47, 13], "reach": 105.0, "kick": 0.84,
	"zoom": 1.38, "aim_ticks": 12, "aim_speed": 3.4, "aim_spread": 0.45, "aim_kick": 0.76,
	"model": MODELS + "trident.glb", "icon": ICONS + "trident.png",
	"shot": REPORTS + "trident.wav", "world": REPORTS + "trident_world.wav",
	"sound": &"rifle", "radius": 60.0, "db": -2.5,
	"advice": ["10–25 м", "Стреляйте", "между сериями"],
}
const DOUBLE := {
	"id": 10, "kind": Kind.WEAPON, "name": "DOUBLE", "label": "Двустволка", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Дробовики", "price": 175, "capacity": 2,
	"delivery": Delivery.TRACE, "trigger": Trigger.SINGLE, "interval": 14, "reload": 147, "pellets": 8,
	"damage": [15, 19, 10], "reach": 10.0, "kick": 1.82,
	"zoom": 1.14, "aim_ticks": 10, "aim_speed": 3.6, "aim_spread": 0.79, "aim_kick": 0.83,
	"model": MODELS + "double.glb", "icon": ICONS + "double.png",
	"shot": REPORTS + "double.wav", "world": REPORTS + "double_world.wav",
	"sound": &"shotgun", "radius": 72.0, "db": -6.0,
	"advice": ["до 3 м", "Бейте после", "двух выстрелов"],
}
const FANG := {
	"id": 11, "kind": Kind.WEAPON, "name": "FANG", "label": "Самозарядная", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Винтовки", "price": 275, "capacity": 12,
	"delivery": Delivery.TRACE, "trigger": Trigger.SINGLE, "interval": 18, "reload": 126, "pellets": 1,
	"damage": [36, 85, 24], "reach": 105.0, "kick": 0.94,
	"zoom": 1.58, "aim_ticks": 12, "aim_speed": 3.4, "aim_spread": 0.45, "aim_kick": 0.76,
	"model": MODELS + "fang.glb", "icon": ICONS + "fang.png",
	"shot": REPORTS + "fang.wav", "world": REPORTS + "fang_world.wav",
	"sound": &"precision", "radius": 76.0, "db": -3.0,
	"advice": ["15–35 м", "Сократите", "дистанцию"],
}
const WHISPER := {
	"id": 12, "kind": Kind.WEAPON, "name": "WHISPER", "label": "С глушителем", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "Винтовки", "price": 250, "capacity": 24,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 6, "reload": 105, "pellets": 1,
	"damage": [18, 36, 12], "reach": 44.0, "kick": 0.66,
	"zoom": 1.26, "aim_ticks": 9, "aim_speed": 4.0, "aim_spread": 0.66, "aim_kick": 0.75,
	"model": MODELS + "whisper.glb", "icon": ICONS + "whisper.png",
	"shot": REPORTS + "whisper.wav", "world": REPORTS + "whisper_world.wav",
	"sound": &"suppressed", "radius": 18.0, "db": -8.0,
	"advice": ["до 18 м", "Отойдите", "за 18 метров"],
}
const TWIN := {
	"id": 13, "kind": Kind.WEAPON, "name": "TWIN", "label": "Два пистолета", "slot": Slot.SIDEARM,
	"access": STANDARD, "group": "Пистолеты", "price": 200, "capacity": 24,
	"delivery": Delivery.TRACE, "trigger": Trigger.AUTO, "interval": 5, "reload": 133, "pellets": 1,
	"damage": [16, 30, 11], "reach": 36.0, "kick": 0.71,
	"zoom": 1.0, "aim_ticks": 1, "aim_speed": 4.55, "aim_spread": 1.0, "aim_kick": 1.0,
	"model": MODELS + "twin.glb", "icon": ICONS + "twin.png",
	"shot": REPORTS + "twin.wav", "world": REPORTS + "twin_world.wav",
	"sound": &"pistol", "radius": 46.0, "db": -4.0,
	"advice": ["до 8 м", "Ведите бой", "издалека"],
}
const BOLT := {
	"id": 14, "kind": Kind.WEAPON, "name": "BOLT", "label": "Арбалет", "slot": Slot.PRIMARY,
	"access": STANDARD, "group": "", "price": 300, "capacity": 1,
	"delivery": Delivery.PROJECTILE, "trigger": Trigger.SINGLE, "interval": 18, "reload": 112, "pellets": 1,
	"damage": [80, 120, 55], "reach": 135.0, "kick": 0.84,
	"zoom": 1.72, "aim_ticks": 12, "aim_speed": 3.4, "aim_spread": 0.36, "aim_kick": 0.76,
	"model": MODELS + "bolt.glb", "icon": ICONS + "bolt.png",
	"shot": REPORTS + "bolt.wav", "world": REPORTS + "bolt_world.wav",
	"sound": &"crossbow", "radius": 16.0, "db": -4.5,
	"flight": REPORTS + "bolt_flight.wav", "flight_db": -6.0, "flight_radius": 9.0,
	"impact": REPORTS + "bolt_impact.wav", "impact_db": -4.5, "impact_radius": 14.0,
	"advice": ["10–22 м", "Сместитесь", "в сторону"],
}
const HAMMER := {
	"id": 15, "kind": Kind.WEAPON, "name": "HAMMER", "label": "Гранатомёт", "slot": Slot.PRIMARY,
	"access": Access.FIXED | Access.FLOOR, "group": "", "price": 0, "capacity": 1,
	"delivery": Delivery.PROJECTILE, "trigger": Trigger.SINGLE, "interval": 34, "reload": 196, "pellets": 1,
	"damage": [80, 80, 80], "reach": 130.0, "kick": 2.05,
	"zoom": 1.0, "aim_ticks": 1, "aim_speed": 3.0, "aim_spread": 1.0, "aim_kick": 1.0,
	"model": MODELS + "hammer.glb", "icon": ICONS + "hammer.png",
	"shot": REPORTS + "hammer.wav", "world": REPORTS + "hammer_world.wav",
	"sound": &"launcher", "radius": 66.0, "db": -5.5,
	"flight": REPORTS + "hammer_flight.wav", "flight_db": -4.0, "flight_radius": 26.0,
	"impact": REPORTS + "hammer_impact.wav", "impact_db": -6.5, "impact_radius": 98.0,
	"advice": ["8–18 м", "Отойдите на 3 м", "от снаряда"],
}

const LIGHT_SHIELD := {
	"id": 16, "kind": Kind.SHIELD, "name": "ЛЁГКИЙ ЩИТ", "slot": Slot.ARMOR,
	"access": Access.SHOP, "price": 75, "armor": 25,
}
const HEAVY_SHIELD := {
	"id": 17, "kind": Kind.SHIELD, "name": "ТЯЖЁЛЫЙ ЩИТ", "slot": Slot.ARMOR,
	"access": Access.SHOP, "price": 125, "armor": 50,
}

# Devices have drawn glyphs. Only thrown and deployed objects have world
# models. The medkit and shields operate directly on their owner's state.
const FRAG := {
	"id": DEVICE_BASE + 16, "kind": Kind.DEVICE, "name": "Осколочная", "slot": Slot.GEAR,
	"rooms": UTILITY, "price": 75, "hint": "Взрыв через 2,5 с · радиус 4 м",
	"model": PROJECTILE, "effect": THROWN + "frag.wav", "radius": 90.0, "db": -5.0,
}
const SMOKE := {
	"id": DEVICE_BASE + 17, "kind": Kind.DEVICE, "name": "Дымовая", "slot": Slot.GEAR,
	"rooms": UTILITY, "price": 50, "hint": "Укрывает от взгляда на 10 с",
	"model": PROJECTILE, "effect": THROWN + "smoke.wav", "radius": 20.0, "db": -6.0,
}
const FLASH := {
	"id": DEVICE_BASE + 18, "kind": Kind.DEVICE, "name": "Световая", "slot": Slot.GEAR,
	"rooms": UTILITY, "price": 50, "hint": "Через 1,4 с · отвернитесь",
	"model": PROJECTILE, "effect": THROWN + "flash.wav", "radius": 46.0, "db": -8.0,
}
const MEDKIT := {
	"id": DEVICE_BASE + 19, "kind": Kind.DEVICE, "name": "Аптечка", "slot": Slot.GEAR,
	"rooms": UTILITY, "price": 75, "hint": "До 35 HP за 2 с без стрельбы",
}
const FIRE := {
	"id": DEVICE_BASE + 20, "kind": Kind.DEVICE, "name": "Зажигательная", "slot": Slot.GEAR,
	"rooms": UTILITY, "price": 100, "hint": "Огонь на 5 с · тушится дымом",
	"model": PROJECTILE, "effect": THROWN + "fire.wav", "radius": 34.0, "db": -6.0,
}
const KNIFE := {
	"id": DEVICE_BASE + 21, "kind": Kind.DEVICE, "name": "Нож", "slot": Slot.GEAR,
	"rooms": UTILITY, "price": 50, "hint": "Бросок · подобрать может любой",
	"model": PROJECTILE, "effect": THROWN + "knife.wav", "radius": 11.0, "db": -7.0,
}
const MINE := {
	"id": DEVICE_BASE + 22, "kind": Kind.DEVICE, "name": "Мина", "slot": Slot.GEAR,
	"rooms": Room.SURVIVAL, "price": 100, "hint": "Одна на бойца · взвод 1,5 с",
	"model": DEPLOYABLE, "effect": FIELD + "lock.wav",
}
const BARRIER := {
	"id": DEVICE_BASE + 23, "kind": Kind.DEVICE, "name": "Барьер", "slot": Slot.GEAR,
	"rooms": Room.CUSTOM | Room.SURVIVAL, "price": 125, "hint": "Укрытие на 18 с · 180 HP",
	"model": DEPLOYABLE, "effect": FIELD + "lock.wav", "collapse": FIELD + "collapse.wav",
}

# The dense order is part of the protocol. Only the shop presentation may
# change independently. Never turn a local device id into a weapon id.
const WEAPONS := [PULSE, SCATTER, VIPER, PIKE, DART, RIVET, BLADE, JUDGE,
		TRIDENT, DOUBLE, FANG, WHISPER, TWIN, BOLT, HAMMER]
const SHIELDS := [LIGHT_SHIELD, HEAVY_SHIELD]
const DEVICES := [FRAG, SMOKE, FLASH, MEDKIT, FIRE, KNIFE, MINE, BARRIER]
const DEVICE_MENU := [SMOKE, FRAG, FLASH, BARRIER, MINE, FIRE, KNIFE, MEDKIT]
const INVENTORY := WEAPONS + SHIELDS
const ALL := INVENTORY + DEVICES

static func device(wire: int) -> Dictionary:
	var index := wire - (FRAG.id - DEVICE_BASE)
	return DEVICES[index] if index >= 0 and index < DEVICES.size() else {}

static func get_item(id: int) -> Dictionary:
	if id > DEVICE_BASE:
		return device(id - DEVICE_BASE)
	return INVENTORY[id - 1] if id >= 1 and id <= INVENTORY.size() else {}

static func allows(id: int, access: int) -> bool:
	return id >= 1 and id <= WEAPONS.size() and access > 0 and (WEAPONS[id - 1].access & access) == access

static func mask(access: int) -> int:
	var result := 0
	for item: Dictionary in WEAPONS:
		if allows(item.id, access):
			result |= 1 << (item.id - 1)
	return result

static func groups() -> Dictionary:
	var result := {"Все": mask(Access.GROUP)}
	for title: String in GROUP_TITLES:
		result[title] = 0
	for item: Dictionary in WEAPONS:
		if not item.group.is_empty() and result.has(item.group):
			result[item.group] |= 1 << (item.id - 1)
	result.make_read_only()
	return result

# Build legacy indexed views once, never per shot or per simulation tick.
static func column(key: String, records: Array = WEAPONS) -> Array:
	var values := []
	for item: Dictionary in records:
		values.append(item[key])
	values.make_read_only()
	return values

static func labels(records: Array, key: String, value: String, offset := 0) -> Dictionary:
	var result := {}
	for item: Dictionary in records:
		var index = item[key] - offset if offset else item[key]
		result[index] = item[value]
	result.make_read_only()
	return result

# Check authors' edits at import/test time. Resource probes are opt-in so
# command-line and server validation never need to instantiate client assets.
static func validate(records: Array = ALL, resources := false) -> String:
	var seen := {}
	var names := {}
	for item in records:
		if not (item is Dictionary) or not (item.get("id") is int) or item.id < 1:
			return "item id"
		if seen.has(item.id):
			return "duplicate id %d" % item.id
		if not (item.get("name") is String) or item.name.strip_edges().is_empty() or names.has(item.name):
			return "invalid or duplicate name %d" % item.id
		seen[item.id] = true
		names[item.name] = true
	if records.size() != ALL.size():
		return "item count"
	for i in records.size():
		var item: Dictionary = records[i]
		var expected := i + 1 if i < INVENTORY.size() else DEVICE_BASE + 16 + i - INVENTORY.size()
		if item.id != expected:
			return "wire order %d" % item.id
		if not (item.get("price") is int) or item.price < 0 or item.price >= 1 << 22:
			return "price %d" % item.id
		if not (item.get("slot") is int) or not (item.get("kind") is int):
			return "item slot %d" % item.id
		var issue := ""
		if i < WEAPONS.size():
			issue = _check_weapon(item, resources)
		elif i < INVENTORY.size():
			if item.kind != Kind.SHIELD or item.slot != Slot.ARMOR or item.get("access", 0) != Access.SHOP \
					or not _integer(item, "armor", 1, 63):
				issue = "shield"
		else:
			issue = _check_device(item, resources)
		if issue:
			return "%s %d" % [issue, item.id]
	return ""

static func _integer(item: Dictionary, key: String, low: int, high: int) -> bool:
	return item.get(key) is int and item[key] >= low and item[key] <= high

static func _asset(item: Dictionary, key: String, type: String, resources: bool) -> bool:
	var path = item.get(key)
	if not (path is String) or not path.begins_with("res://"):
		return false
	if not resources:
		return true
	if not ResourceLoader.exists(path):
		return false
	var asset := ResourceLoader.load(path)
	return asset != null and asset.is_class(type) and (type != "PackedScene" or asset.can_instantiate())

static func _check_weapon(item: Dictionary, resources: bool) -> String:
	if item.kind != Kind.WEAPON or item.slot not in [Slot.PRIMARY, Slot.SIDEARM, Slot.MELEE]:
		return "weapon slot"
	# Five ammo bits per magazine, seven for RIVET. BLADE sends no rounds.
	var melee: bool = item.id == BLADE.id
	if not _integer(item, "capacity", 1, 127 if item.id == RIVET.id else (1 if melee else 31)):
		return "capacity"
	var delivery := Delivery.MELEE if melee else (Delivery.PROJECTILE if item.id in [BOLT.id, HAMMER.id] else Delivery.TRACE)
	if item.get("delivery", -1) != delivery:
		return "delivery"
	if melee != (item.slot == Slot.MELEE) or not _integer(item, "reload", 0 if melee else 1, 0 if melee else 255):
		return "reload"
	if not _integer(item, "interval", 1, 63) or not _integer(item, "trigger", Trigger.AUTO, Trigger.BURST):
		return "trigger"
	if item.trigger == Trigger.BURST:
		if item.id != TRIDENT.id or not _integer(item, "burst", 2, mini(3, item.capacity)) or not _integer(item, "gap", 1, 63):
			return "burst"
	elif item.has("burst") or item.has("gap") or item.id == TRIDENT.id:
		return "burst"
	if item.id == RIVET.id and (not _integer(item, "ramp_step", 1, 63) or not _integer(item, "ramp_max", 1, 63) \
			or item.interval <= item.ramp_max / (2 * item.ramp_step)):
		return "spin"
	if not _integer(item, "access", 1, STANDARD) or not (item.access & Access.FIXED) \
			or (item.access & Access.SHOP and not (item.access & Access.GROUP)):
		return "access"
	if not (item.get("group") is String) or not (item.get("label") is String) or item.label.is_empty():
		return "group"
	if not item.group.is_empty() and item.group not in GROUP_TITLES:
		return "group"
	if not (item.get("damage") is Array) or item.damage.size() != 3 or not _integer(item, "pellets", 1, 19):
		return "damage"
	for amount in item.damage:
		if not (amount is int) or amount < 1:
			return "damage"
	if not _integer(item, "aim_ticks", 1, 255):
		return "aim"
	for key in ["reach", "kick", "zoom", "aim_speed", "aim_spread", "aim_kick", "radius"]:
		if not (item.get(key) is float) or not is_finite(item[key]) or item[key] <= 0:
			return key
	if item.zoom < 1.0 or not (item.get("advice") is Array) or item.advice.size() != 3:
		return "profile"
	if not (item.get("sound") is StringName) or item.sound == &"" or not (item.get("db") is float) or not is_finite(item.db):
		return "sound"
	if not _asset(item, "model", "PackedScene", resources):
		return "model"
	if not _asset(item, "icon", "Texture2D", resources):
		return "icon"
	if not _asset(item, "shot", "AudioStream", resources) or (item.id >= BLADE.id and not _asset(item, "world", "AudioStream", resources)):
		return "shot"
	if item.delivery == Delivery.PROJECTILE and not _cue(item, "flight", resources):
		return "flight"
	if item.delivery != Delivery.TRACE and not _cue(item, "impact", resources):
		return "impact"
	return ""

static func _cue(item: Dictionary, cue: String, resources: bool) -> bool:
	var gain = item.get(cue + "_db")
	var radius = item.get(cue + "_radius")
	return gain is float and is_finite(gain) and radius is float and is_finite(radius) and radius > 0.0 \
			and _asset(item, cue, "AudioStream", resources)

static func _check_device(item: Dictionary, resources: bool) -> String:
	if item.kind != Kind.DEVICE or item.slot != Slot.GEAR or not _integer(item, "rooms", 1, UTILITY) \
			or not (item.get("hint") is String) or item.hint.is_empty():
		return "device"
	if item.id != MEDKIT.id:
		if not _asset(item, "model", "Script", resources):
			return "device model"
		if not _asset(item, "effect", "AudioStream", resources):
			return "effect"
	if item.id == BARRIER.id and not _asset(item, "collapse", "AudioStream", resources):
		return "collapse"
	return ""
