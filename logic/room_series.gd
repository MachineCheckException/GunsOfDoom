extends RefCounted
## Server-side evening record. Member numbers survive a reconnect, but can
## be re-used after a real departure. Never carry votes or wins to a new owner.
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const ROTATE := 4
const POLL_SECONDS := 15
var _target := 0
var _mode := Rules.TEAMS
var _played := 0
var _red := 0
var _yellow := 0
var _wins: Dictionary[int, int] = {}
var _order: Array[int] = []
var _changed := false
var _finished := false
var _training := false
var _history: Dictionary[int, int] = {}
var _arenas: Array[int] = []
var _ballots: Dictionary[int, int] = {}
var _seconds := 0
var _deadline := 0

func _reset() -> void:
	_played = 0
	_red = 0
	_yellow = 0
	_wins.clear()
	_order.clear()
	_changed = false
	_finished = false

func configure(rules: Dictionary) -> void:
	_training = Rules.training(rules)
	if _training:
		return
	var target: int = rules.get("series", 0)
	if _target != target or _mode != rules.mode:
		_reset()
		_target = target
		_mode = rules.mode

func roster_changed(departed := 0, live := false) -> void:
	if departed:
		_ballots.erase(departed)
		_wins.erase(departed)
		var at := _order.find(departed)
		if at >= 0:
			_order[at] = 0
	if _target and not _finished and (_played > 0 or live):
		_changed = true

func decision(keep: bool) -> String:
	if not _changed or _training or voting():
		return "Нет решения по серии"
	if keep:
		_changed = false
	else:
		_reset()
	return ""

func start_hint(count: int) -> String:
	if voting():
		return "Идёт выбор карты"
	if _training:
		return ""
	if _changed:
		return "Ведущий решает, продолжать ли серию"
	if _target == ROTATE and count != 4:
		return "Для смены пар нужны четверо"
	return ""

func begin(members: Dictionary) -> void:
	if _training:
		return
	if _finished:
		_reset()
	if _target != ROTATE:
		return
	# Fix A, then play AB/CD, AC/BD, AD/BC. A replacement takes the
	# vacated position, even when the new connection number sorts first.
	var ids: Array[int] = []
	for member: Dictionary in members.values():
		ids.append(member.id)
	ids.sort()
	for id: int in ids:
		if id not in _order:
			var empty := _order.find(0)
			if empty < 0:
				_order.append(id)
			else:
				_order[empty] = id
	var red := [_order[0], _order[_played + 1]]
	var next := [0, Wire.TEAM_SIZE]
	for member: Dictionary in members.values():
		var side := 0 if member.id in red else 1
		member.slot = next[side]
		next[side] += 1

func swap_sides(members: Dictionary) -> void:
	for member: Dictionary in members.values():
		member.slot = (member.slot + Wire.TEAM_SIZE) % (2 * Wire.TEAM_SIZE)
	# Scores on the wire use the current colours. Keep wins with the people
	# who earned them, including when a match has ended in a draw.
	if not _training and _target in [2, 3] and _mode == Rules.TEAMS:
		var red := _red
		_red = _yellow
		_yellow = red

func record(arena: int, winner: int, members: Dictionary) -> void:
	_history[arena] = _history.get(arena, 0) + 1
	if _training or not _target or _finished:
		return
	_played += 1
	if _mode == Rules.TEAMS:
		_red += int(winner == 0)
		_yellow += int(winner == 1)
	if _mode == Rules.FFA or _target == ROTATE:
		for member: Dictionary in members.values():
			var side: int = member.slot if _mode == Rules.FFA else Wire.side(member.slot)
			if side == winner:
				_wins[member.id] = _wins.get(member.id, 0) + 1
	if _target == ROTATE:
		_finished = _played == 3
	elif _mode == Rules.FFA:
		_finished = _target in _wins.values()
	else:
		_finished = maxi(_red, _yellow) >= _target
	if _finished:
		_changed = false

func voting() -> bool:
	return not _arenas.is_empty()

func _prefer(a: int, b: int) -> bool:
	var a_count: int = _history.get(a, 0)
	var b_count: int = _history.get(b, 0)
	return a_count < b_count if a_count != b_count else a < b

func open_poll(rules: Dictionary, tick: int) -> String:
	if voting() or (_changed and not _training):
		return "Сначала завершите текущий выбор"
	var choices := Rules.poll_arenas(rules)
	if choices.size() < 3:
		return "Нет двух других карт для этого состава"
	var current := Rules.arena(rules)
	choices.erase(current)
	choices.sort_custom(_prefer)
	_arenas = [current, choices[0], choices[1]]
	_ballots.clear()
	_seconds = POLL_SECONDS
	_deadline = tick + int(Wire.HZ) * POLL_SECONDS
	return ""

func vote(id: int, arena: int, tick: int) -> String:
	if not voting() or tick >= _deadline:
		return "Голосование закрыто"
	if arena not in _arenas:
		return "Выберите предложенную карту"
	_ballots[id] = arena
	return ""

func _totals() -> Array[int]:
	var totals: Array[int] = [0, 0, 0]
	for arena: int in _ballots.values():
		totals[_arenas.find(arena)] += 1
	return totals

# Return the selected arena on the last tick, -1 when only the countdown
# changes and -2 when the low-rate room snapshot needs no update.
func step(tick: int) -> int:
	if not voting():
		return -2
	if tick < _deadline:
		var left := ceili((_deadline - tick) / Wire.HZ)
		if left == _seconds:
			return -2
		_seconds = left
		return -1
	var counts := _totals()
	var best := 0
	if not _ballots.is_empty():
		for i in [1, 2]:
			if counts[i] > counts[best] or (counts[i] == counts[best] and _prefer(_arenas[i], _arenas[best])):
				best = i
	var result := _arenas[best]
	_arenas.clear()
	_ballots.clear()
	_seconds = 0
	return result

func add_snapshot(state: Dictionary) -> void:
	if not _training and _target:
		state.series = {"played": _played, "red": _red, "yellow": _yellow, "wins": _wins.duplicate(),
				"changed": _changed, "finished": _finished}
	if voting():
		state.poll = {"seconds": _seconds, "arenas": _arenas.duplicate(), "votes": _totals(),
				"ballots": _ballots.duplicate()}
