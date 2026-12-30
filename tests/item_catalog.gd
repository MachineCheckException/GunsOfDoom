extends SceneTree
## Check the immutable catalogue before loading any client scripts. Compare
## each presentation binding and exercise the actual gear codec afterwards.
const Items = preload("res://logic/item_catalog.gd")
var failed := false
var checks := 0
var counts := 0

func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failed = true
		printerr("FAIL item catalogue ", label)

func _reject(index: int, key: String, value: Variant, reason: String, assets := false) -> void:
	var rows := Items.ALL.duplicate(true)
	if value == null:
		rows[index].erase(key)
	else:
		rows[index][key] = value
	var result := Items.validate(rows, assets)
	_check(result.begins_with(reason), "expected %s for %s.%s, got %s" % [reason, Items.ALL[index].name, key, result])

func _edits() -> void:
	_check(Items.ALL.size() == 25 and Items.ALL.is_read_only(), "25 definitions")
	_check(Items.WEAPONS.size() == 15 and Items.SHIELDS.size() == 2 and Items.DEVICES.size() == 8, "wire partitions")
	_check(Items.validate().is_empty(), "metadata " + Items.validate())
	_check(not ResourceLoader.has_cached(Items.PULSE.model) and not ResourceLoader.has_cached(Items.PULSE.shot),
			"metadata loads no models or clips")
	_check(Items.validate(Items.ALL.slice(1)) == "item count", "missing item")
	_reject(1, "id", 1, "duplicate id")
	_reject(17, "id", 16, "duplicate id")
	_reject(2, "id", 1000, "wire order")
	_reject(0, "id", "1", "item id")
	_reject(3, "name", "PULSE", "invalid or duplicate name")
	_reject(2, "slot", Items.Slot.GEAR, "weapon slot")
	_reject(5, "price", -1, "price")
	_reject(4, "capacity", 0, "capacity")
	_reject(0, "capacity", 32, "capacity")
	_reject(5, "capacity", 128, "capacity")
	_reject(6, "capacity", 2, "capacity")
	_reject(12, "capacity", 32, "capacity")
	_reject(14, "capacity", -1, "capacity")
	_reject(12, "capacity", 24.5, "capacity")
	_reject(0, "interval", 64, "trigger")
	_reject(0, "reload", 256, "reload")
	_reject(4, "reload", 0, "reload")
	_reject(6, "reload", 1, "reload")
	_reject(9, "trigger", 99, "trigger")
	_reject(8, "gap", 0, "burst")
	_reject(8, "burst", 4, "burst")
	_reject(5, "ramp_step", 0, "spin")
	_reject(4, "access", 0, "access")
	_reject(1, "group", "missing", "group")
	_reject(1, "delivery", Items.Delivery.PROJECTILE, "delivery")
	_reject(3, "db", NAN, "sound")
	_reject(0, "damage", [12, 15], "damage")
	_reject(0, "zoom", NAN, "zoom")
	_reject(15, "armor", 64, "shield")
	_reject(16, "access", Items.Access.FIXED, "shield")
	_reject(17, "slot", Items.Slot.SIDEARM, "device")
	_reject(19, "rooms", 0, "device")
	_reject(9, "model", null, "model")
	_reject(4, "model", "res://art/arsenal/absent.glb", "model", true)
	_reject(10, "model", Items.PULSE.icon, "model", true)
	_reject(3, "icon", Items.PULSE.shot, "icon", true)
	_reject(7, "world", "res://art/effects/missing.wav", "shot", true)
	_reject(13, "flight", null, "flight")
	_reject(14, "impact_radius", 0.0, "impact")
	_reject(14, "impact", "", "impact")
	_reject(23, "model", null, "device model")
	_reject(18, "effect", null, "effect")
	_reject(24, "collapse", null, "collapse")
	var result := Items.validate(Items.ALL, true)
	_check(result.is_empty(), "resources " + result)
	_check(Items.get_item(-1).is_empty() and Items.get_item(0).is_empty() and Items.get_item(18).is_empty(), "unknown ids")
	_check(Items.device(15).is_empty() and Items.device(24).is_empty(), "unknown devices")

func _inventory() -> void:
	var guns = load("res://logic/ballistics.gd")
	var wire = load("res://logic/net_wire.gd")
	var floor_gear = load("res://logic/floor_gear.gd")
	var body = wire.Runner.new()
	body.hp = 100
	_check(guns.GROUP_MASK == 0x3fff and guns.SHOP_MASK == 0x3fbf, "unchanged room masks")
	_check(guns.PISTOL == 5 and guns.BLADE == 7 and guns.HAMMER == 15, "wire landmark ids")
	_check(guns.RESPAWN_MIN == 150 and guns.price(1) == guns.RESPAWN_MIN, "PULSE guarantee")
	for item: Dictionary in Items.INVENTORY:
		var id: int = item.id
		_check(Items.get_item(id) == item and item.is_read_only(), "lookup %d" % id)
		_check(guns.valid_item(id) and guns.item_name(id) == item.name and guns.price(id) == item.price, "shop %d" % id)
		if item.kind == Items.Kind.SHIELD:
			_check(not guns.valid_weapon(id) and guns.shield_capacity(id) == item.armor, "shield %d" % id)
			continue
		_check(guns.slot(id) == item.slot and guns.capacity(id) == item.capacity, "slot %d" % id)
		_check(guns.needs_release(id) == (item.trigger != Items.Trigger.AUTO), "trigger %d" % id)
		_check(guns.cooldown_ticks(id) == item.interval and guns.reload_duration(id) == item.reload, "timers %d" % id)
		_check(guns.supports_aim(id) == (item.zoom > 1.0) and guns.ZOOM[id - 1] == item.zoom, "aim %d" % id)
		_check(guns.in_flight(id) == (id in [14, 15]), "flight %d" % id)
		_check(floor_gear.can_place(id) == (id not in [5, 7]), "authored ground pickup %d" % id)
		body.equip_fixed(id, false)
		for rounds in range(1 if id == guns.BLADE else 0, item.capacity + 1):
			body.magazines[id - 1] = rounds
			var base: int = body.gear()
			var extra: int = body.extra_gear()
			_check(wire.valid_gear(base, 0, id, true, extra), "accepted %s %d" % [item.name, rounds])
			_check(wire.Runner.unpack_ammo(base, extra, id) == rounds, "decoded %s %d" % [item.name, rounds])
			counts += 1
		# Overriding a custom mask cannot grant BLADE or HAMMER in the shop.
		body.reset_inventory()
		body.shop_mask = guns.ALL_WEAPONS
		body.credits = 1000
		_check(body.purchase(id) == (id not in [5, 7, 15]), "ordinary purchase %d" % id)
	body.free()

func _rooms() -> void:
	var rooms = load("res://logic/party_rules.gd")
	var kit = load("res://logic/device_catalog.gd")
	var icons = load("res://logic/gear_icons.gd")
	var groups := Items.groups()
	_check(Items.mask(Items.Access.GROUP | Items.Access.SHOP) == 0x3fbf and not Items.mask(0), "intersection")
	_check(groups["Винтовки"] == 0x0d09 and groups["Пистолеты"] == 0x1090, "rifle/pistol filters")
	_check(groups["Пулемёты"] == 0x24 and groups["Дробовики"] == 0x202, "heavy/shotgun filters")
	for item: Dictionary in Items.WEAPONS:
		var rule: Dictionary = rooms.defaults()
		rule.arsenal = 1
		rule.kit = item.id
		_check(rooms.valid(rule) and rooms.fixed_weapon(rule) == item.id, "custom kit %d" % item.id)
		rule.headshots = true
		_check(rooms.valid(rule) == (item.id not in [7, 15]), "headshots %d" % item.id)
		rule = rooms.defaults()
		rule.arsenal = 2
		rule.allowed_mask = 1 << (item.id - 1)
		_check(rooms.valid(rule) == (item.id != 15), "custom group %d" % item.id)
	for item: Dictionary in Items.DEVICES:
		var wire: int = item.id - Items.DEVICE_BASE
		_check(Items.device(wire) == item and Items.get_item(item.id) == item, "device %d" % wire)
		_check(kit.price(wire) == item.price and kit.hint(wire) == item.hint and icons.NAMES[wire] == item.name, "device UI")
		if wire in [16, 17]:
			_check(Items.get_item(wire).kind == Items.Kind.SHIELD and item.kind == Items.Kind.DEVICE, "separate channels")
	_check(kit.available(rooms.defaults()).is_empty(), "no default gear")
	var rule: Dictionary = rooms.defaults()
	rule.devices = true
	_check(kit.available(rule) == [17, 16, 18, 23, 20, 21, 19], "custom devices")
	rule.headshots = true
	_check(kit.available(rule).is_empty(), "headshot rules")
	_check(kit.available({}, true) == [17, 16, 18, 20, 21, 19], "practice order")
	_check(kit.available(rooms.preset(rooms.SURVIVAL)) == [17, 16, 18, 23, 22, 20, 21, 19], "co-op")
	_check(kit.available(rooms.preset(rooms.CHARGE)) == [17, 16, 18, 20, 21, 19], "charge")
	_check(kit.available(rooms.preset(rooms.MISSION)).is_empty(), "checkpoint mission")
	for id in rooms.presets():
		var card: Dictionary = rooms.preset(id)
		_check(rooms.valid(card), "published card %d" % id)
		for kind in kit.available(card):
			_check(not Items.device(kind).is_empty(), "published device %d" % id)

func _presentation() -> void:
	var rig = load("res://logic/view_weapon.gd")
	var operator = load("res://logic/rival.gd")
	var armory = load("res://logic/armory_panel.gd")
	var sound = load("res://logic/sound.gd")
	var effects = load("res://logic/ordnance_audio.gd")
	var props = load("res://logic/device_visual.gd")
	_check(load(Items.MINE.effect) == props.LOCK and load(Items.BARRIER.effect) == props.DEPLOY, "device deployment")
	_check(load(Items.BARRIER.collapse) == props.COLLAPSE and load(Items.KNIFE.effect) == effects.KNIFE, "collapse and throw")
	for kind: int in effects.BURSTS:
		var device := Items.device(kind)
		_check(effects.BURSTS[kind] == [load(device.effect), device.radius, device.db], "gear burst %d" % kind)

	for row: Dictionary in Items.WEAPONS:
		var i: int = row.id - 1
		var scene := load(row.model) as PackedScene
		_check(scene == rig.GUNS[i] and scene == operator.GUNS[i], "hand and world %s" % row.name)
		_check(load(row.icon) == armory.PROFILES[i], "icon %s" % row.name)
		_check(row.label == armory.TYPES[i] and row.advice == armory.TACTICS[row.name], "tips %s" % row.name)
		var cue: AudioStream = sound.GUNS[i] if i < 6 else sound.REPORTS[row.id][1]
		_check(load(row.shot) == cue and sound.Acoustics.kind(row.id) == row.sound, "report %s" % row.name)
		_check(sound.Acoustics.radius(row.id) == row.radius, "hearing %s" % row.name)
		if row.has("world"):
			_check(load(row.world) == sound.REPORTS[row.id][2], "remote %s" % row.name)
		if row.has("flight"):
			_check(load(row.flight) == sound.FLIGHTS[row.id][1], "flight %s" % row.name)
		if row.has("impact"):
			_check(load(row.impact) == sound.IMPACTS[row.id][1], "impact %s" % row.name)

func _exchange() -> void:
	# DART is not dropped, but a placed pair can replace a paid cylinder.
	# The network must preserve the next hand when picking it up again.
	var room = load("res://logic/arena_match.gd").new()
	root.add_child(room)
	await physics_frame
	var who = room._create_fighter(1)
	who.body.position = Vector3.ZERO
	who.body.equip_slots()
	var gear = room.ground
	gear.enabled = true
	var pair: int = gear.place(Items.TWIN.id, 21, Vector3.UP * 0.3, room.tick)
	var order = gear.request(who.life, pair, Items.DART.id)
	_check(gear.take(who, order, room.tick, room._space) and not gear.take(who, order, room.tick, room._space), "single claim")
	_check(gear.items.is_empty() and who.body.ammo() == 21 and who.body.weapon == Items.TWIN.id, "replace DART")
	var judge: int = gear.place(Items.JUDGE.id, 5, Vector3.UP * 0.3, room.tick)
	_check(gear.take(who, gear.request(who.life, judge, Items.TWIN.id), room.tick, room._space), "replace pair")
	var update = gear.unpack(gear.packet(room.tick))
	_check(update.items.size() == 1 and who.body.ammo() == 5, "swap keeps cylinder")
	var placed: Dictionary = update.items.values()[0]
	_check(placed.weapon == Items.TWIN.id and placed.rounds == 21, "paired ground magazine")
	_check(gear.take(who, gear.request(who.life, placed.id, Items.JUDGE.id), room.tick, room._space), "recover pair")
	var firing = room.Wire.shot(who.slot, Vector3.ZERO, PackedVector3Array([Vector3.FORWARD]), who.body.weapon, who.body.ammo())
	_check(who.body.ammo() == 21 and room.Wire.shot_parity(firing) == 1, "paired barrel after pickup")
	room.free()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_edits()
	_inventory()
	_rooms()
	_presentation()
	await _exchange()
	if not failed:
		print("PASS item catalogue ", checks, " checks, ", counts, " magazine states, 25 records")
	quit(int(failed))
