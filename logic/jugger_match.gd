extends "res://logic/role_match.gd"
## Individual points. The alliance among hunters changes with the one
## server-owned suit and is independent of the persistent player slots.
const CHANGE := 105
const AWARD := HZ * 5
var hits := {}
var tenure := {}
var delay := 0
var progress := 0
var notice_until := 0
var following_race := false

func begin() -> void:
	custom_score = true
	following_race = room.race_champion > 0
	var selected := opening_role(room.race_champion)
	status = {"sides": true, "star": selected, "yellow": 1 << selected,
			"points": {}, "title": "до 12", "progress": 0, "total": AWARD}

func joined() -> void:
	for f in room.fighters.values():
		status.points[f.slot] = 0
		tenure[f.slot] = 0
	_notice(("Победитель гонки — " if following_race else "Джаггернаут — ") + name_of(status.star))

func _notice(text: String) -> void:
	status.detail = text
	notice_until = room.tick + 4 * HZ
	publish()

func _strength() -> int:
	var count: int = room.rules.size if room.rules.bots else room.members.size()
	return clampi(300 + (count - 3) * 75, 300, 600)

func spawn(f) -> bool:
	return respawn(f)

func kit(f) -> bool:
	if f.slot == status.star and not delay:
		f.body.equip_fixed(Guns.RIVET, false)
		f.body.hp = _strength()
	else:
		f.body.equip_fixed(1, true)
	return true

func struck(attacker, victim, amount: int) -> void:
	if not delay and victim.slot == status.star and victim != attacker:
		hits[attacker.slot] = hits.get(attacker.slot, 0) + amount

func _successor(old: int) -> int:
	var best := -1
	for slot: int in status.points:
		if slot == old:
			continue
		if best < 0 or hits.get(slot, 0) > hits.get(best, 0) or (hits.get(slot, 0) == hits.get(best, 0) \
				and (tenure[slot] < tenure[best] or (tenure[slot] == tenure[best] and slot < best))):
			best = slot
	return best

func _transfer(old, next: int, reason: String) -> void:
	if next < 0 or next == old.slot:
		return
	old.team = 0
	room.bot_team_changed(old)
	var owner = by_slot(next)
	status.star = next
	status.yellow = 1 << next
	status.frozen = status.yellow
	status.until = room.tick + CHANGE
	status.progress = 0
	delay = status.until
	progress = 0
	hits.clear()
	owner.team = 1
	owner.contributors = 0
	owner.body.salvo = 0
	owner.body.clear_aim()
	owner.queue.clear()
	for f in room.fighters.values():
		f.contributors &= ~(1 << next)
	room.bot_team_changed(owner)
	_notice("%s   ·   %s" % [reason, name_of(next)])

func death(victim, attacker) -> void:
	if done or victim.slot != status.star or delay:
		return
	if attacker and attacker != victim:
		_transfer(victim, attacker.slot, "Победил в бою")
	else:
		_transfer(victim, _successor(victim.slot), "Падение, выбор по урону")

func leave(f, _member: Dictionary) -> void:
	if done:
		return
	if not room.rules.bots:
		status.points.erase(f.slot)
		tenure.erase(f.slot)
	else:
		status.points[f.slot] = 0
		tenure[f.slot] = 0
	hits.erase(f.slot)
	if f.slot == status.star:
		_transfer(f, _successor(f.slot), "Выход, выбор по урону")

func vulnerable(f) -> bool:
	return not done and not frozen(f)

func before() -> void:
	var owner = by_slot(status.star)
	if not owner or done or room.tick == room.start_tick:
		return
	if delay:
		if room.tick < delay:
			return
		delay = 0
		status.frozen = 0
		room._spawn(owner)
		room._invalidate_contacts()
		publish()
		return
	if status.get("detail", "") != "" and room.tick >= notice_until:
		status.detail = ""
		publish()
	# Reserved peers cannot earn points by waiting outside the match.
	if owner.body.hp <= 0 or (owner.id < 0 and not owner.bot):
		return
	if room.rules.bots and room.tick % 35 == 0:
		tactics.point(0, Layout.objectives(room.layout.arena).center)
		tactics.point(1, Layout.objectives(room.layout.arena).center)
	tenure[owner.slot] += 1
	progress += 1
	if progress >= AWARD:
		progress = 0
		status.points[owner.slot] += 1
		if status.points[owner.slot] >= room.rules.limit:
			finish(owner.slot, "12 очков за удержание")
		publish()
	status.progress = progress
