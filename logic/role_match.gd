extends "res://logic/match_variant.gd"
## Slots remain stable while sides change. An identity can migrate to a new
## ENet peer without stealing another player's place in the rotation.
func opening_role(preferred := 0) -> int:
	var card := Rules.scenario(room.rules)
	var record: Dictionary = room.role_starts.get(card, {})
	var options := {}
	for member: Dictionary in room.members.values():
		options[member.id] = member.slot
	if room.rules.bots:
		for slot in room.rules.size:
			if slot not in options.values():
				options[-1 - slot] = slot
	var candidates := []
	var minimum := 0x7fffffff
	for id: int in options:
		var times: int = record.get(id, 0)
		if times < minimum:
			candidates.clear()
			minimum = times
		if times == minimum:
			candidates.append(id)
	var selected: int = preferred if options.has(preferred) else candidates[room._rng.randi_range(0, candidates.size() - 1)]
	record[selected] = record.get(selected, 0) + 1
	room.role_starts[card] = record
	return options[selected]

func respawn(f, concealed := false) -> bool:
	f.team = int(bool(status.yellow & (1 << f.slot)))
	f.body.world_mask(Layout.mask(room.layout.arena))
	var spot: int = room.layout.pick(room._space, f, room.fighters, room._rng, room.tick, true)
	if spot < 0 or (concealed and not room.layout.last_fallback.is_empty()):
		f.respawn = 0.2
		f.body.hp = 0
		return true
	room._start_life(f, spot, room.layout.feet(spot), room.layout.yaw(spot))
	room._invalidate_contacts()
	return true
