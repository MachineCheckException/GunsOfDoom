extends "res://logic/match_variant.gd"
## Freeze the running order for each leg. A departure can skip a seat but
## cannot award a lap. The next remaining runner must still make a kill.
var sides := [[], []]
var pending := [[], []]

func begin() -> void:
	custom_score = true
	status = {"star": -1, "carrier": -1, "title": "2 круга"}
	for m: Dictionary in room.members.values():
		sides[Wire.side(m.slot)].append(m.slot)
	for side in 2:
		sides[side].sort()
		pending[side] = sides[side].duplicate()
	_sync()

func _sync() -> void:
	if pending[0].is_empty() or pending[1].is_empty():
		return
	status.star = pending[0].front()
	status.carrier = pending[1].front()
	status.detail = "Стрелки   %s   /   %s" % [name_of(status.star), name_of(status.carrier)]
	publish()

func death(_victim, attacker) -> void:
	if done or not attacker or attacker.slot != pending[attacker.team].front():
		return
	var team: int = attacker.team
	pending[team].pop_front()
	if pending[team].is_empty():
		room.scores[team] += 1
		if room.scores[team] == 2:
			finish(team, "Две полные эстафеты")
			return
		pending[team] = sides[team].duplicate()
	_sync()

func leave(f, _member: Dictionary) -> void:
	var team: int = f.team
	sides[team].erase(f.slot)
	pending[team].erase(f.slot)
	if pending[team].is_empty() and not sides[team].is_empty():
		pending[team].append(sides[team].front())
	_sync()
