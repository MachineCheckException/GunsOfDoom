extends "res://logic/team_tactics.gd"
## Orders consume the exact same projection as a teammate's HUD. There is
## no query for an opponent's identity, feet, destination or choice of exit.
const Plan = preload("res://logic/escape_plan.gd")
var _side_next := [-1, -1]
var _checked: Dictionary[int, Vector3] = {}
var _runner := [-1, -1]
var _gate := [-1, -1]

func _choose(runner: Match.Fighter) -> int:
	var side := runner.team
	var a := _cost(runner, _goals.a)
	var b := _cost(runner, _goals.b)
	var result: int = _side_next[side]
	if result < 0:
		result = _room._rng.randi_range(0, 1)
	# At the middle, alternate the plan after an interception. On a
	# recovery deep inside a flank, keep the already-earned shortcut.
	if _room.start_tick + 300 * Match.Wire.HZ - _room.tick <= 12 * Match.Wire.HZ:
		result = 0 if a + Plan.SECONDS[0] * 5 < b + Plan.SECONDS[1] * 5 else 1
	elif absf(a - b) >= 10 or minf(a,b) < 8:
		result = 0 if a < b else 1
	_side_next[side] = 1 - result
	return result

func _guide(squad: Array[Match.Fighter], runner: Match.Fighter, site: int) -> void:
	var side := runner.team
	if runner.bot:
		squad.erase(runner)
		if _runner[side] != runner.slot:
			_gate[side] = _choose(runner)
			_runner[side] = runner.slot
		if site >= 0:
			_gate[side] = site
		var goal: Vector3 = _goals.a if _gate[side] == 0 else _goals.b
		_tell(runner, goal, &"carry", DIRECT, _view(runner, goal, _goals.center))
	for ally in squad:
		if site >= 0:
			var pad: Vector3 = _goals.a if site == 0 else _goals.b
			var post := _post(ally, pad, 1, 1.55)
			_tell(ally, post, &"hold", DUTY, _view(ally, post, _base(1 - side)))
		else:
			_tell(ally, runner.body.position, &"escort", DUTY, _base(1 - side), true)

func _intercept(squad: Array[Match.Fighter], known: Vector3, site: int) -> void:
	if site >= 0:
		# Physically enter the public ring to stop the timer. Chase alone
		# can keep a defender firing from outside until the timer runs out.
		var pad: Vector3 = _goals.a if site == 0 else _goals.b
		for i in squad.size():
			var f := squad[i]
			_tell(f, _post(f, pad, i, .6), &"carry", DIRECT, _view(f, pad, _goals.center))
		return
	var preferred: Vector3 = _goals.a if known.distance_to(_goals.a) < known.distance_to(_goals.b) else _goals.b
	for i in squad.size():
		var f := squad[i]
		if f.body.position.distance_squared_to(known) <= 4:
			_checked[f.slot] = known
		var searched: bool = _checked.get(squad[0].slot, Vector3.INF) == known
		var point := known if i == 0 and not searched else preferred
		if i == 1 and searched:
			point = _goals.a if preferred == _goals.b else _goals.b
		_tell(f, point, &"attack", DUTY, _view(f, point, known))

func escape(side: int, state: Dictionary) -> void:
	var squad := _squad(side)
	if squad.is_empty():
		return
	var site := Plan.site(state.stage)
	var runner := _ally(side, state.carrier) if state.carrier >= 0 else null
	if runner:
		_guide(squad, runner, site)
		return
	_runner[side] = -1
	var known: Vector3 = state.marks[0]
	if site >= 0 or state.stage == Plan.TRANSIT:
		_intercept(squad, known, site)
		return
	for f in squad:
		_checked.erase(f.slot)
	var leader := _lead(squad, &"case", known)
	if leader:
		squad.erase(leader)
		_tell(leader, known, &"carry", DIRECT, _base(1-side))
	for helper in squad:
		var post := _cover(helper, known, _base(1-side), 2.4)
		_tell(helper, post, &"hold", DUTY, _view(helper, post, _base(1-side)))
