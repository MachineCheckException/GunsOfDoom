extends RefCounted
## Rules that belong to one round of one friends room. The usual score,
## aim, inventory, movement and connection machinery stays on the match.
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const Guns = Wire.Ballistics
const Layout = preload("res://logic/arena_layout.gd")
const Tactics = preload("res://logic/team_tactics.gd")
const HZ := int(Wire.HZ)
var room
var tactics: Tactics
var status := {}
var done := false
var winner := -1
var custom_clock := false
var separate_views := false
var custom_score := false
var own_departures := false
var _pressed := 0
var _expires := {}
var _ignore_until_up := 0

func _init(host) -> void:
	room = host
	tactics = Tactics.new(host, host.layout.arena)

func publish() -> void:
	room.changed.emit()

func finish(side: int, reason: String) -> void:
	if done:
		return
	winner = side
	status.reason = reason
	done = true

func by_slot(slot: int):
	for f in room.fighters.values():
		if f.slot == slot:
			return f
	return null

func name_of(slot: int) -> String:
	for row in room.members.values():
		if row.slot == slot:
			return row.name
	return "БОТ-%02d" % (slot + 1)

func begin() -> void:
	pass

func joined() -> void:
	pass

func spawn(_f) -> bool:
	return false

func kit(_f) -> bool:
	return false

func before() -> void:
	pass

func after() -> void:
	pass

func death(_victim, _attacker) -> void:
	pass

func struck(_attacker, _victim, _amount: int) -> void:
	pass

func leave(_f, _member: Dictionary) -> void:
	pass

func base_team(f) -> int:
	return f.team

func disconnected(_f) -> void:
	pass

func reward(_f, _reason: int) -> bool:
	return false

func down(_victim, _attacker) -> bool:
	return false

func vulnerable(_f) -> bool:
	return true

func shop(_f) -> bool:
	return true

func command(_f, _cmd) -> void:
	pass

func remote_press(f, held: bool) -> void:
	press(f, held)
	if held:
		_expires[f.slot] = room.tick + HZ
	else:
		_expires.erase(f.slot)

func press(f, held: bool) -> void:
	var bit: int = 1 << f.slot
	if not held:
		_expires.erase(f.slot)
		_pressed &= ~bit
		_ignore_until_up &= ~bit
	elif not (_ignore_until_up & bit):
		_pressed |= bit

func interacting(f) -> bool:
	if _expires.has(f.slot) and room.tick >= _expires[f.slot]:
		release(f)
		_expires.erase(f.slot)
	return bool(_pressed & (1 << f.slot))

func release(f) -> void:
	var bit: int = 1 << f.slot
	_ignore_until_up |= _pressed & bit
	_pressed &= ~bit

func frozen(f) -> bool:
	return bool(status.get("frozen", 0) & (1 << f.slot))

# Build neutral state for spectators first. Only the server can project
# additional marks into a particular team's copy just before sending it.
func for_side(_team: int) -> Dictionary:
	return summary()

func summary() -> Dictionary:
	return status.duplicate(true)
