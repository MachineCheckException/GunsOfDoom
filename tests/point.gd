extends "res://tests/short_modes.gd"
const Point = preload("res://logic/point_match.gd")
var mode: Point
var reds := []
var yellows := []
var changes := 0

func _start(id: int) -> void:
	begin(Rules.preset(id), 2)
	mode = room.variant
	reds.clear()
	yellows.clear()
	for f in room.fighters.values():
		(reds if f.team == 0 else yellows).append(f)
		f.body.position = Vector3(0, 60, 0)
	check(reds.size() == 3 and yellows.size() == 3 and not room.score_on_kill, "three per team, kills disabled")
	var goals := Point.Layout.objectives(room.layout.arena)
	for site in mode.sites:
		check(site.distance_to(goals.red) > 10 and site.distance_to(goals.yellow) > 10, "away from bases")
		check(Point.inside(site, site) and not Point.inside(site + Vector3.UP * 1.8, site), "vertical clearance")
		check(not Point.inside(site + Vector3.LEFT * 3.3, site), "outside radius")

func _advance(count: int) -> void:
	for i in count:
		room.tick += 1
		mode.before()
		mode.after()

func _snapshot() -> Dictionary:
	var parts := Packet.packets(room.state())
	check(parts.size() == 1, "fits room packet")
	var state := Packet.state(parts[0], room.host)
	check(state.has("objective") and state.objective.stage == mode.status.stage, "authoritative flags")
	return state

func _scoring() -> void:
	_start(Rules.POINT)
	var at := mode.sites.front() as Vector3
	reds[0].body.position = at
	reds[1].body.position = at
	_advance(69)
	check(room.scores == [0, 0], "no partial score")
	yellows[0].body.position = at
	_advance(70)
	check(room.scores == [0, 0] and _snapshot().objective.stage == 3, "contest freezes")
	yellows[0].body.hp = 0
	_advance(1)
	var state := _snapshot()
	check(room.scores == [1, 0] and state.objective.stage == 1, "no double or dead defence")
	for f in reds:
		check(state.objective.points[f.slot] == int(f in [reds[0], reds[1]]), "contribution")
	reds[1].body.position = at + Vector3.UP * 4
	reds[0].body.position = at + Vector3.FORWARD * 4
	yellows[1].body.position = at
	_advance(70)
	check(room.scores == [1, 1], "reversal")
	room.scores[1] = 89
	_advance(70)
	check(mode.done and mode.winner == 1, "first to 90")
	room.step(DT)
	check(room.phase == Rules.RESULTS and _snapshot().winner == 1, "results")

func _moving() -> void:
	_start(Rules.MOVING)
	for i in range(1, 4):
		var next := room.start_tick + Point.PERIOD * i
		room.tick = next - Point.PREVIEW - 2
		_advance(1)
		check(_snapshot().objective.marks.size() == 1, "preview not early")
		_advance(1)
		var marks: Array = _snapshot().objective.marks
		check(marks.size() == 2 and marks[0].is_equal_approx(mode.sites[(i - 1) % 3]) and marks[1].is_equal_approx(mode.sites[i % 3]), "preview five seconds")
		reds[0].body.position = marks[0]
		room.tick = next - 1
		_advance(1)
		check(mode.index == i % 3 and _snapshot().objective.stage == 0, "old point disabled")
		reds[0].body.position = marks[1]
		_advance(70)
		check(room.scores[0] == i, "next point awards")

func _time_limit() -> void:
	_start(Rules.POINT)
	room.tick = mode.stop_at - 1
	room.scores[1] = 4
	_advance(1)
	check(mode.winner == 1 and mode.done and not mode.overtime, "ordinary timeout")
	for contested in [true, false]:
		_start(Rules.POINT)
		room.tick = mode.stop_at - 1
		reds[0].body.position = mode.sites[0]
		yellows[0].body.position = mode.sites[0]
		_advance(1)
		check(mode.overtime and room._seconds == 20 and not mode.done, "extra 20")
		if contested:
			_advance(Point.EXTRA - 1)
			check(not mode.done, "contest until last tick")
			_advance(1)
			check(mode.done and mode.winner == -1, "hard stop and tie")
		else:
			yellows[0].body.position = Vector3(0, 60, 0)
			_advance(70)
			check(mode.done and mode.winner == 0, "resolved overtime")

func _battle() -> void:
	begin(Rules.preset(Rules.MOVING), 1)
	for i in 55 * Point.HZ:
		room.tick += 1
		room.step(DT)
	check(room.scores[0] + room.scores[1] > 0 and room.variant.index == 1, "bots find and take an actual point")

func _run() -> void:
	_scoring()
	_moving()
	_time_limit()
	_battle()
	if not failed:
		print("PASS control points checks=", checks, " bot seconds=", room.scores)
	quit(int(failed))
