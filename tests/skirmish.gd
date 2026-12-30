extends SceneTree
const Clip = preload("res://logic/skirmish.gd")
const SLOTS := Clip.Wire.TEAM_SLOTS
var plane := Clip.Layout.new()
var recorder := Clip.new()
var live := {"phase": Clip.Rules.LIVE, "round_id": 5, "start_tick": 80}
var result := {"phase": Clip.Rules.RESULTS, "round_id": 5, "start_tick": 80}
var event := {"tick": 310, "attacker": 0, "victim": 59, "killer": {"name": "Лев"},
		"down": {"name": "Берег"}, "mine": true, "zone": 1, "weapon": 1}
var states: Array[Dictionary] = []
var failed := false
var checks := 0

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL skirmish ", message)

func _frames(start: int, end: int) -> void:
	for tick in range(start, end + 1, 2):
		states[0].tick = tick
		states[0].position.x = tick * 0.02
		recorder.sample(states)

func _shoot(at: int, slot := 0, gun := 1) -> void:
	recorder.shot(at, slot, states[slot].position, PackedVector3Array([states[59].position]), gun)

func _reset() -> void:
	recorder.reset()
	recorder.update(live)
	states[0].life = 1

func _initialize() -> void:
	for i in SLOTS:
		states.append({"tick": 0, "slot": i, "hp": 100, "life": i + 1,
				"position": Vector3(i * 0.5, 1, -30), "yaw": 0.18})
	_frames(80, 310)
	_check(recorder._frames.is_empty(), "ignore non-room poses")
	_reset()
	_frames(10, 78)
	_check(recorder._frames.is_empty(), "ignore previous round")
	_frames(80, 288)
	_shoot(310)
	recorder.record(event, plane, 0)
	_check(recorder._clip.is_empty(), "missing final poses")
	_frames(306, 310)
	recorder.record(event, plane, 0)
	_check(recorder._clip.is_empty(), "gap before final pose")
	_reset()
	_frames(80, 284)
	states[0].life = 90
	_frames(286, 310)
	_shoot(308)
	recorder.record(event, plane, 2)
	_check(recorder._clip.is_empty(), "other participants are not recorded")
	recorder.record(event, plane, 0)
	_check(recorder._clip.is_empty(), "do not interpolate across lives")
	_reset()
	_frames(80, 310)
	recorder.record(event, plane, 0)
	_check(recorder._clip.is_empty(), "no final shot")
	_shoot(302, 59)
	_shoot(304, 21)
	_shoot(305, 0, 4)
	recorder.record(event, plane, 0)
	_check(recorder._clip.is_empty(), "no inferred shot from another weapon")
	_shoot(308)
	recorder.record(event, plane, 0)
	_check(recorder.available(result).is_empty() and recorder.available(live).is_empty(), "no early access")
	recorder.update(result)
	_check(recorder.available(live).is_empty() and recorder.available({"phase": result.phase, "round_id": 1}).is_empty(), "round and phase")
	var clip := recorder.available(result)
	_check(not clip.is_empty() and clip.local == 0 and clip.end == event.tick and clip.map == Clip.PLAN, "post-match clip")
	if failed:
		plane.free()
		quit(1)
		return
	_check(clip.shots.size() == 3 and clip.shots[0].tick == event.tick, "only these players' shots")
	_check(clip.tracks.size() == 2 and clip.tracks[0].size() == clip.ticks.size() and clip.ticks.size() >= 30, "bounded tracks")
	_check(clip.start >= event.tick - Clip.WINDOW and clip.end - clip.start > 195, "last three seconds")
	_check(recorder._frames.is_empty() and recorder._volleys.is_empty(), "release third-party poses")
	recorder.update({"phase": Clip.Rules.COUNTDOWN})
	_check(recorder._clip.is_empty(), "discard old data")
	_reset()
	plane.arena = Clip.Layout.TERMINAL
	plane.overview = load("res://art/terminal/overview.res")
	_frames(80, 304)
	states[59].hp = 0
	_frames(306, 314)
	_shoot(312)
	recorder.record(event, plane, 59)
	recorder.update(result)
	clip = recorder.available(result)
	_check(clip.get("map") == plane.overview and clip.get("local") == 1, "custom map and reordered packets")
	_check(clip.tracks[0][0].x > 0.5, "custom UV mapping")
	_reset()
	states[59].hp = 100
	_frames(80, 310)
	var rays := PackedVector3Array()
	for i in Clip.Wire.Ballistics.SCATTER_PELLETS:
		rays.append(Vector3(29, 1, -30 + i * 0.06))
	recorder.shot(309, 0, states[0].position, rays, 2)
	event.weapon = 2
	recorder.record(event, plane, 0)
	_check(recorder._clip.shots[0].ends.size() == rays.size(), "pellets kept together")
	for i in Clip.MAX_SHOTS:
		_shoot(310 + i)
	_check(recorder._volleys[0].pellets.is_empty(), "overwriting a volley frees its rays")
	_reset()
	var baseline := OS.get_static_memory_usage()
	var start := Time.get_ticks_usec()
	_frames(80, 7080)
	var micros := Time.get_ticks_usec() - start
	var buffer := OS.get_static_memory_usage() - baseline
	_check(recorder._frames.size() == Clip.MAX_FRAMES, "bounded pose ring")
	for i in SLOTS:
		for tick in range(6960, 7090):
			_shoot(tick, i)
		_check(recorder._volleys[i].count == Clip.MAX_SHOTS, "bounded slot %d" % i)
	var total := OS.get_static_memory_usage() - baseline
	print("REPLAY 60 slots, 3501 snapshots, elapsed ", micros, " us, frame memory ", buffer,
			" B, with ", SLOTS * Clip.MAX_SHOTS, " one-ray volleys ", total, " B")
	recorder.reset()
	plane.free()
	if not failed:
		print("PASS skirmish ", checks, " checks")
	quit(int(failed))
