extends "res://logic/match_variant.gd"
## Only the authority samples the leader. A marker is a historical point,
## never a network entity or a reference to a fighter transform.
var next_scan := 0

func begin() -> void:
	custom_score = true
	status = {"star": -1, "marks": [], "points": {}, "title": "до %d" % room.rules.limit}
	next_scan = room.start_tick + 10 * HZ

func joined() -> void:
	for f in room.fighters.values():
		status.points[f.slot] = 0

func _rank() -> void:
	var best := 0
	var leader := -1
	for slot: int in status.points:
		var value: int = status.points[slot]
		if value > best:
			best = value
			leader = slot
		elif value == best:
			leader = -1
	if leader != status.star:
		status.star = leader
		status.marks.clear()
		status.detail = "" if leader == -1 else "За %s дают 2 очка" % name_of(leader)
	if best >= room.rules.limit:
		finish(leader, "Охота завершена")
	publish()

func death(victim, attacker) -> void:
	if done:
		return
	if victim.slot == status.star:
		status.marks.clear()
	if attacker and attacker != victim:
		var value := 2 if status.star == victim.slot else 1
		status.points[attacker.slot] += value
		if value == 2:
			room.private_hint.emit(attacker.id, "+2 за лидера")
	_rank()

func leave(f, _member: Dictionary) -> void:
	status.points.erase(f.slot)
	_rank()

func before() -> void:
	if not status.marks.is_empty() and room.tick >= status.until:
		status.marks.clear()
		publish()
	if room.tick < next_scan:
		return
	next_scan = room.tick + 10 * HZ
	var leader = by_slot(status.star)
	if leader and leader.body.hp > 0:
		status.marks = [leader.body.position]
		status.until = room.tick + 3 * HZ
		publish()
