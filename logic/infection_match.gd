extends "res://logic/role_match.gd"
const SCATTER := 8 * HZ
const DURATION := 180 * HZ
var opened := false
var alpha := -1

func begin() -> void:
	custom_score = true
	custom_clock = true
	own_departures = true
	alpha = opening_role()
	var infected := 1 << alpha
	status = {"sides": true, "star": alpha, "yellow": infected, "melee": infected,
			"frozen": infected, "until": room.start_tick + SCATTER, "title": "Разбег",
			"detail": "Разбегайтесь. Заражённый выйдет через 8 с"}

func joined() -> void:
	_count()

func _count(left := -1) -> void:
	var total := 0
	var humans := 0
	var successor := -1
	for f in room.fighters.values():
		if f.slot == left and not room.rules.bots:
			continue
		total += 1
		if not (status.yellow & (1 << f.slot)):
			humans += 1
			if successor == -1 or f.slot < successor:
				successor = f.slot
	if total == humans and humans > 1:
		# A disconnected fighter keeps the role during their return window.
		# Once it expires, the chosen survivor returns out of sight.
		var next = by_slot(successor)
		_convert(next)
		next.body.hp = 0
		next.body.lose_loadout()
		next.body.velocity = Vector3.ZERO
		next.respawn = 2.0
		next.queue.clear()
		humans -= 1
		status.star = next.slot
		if not opened:
			status.frozen = 1 << next.slot
		status.detail = "Новый заражённый — " + name_of(next.slot)
	room.scores[0] = humans
	room.scores[1] = total - humans
	if humans <= 0:
		finish(1, "Не осталось выживших")
	elif humans == total:
		finish(0, "Заражённые вышли")
	publish()

func _convert(f) -> void:
	status.yellow |= 1 << f.slot
	status.melee = status.yellow
	f.team = 1
	f.contributors = 0
	for other in room.fighters.values():
		other.contributors &= ~(1 << f.slot)
	room.bot_team_changed(f)

func before() -> void:
	var elapsed: int = room.tick - room.start_tick
	room._seconds = ceili(maxi(0, DURATION - elapsed) / float(HZ))
	if elapsed >= DURATION:
		finish(0, "Люди продержались три минуты")
		return
	if not opened and elapsed >= SCATTER:
		opened = true
		status.frozen = 0
		status.title = "Осталось"
		status.detail = "Люди слева   ·   заражённые справа"
		room._invalidate_contacts()
		publish()
	elif not opened:
		status.detail = "Заражённый выйдет через %d с" % ceili((SCATTER - elapsed) / float(HZ))
	elif elapsed == SCATTER + HZ * 4:
		status.detail = ""
	if opened and room.rules.bots and elapsed % 35 == 0:
		tactics.infection(1, true)
		tactics.infection(0, false)

func spawn(f) -> bool:
	return respawn(f, f.life != 0 and bool(status.yellow & (1 << f.slot)))

func kit(f) -> bool:
	if f.team == 0:
		f.body.equip_fixed(1, true)
	else:
		f.body.equip_fixed(Guns.BLADE, false)
		f.body.hp = 200 if f.slot == alpha else 125
		# BLADE already multiplies standing speed by 1.08.
		f.body.movement_scale = 1.15 / 1.08
		if f.bot:
			room.bot_melee(f.slot)
	return true

func vulnerable(_f) -> bool:
	return opened and not done

func command(_f, cmd) -> void:
	if not opened:
		cmd.shoot = false

func death(victim, _attacker) -> void:
	if done:
		return
	if victim.team == 0:
		_convert(victim)
	victim.respawn = 2.0
	_count()

func leave(f, _member: Dictionary) -> void:
	if room.rules.bots:
		return
	status.yellow &= ~(1 << f.slot)
	status.melee = status.yellow
	status.frozen &= ~(1 << f.slot)
	if status.star == f.slot:
		status.star = -1
		alpha = -1
	_count(f.slot)
