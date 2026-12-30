extends RefCounted
## Compact overrides for a custom room. A published card carries no overrides.
## Each key has a fixed type and width. Input never supplies dictionary keys.
const Guns = preload("res://logic/ballistics.gd")
const FIELDS := ["arena", "skill", "bot_limit", "arsenal", "kit", "allowed_mask",
	"single_primary", "shields", "headshots", "friendly_fire", "auto_fire", "series", "devices"]
const FLAGS := ["single_primary", "shields", "headshots", "friendly_fire", "auto_fire", "devices"]
const BASE := ["mode", "size", "bots", "minutes", "limit", "cash"]
const CUSTOM := 254
const ARENAS := ["Full", "Long", "Mid", "Tunnels", "Site B", "Перегрузка", "Смена", "Последний этаж", "После закрытия", "Сектор Н"]
const SIZES := [60, 4, 6, 4, 10, 6, 10, 6, 10, 10]

static func capacity(id: int) -> int:
	return SIZES[id] if id >= 0 and id < SIZES.size() else 0

static func valid(r: Dictionary, enabled: Array, count: int) -> bool:
	for key: Variant in r:
		if key in BASE:
			continue
		if key not in FIELDS or key not in enabled or typeof(r[key]) != (TYPE_BOOL if key in FLAGS else TYPE_INT):
			return false
	if count > capacity(r.get("arena", 0)):
		return false
	if r.has("skill") and (not r.bots or r.skill not in [0, 1, 2]):
		return false
	if r.has("bot_limit") and (not r.bots or r.bot_limit < 0 or r.bot_limit > count):
		return false
	var arsenal: int = r.get("arsenal", 0)
	if arsenal not in [0, 1, 2, 3] or (arsenal in [1, 3] and r.cash):
		return false
	if r.get("devices", false) and (arsenal == 1 or r.get("headshots", false)):
		return false
	if r.has("kit") and (arsenal != 1 or not Guns.Items.allows(r.kit, Guns.Items.Access.FIXED)):
		return false
	if arsenal == 1 and (r.has("single_primary") or r.has("shields")):
		return false
	if r.has("allowed_mask") and (arsenal != 2 or r.allowed_mask < 1 or r.allowed_mask & ~Guns.GROUP_MASK):
		return false
	if r.get("friendly_fire", false) and r.mode != 0:
		return false
	if r.get("headshots", false):
		if arsenal == 1 and not Guns.Items.allows(r.get("kit", 1), Guns.Items.Access.HEADS):
			return false
		if arsenal == 2 and not (r.get("allowed_mask", Guns.GROUP_MASK) & Guns.SHOP_MASK):
			return false
	var series: int = r.get("series", 0)
	if series not in [0, 2, 3, 4] or (series and arsenal == 3):
		return false
	if series == 4 and (r.mode != 0 or r.size != 2 or r.bots):
		return false
	return true

static func append(data: PackedByteArray, r: Dictionary) -> void:
	var mask := 0
	var at := data.size()
	data.resize(at + 2)
	for i in FIELDS.size():
		var key: String = FIELDS[i]
		if not r.has(key):
			continue
		mask |= 1 << i
		var number := int(r[key])
		data.append(number & 255)
		if key == "allowed_mask":
			data.append(number >> 8)
	data.encode_u16(at, mask)

static func read(data: PackedByteArray, at: int, r: Dictionary) -> int:
	if at + 2 > data.size():
		return -1
	var mask := data.decode_u16(at)
	at += 2
	if not mask or mask >> FIELDS.size():
		return -1
	for i in FIELDS.size():
		if not mask & (1 << i):
			continue
		var key: String = FIELDS[i]
		if at >= data.size():
			return -1
		var number := data[at]
		at += 1
		if key == "allowed_mask":
			if at >= data.size():
				return -1
			number |= data[at] << 8
			at += 1
		if key in FLAGS:
			if number > 1:
				return -1
			r[key] = bool(number)
		else:
			r[key] = number
	return at
