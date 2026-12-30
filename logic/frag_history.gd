extends RefCounted
## Pure server-time scoring for presentation. No acknowledgement, income or
## character state is ever written by this class.
const Wire = preload("res://logic/net_wire.gd")
const Zones = preload("res://logic/hit_zones.gd")
const WINDOW := int(Wire.HZ * 4)
const MILESTONES := [3, 5, 10]
var _last := -1
var _victims := 0
var _chains: Dictionary[int, Dictionary] = {}

func reset() -> void:
	_last = -1
	_victims = 0
	_chains.clear()

func record(tick: int, victim: int, attacker: int, weapon: int, zone: int, identity: int) -> Dictionary:
	if tick < 0 or tick < _last or victim < 0 or victim >= Wire.TEAM_SLOTS or victim == attacker:
		return {}
	if attacker == -1:
		if (weapon != 0 and not Wire.own_blast(weapon)) or zone != Zones.BODY:
			return {}
	elif attacker < 0 or attacker >= Wire.TEAM_SLOTS or not Wire.valid_cause(weapon) \
			or zone not in [Zones.BODY, Zones.HEAD, Zones.LEGS]:
		return {}
	if tick > _last:
		_last = tick
		_victims = 0
	if _victims & (1 << victim):
		return {}
	_victims |= 1 << victim
	_chains.erase(victim)
	var result := {"tick": tick, "victim": victim, "attacker": attacker, "weapon": weapon,
			"zone": zone, "rapid": 0, "streak": 0}
	if attacker < 0:
		return result
	# A human taking a bot's place starts a new streak even without a death.
	var chain: Dictionary = _chains.get(attacker, {})
	if chain.get("id") != identity:
		chain = {"id": identity, "kills": 0, "recent": []}
		_chains[attacker] = chain
	chain.kills += 1
	result.streak = chain.kills
	var recent: Array = chain.recent
	while not recent.is_empty() and tick - recent.front() > WINDOW:
		recent.pop_front()
	recent.append(tick)
	# Cap at four. A fourth simultaneous kill is not a second triple.
	if recent.size() > 4:
		recent.pop_front()
	if recent.size() in [2, 3]:
		result.rapid = recent.size()
		result.span = tick - recent.front()
	return result

static func awards(event: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if event.rapid == 2:
		lines.append("Двойное убийство")
	elif event.rapid == 3:
		lines.append("Тройное убийство")
	if event.streak in MILESTONES:
		lines.append("Серия из %d" % event.streak)
	return lines
