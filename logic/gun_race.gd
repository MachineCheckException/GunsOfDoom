extends RefCounted
## One counter per seat. Kills on the scoreboard include every victim,
## progress is capped at the end of the weapon used for that trigger.
const ORDER := [1, 3, 6, 2, 4, 5]
const Rules = preload("res://logic/party_rules.gd")
var needed := 0
var winner := -1
var points: Dictionary[int, int] = {}
var blocked: Dictionary[int, bool] = {}
var stages: Array[Dictionary] = []
var _active: Dictionary[int, Dictionary] = {}
var _changed_on: Dictionary[int, int] = {}

func reset(rules: Dictionary) -> void:
	needed = Rules.race_step(rules)
	winner = -1
	points.clear()
	blocked.clear()
	stages.clear()
	_active.clear()
	_changed_on.clear()

static func tier(value: int, step: int) -> int:
	return clampi(int(value / step), 0, ORDER.size() - 1)

func weapon(slot: int) -> int:
	return ORDER[tier(points.get(slot, 0), needed)]

func spawn(slot: int, tick: int) -> void:
	if not points.has(slot):
		points[slot] = 0
		_enter(slot, tick)
	blocked.erase(slot)

func _enter(slot: int, tick: int) -> void:
	var record := {"slot": slot, "weapon": weapon(slot), "start": tick, "end": -1, "deaths": 0}
	_active[slot] = record
	stages.append(record)

func died(slot: int) -> void:
	if _active.has(slot):
		_active[slot].deaths += 1

func finish(tick: int) -> void:
	for record: Dictionary in _active.values():
		if record.end == -1:
			record.end = tick

func leave(slot: int, tick: int) -> void:
	if _active.has(slot):
		_active[slot].end = tick
		_active.erase(slot)
	blocked.erase(slot)

func credit(slot: int, which: int, tick: int) -> bool:
	if winner >= 0 or not _active.has(slot) or _changed_on.get(slot, -1) == tick or which != weapon(slot):
		return false
	points[slot] += 1
	if points[slot] % needed != 0:
		return false
	_changed_on[slot] = tick
	_active[slot].end = tick
	if points[slot] == needed * ORDER.size():
		winner = slot
		return false
	_enter(slot, tick)
	blocked[slot] = true
	return true

func filter_trigger(slot: int, cmd, received: bool) -> void:
	if blocked.has(slot):
		# Missing packets cause neutral movement but never release the trigger.
		if received and not cmd.shoot:
			blocked.erase(slot)
		cmd.shoot = false
