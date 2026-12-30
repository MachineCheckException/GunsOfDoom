extends SceneTree
const History = preload("res://logic/frag_history.gd")
const T := History.WINDOW
const LAST := History.Wire.TEAM_SLOTS - 1
var history := History.new()
var checks := 0
var failed := false

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL frag history ", why)

func _frag(tick: int, victim: int, killer := 0, id := 7) -> Dictionary:
	return history.record(tick, victim, killer, 1, 0, id)

func _initialize() -> void:
	_check(_frag(3, LAST).streak == 1, "first")
	_check(_frag(3, LAST).is_empty() and _frag(1, 2).is_empty(), "duplicate and older")
	_check(_frag(3 + T, 2).rapid == 2, "inclusive 4 s")
	var triple := _frag(3 + T, 3)
	_check(triple.rapid == 3 and triple.streak == 3 and History.awards(triple).size() == 2, "triple plus streak")
	_check(_frag(3 + T, 4).rapid == 0, "no repeated triple")
	var fifth := _frag(4 + T, 5)
	_check(fifth.streak == 5 and fifth.rapid == 0 and History.awards(fifth).size() == 1, "fifth")
	_check(_frag(4 + 2*T, 4).rapid == 2, "rolling four-second window")
	_check(_frag(5 + 3*T, 3).rapid == 0, "over four seconds")
	for i in range(8, 12):
		var hit := _frag(i * T + i, 2)
		_check(hit.rapid == 0 and hit.streak == i and History.awards(hit).size() == int(i == 10), "milestone %d" % i)
	_check(not _frag(12*T, 0, LAST).is_empty(), "killed by rival")
	_check(_frag(12*T + 1, LAST).streak == 1, "ordinary death clears streak")
	_check(history.record(12*T + 2, 0, -1, 0, 0, 0).streak == 0, "fall has no attacker")
	_check(_frag(12*T + 3, 2).streak == 1, "fall clears streak")
	_check(_frag(12*T + 4, 3, 0, 8).streak == 1, "slot changes hands")
	for bad in [[0, 0, 1, 0], [1, LAST + 1, 1, 0], [-1, 1, 1, 0], [1, -2, 1, 0], [1, -1, 1, 0],
			[1, 2, 1, 3], [1, 2, 0, 0], [1, 2, 255, 0], [LAST + 1, 0, 1, 0]]:
		_check(history.record(20*T, bad[0], bad[1], bad[2], bad[3], 8).is_empty(), "invalid event")
	_check(_frag(12*T + 5, 5, 0, 8).streak == 2, "invalid future event cannot advance clock")
	history.reset()
	for victim in range(1, LAST + 1):
		var hit := _frag(0, victim)
		_check(hit.streak == victim and history._chains[0].recent.size() <= 4, "bounded simultaneous list")
	if not failed:
		print("PASS frag history ", checks, " checks")
	quit(int(failed))
