extends "res://logic/match_variant.gd"
## No random call per player. Joining a new life uses the current shift.
const ROTATION := [1, Guns.JUDGE, 3, Guns.TRIDENT, 2, Guns.PIKE, Guns.DOUBLE, Guns.RIVET, Guns.PISTOL, 1]
const PERIOD := 30 * HZ
const WARN := 3 * HZ
var index := 0

func begin() -> void:
	index = 0
	_report(false)

func kit(f) -> bool:
	f.body.equip_fixed(ROTATION[index], false)
	f.held_aim = false
	return true

func _report(warning: bool) -> void:
	var next := (index + 1) % ROTATION.size()
	status.title = Guns.weapon_name(ROTATION[index])
	status.detail = "Дальше " + Guns.weapon_name(ROTATION[next]) if warning else ""
	status.stage = index + 1
	status.until = room.start_tick + (index + 1) * PERIOD

func before() -> void:
	var elapsed: int = room.tick - room.start_tick
	var turn: int = (elapsed / PERIOD) % ROTATION.size()
	var warning := elapsed % PERIOD >= PERIOD - WARN
	if turn != index:
		index = turn
		for f in room.fighters.values():
			if f.body.hp > 0:
				kit(f)
		_report(warning)
		publish()
	elif warning != (not status.detail.is_empty()):
		_report(warning)
		publish()
