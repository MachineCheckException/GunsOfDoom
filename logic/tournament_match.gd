extends "res://logic/match_variant.gd"
## One live pair per room. Other seats keep their normal connection and
## their own totals, but have no active life until their next fixture.
const Draw = preload("res://logic/tournament_bracket.gd")
enum Phase { READY, PLAY, EXTRA, BREAK, WAIT, RESUME, END }
const READY := 3 * HZ
const PLAY := 30 * HZ
const EXTRA := 10 * HZ
const BREAK := 4 * HZ
const RESUME := 2 * HZ
var bracket := Draw.new()
var pair: Array[int] = []
var _present := 0
var _flip := 0
var _saved_stage := Phase.READY
var _saved_time := 0
var _saved_detail := ""

func begin() -> void:
	custom_clock = true
	custom_score = true
	own_departures = true
	var slots: Array[int] = []
	for member in room.members.values():
		slots.append(member.slot)
		_present |= 1 << member.slot
	bracket.draw(slots, room._rng)
	pair = bracket.active()
	status = {"stage": Phase.READY, "out": _inactive_mask(), "frozen": _present,
			"progress": 0, "total": 0, "points": {}, "detail": "", "title": ""}

func _inactive_mask() -> int:
	return _present & ~((1 << pair[0]) | (1 << pair[1]))

func spawn(f) -> bool:
	f.team = -1
	f.body.world_mask(Layout.mask(room.layout.arena))
	var side := pair.find(f.slot)
	var point := 0
	if side >= 0:
		# Opposite screened exits. The second game of the final and every
		# replay swap ends, including when a seat returned with a new peer.
		point = (side ^ _flip) * (room.layout.team_spawn_count() >> 1)
	room._start_life(f, point, room.layout.feet(point), room.layout.yaw(point))
	if side < 0:
		f.eliminated = true
		f.body.hp = 0
	return true

func joined() -> void:
	_prepare(false)

func _phase(next: int, duration: int, detail: String) -> void:
	if status.frozen and next in [Phase.PLAY, Phase.EXTRA]:
		# A final packet from the pause can arrive immediately before this
		# tick. Consume it without simulating its trigger after the restart.
		for f in room.fighters.values():
			if not f.queue.is_empty():
				f.ack = f.queue.back().seq
				f.queue.clear()
	status.stage = next
	status.until = room.tick + duration if duration else 0
	status.detail = detail
	status.frozen = 0 if next in [Phase.PLAY, Phase.EXTRA] else _present
	room._seconds = ceili(float(duration)/HZ)
	room._invalidate_contacts()

func _ranking() -> void:
	# Attribution in the table is by stage reached, not by kills. A bye
	# cannot put an undefeated finalist behind someone who has been beaten.
	var scores := {}
	for i in bracket.games.size():
		var game := bracket.games[i]
		var remaining := bracket.games.size() - i
		var tier := 2 if remaining == 1 else (1 if remaining <= 3 else 0)
		for slot: int in [game.first, game.second]:
			if slot >= 0 and not (bracket.gone & (1 << slot)):
				scores[slot] = tier
		if i == bracket.games.size()-1:
			if scores.has(game.first):
				scores[game.first] += game.left
			if scores.has(game.second):
				scores[game.second] += game.right
	if bracket.winner() >= 0:
		scores[bracket.winner()] = 4
	status.points = scores

func _prepare(restart: bool) -> void:
	pair = bracket.active()
	status.out = _inactive_mask()
	status.progress = 0
	status.total = 0
	if restart:
		for f in room.fighters.values():
			if f.slot in pair or not f.eliminated:
				room._spawn(f)
	_ranking()
	var row := bracket.games[bracket.index]
	status.title = "Финал  %d : %d" % [row.left,row.right] if bracket.final() \
			else ("Полуфинал" if bracket.index >= bracket.games.size()-3 else "1/4 финала")
	_phase(Phase.READY, READY, "На старт  ·  одна жизнь")
	if _away():
		_pause()
	publish()

func _away() -> bool:
	if room.reservations.is_empty():
		return false
	for peer in room.reservations:
		if room.members[peer].slot in pair:
			return true
	return false

func _pause() -> void:
	if status.stage not in [Phase.READY, Phase.PLAY, Phase.EXTRA, Phase.RESUME]:
		return
	if status.stage != Phase.RESUME:
		_saved_stage = status.stage
		_saved_time = maxi(1, status.until-room.tick)
		_saved_detail = status.detail
	_phase(Phase.WAIT, 0, "Пауза  ·  ждём возврата игрока")

func disconnected(f) -> void:
	if f.id < 0 and f.slot in pair:
		_pause()

func leave(f, member: Dictionary) -> void:
	var active: bool = f.slot in pair
	if not bracket.depart(f.slot, member.name):
		return
	_present &= ~(1 << f.slot)
	status.out &= _present
	status.frozen &= _present
	if bracket.finished():
		_complete()
	elif active and status.stage != Phase.BREAK:
		_intermission("Техническая победа  ·  " + name_of(pair[1-pair.find(f.slot)]), false)
	else:
		_ranking()

func vulnerable(f) -> bool:
	return status.stage in [Phase.PLAY, Phase.EXTRA] and f.slot in pair and not f.eliminated

func death(victim, _attacker) -> void:
	victim.eliminated = true
	victim.respawn = 0
	status.out |= 1 << victim.slot
	if victim.slot in pair and status.stage in [Phase.PLAY, Phase.EXTRA]:
		_score(pair[1-pair.find(victim.slot)], "Победа")

func struck(attacker, victim, _amount: int) -> void:
	# Lethal hits still go through the ordinary kill/death ledger.
	if status.stage == Phase.EXTRA and victim.body.hp > 0 and attacker.slot in pair:
		_score(attacker.slot, "Первое попадание")

func _complete() -> void:
	_ranking()
	var champion := bracket.winner()
	status.title = "Турнир окончен"
	_phase(Phase.END, 0, "")
	finish(champion, "Чемпион  ·  " + name_of(champion) if champion >= 0 else "Все претенденты вышли")

func _score(who: int, reason: String) -> void:
	var current := bracket.index
	if not bracket.score(who):
		return
	if bracket.finished():
		_complete()
		return
	_intermission(reason + "  ·  " + name_of(who), bracket.index == current)

func _intermission(reason: String, swap: bool) -> void:
	_flip = 1 - _flip if swap else 0
	_ranking()
	status.title = "Итог дуэли"
	_phase(Phase.BREAK, BREAK, reason)
	publish()

func before() -> void:
	if status.stage == Phase.WAIT:
		if not _away():
			_phase(Phase.RESUME, RESUME, "Игра продолжится")
			publish()
		return
	room._seconds = maxi(0, ceili(float(status.until - room.tick)/HZ))
	if room.tick < status.until:
		return
	match status.stage:
		Phase.RESUME:
			_phase(_saved_stage, _saved_time, _saved_detail)
		Phase.BREAK:
			_prepare(true)
			return
		Phase.READY:
			_phase(Phase.PLAY, PLAY, "По времени  ·  у кого больше здоровья")
		Phase.PLAY:
			var first: int = by_slot(pair[0]).body.hp
			var second: int = by_slot(pair[1]).body.hp
			if first != second:
				_score(pair[0] if first > second else pair[1], "Победа по здоровью")
				return
			_phase(Phase.EXTRA, EXTRA, "До первого попадания")
		Phase.EXTRA:
			_intermission("Ничья  ·  переигровка со сменой сторон", true)
			return
	publish()
