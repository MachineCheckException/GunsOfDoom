extends RefCounted
## Physics input and local shot processing are real. The fixed-delay
## transport stays in memory, so it cannot measure Wi-Fi or glass latency.
const Loop = preload("res://tests/arena_loop.gd")
const Stats = preload("res://tests/frame_window.gd")
const PATTERNS := ["hold", "strafe", "aim", "three_fingers"]
const LENGTH := 34
var link := Loop.new()
var game: Loop.Run
var headless := false
var complete := false
var count := 0
var errors: Array[String] = []
var phase := -1
var action := -1
var pressed := 0
var before_shots := 0
var before_hits := 0
var shot_tick := -1
var hit_tick := -1
var flash_us := -1
var hit_us := -1
var left := false
var right := false
var ads := false
var swipe := Vector2.ZERO
var drift := 0
var samples: Array[Dictionary] = []
var flash := Stats.new()
var confirmation := Stats.new()

func setup(parent: Node, level: int, repetitions: int, virtual_frames: bool) -> void:
	headless = virtual_frames
	count = repetitions * PATTERNS.size()
	link.lag = 2
	link.setup(parent, level)
	game = link.game
	_check(game.mobile and not game.arena._peer, "isolated touch client")

func _check(ok: bool, message: String) -> void:
	if not ok:
		errors.append("%d %s" % [samples.size(), message])

func _start() -> void:
	action = samples.size() % PATTERNS.size()
	game.touch.release_all()
	link.new_life()
	_check(game.online and game.local_slot == 0 and game.runner.weapon == 1, "authoritative spawn")
	_check(game.runner.ammo() == 30, "fresh magazine")
	phase = 0
	before_shots = game.combat.shots
	before_hits = game.combat.hits
	shot_tick = -1
	hit_tick = -1
	flash_us = -1
	hit_us = -1
	right = false
	left = false
	ads = false
	swipe = Vector2.ZERO
	drift = 0
	if action in [1, 3]:
		link.press(0, game.touch.stick_home)
		link.drag(0, game.touch.stick_home + Vector2.RIGHT * 18)
	if action in [2, 3]:
		link.press(2, game.touch.aim_button)
	pressed = Time.get_ticks_usec()
	link.press(1, game.touch.fire)

func tick() -> void:
	if complete or phase < 0 or phase >= LENGTH:
		return
	phase += 1
	if action in [1,3] and phase == 5:
		link.drag(0, game.touch.stick_home + Vector2.LEFT * 18)
	if action == 3 and phase in [4,8]:
		link.drag(1, game.touch.fire + Vector2.RIGHT * (3 if phase == 4 else 0))
	if phase == 17:
		link.press(1, game.touch.fire, false)
		if action in [1,3]:
			link.press(0, game.touch.stick_home, false)
		if action in [2,3]:
			link.press(2, game.touch.aim_button, false)
	var cmd := link.step()
	right = right or cmd.move.y > .05
	left = left or cmd.move.y < -.05
	ads = ads or game.runner.aim_blend >= .99
	if action == 3:
		if phase == 4:
			swipe.x = cmd.look.x
		elif phase == 8:
			swipe.y = cmd.look.x
		elif not cmd.look.is_zero_approx():
			drift += 1
	if phase >= 18:
		_check(not cmd.shoot and cmd.move.is_zero_approx(), "input held after release")
	if shot_tick < 0 and game.combat.shots > before_shots:
		shot_tick = phase
	if hit_tick < 0 and game.combat.hits > before_hits:
		hit_tick = phase

func frame(now: int) -> void:
	if complete:
		return
	if phase < 0:
		_start()
		return
	if flash_us < 0 and shot_tick > 0 and game.combat.shots == before_shots + 1 and game.hands._bursts[0].is_visible_in_tree():
		flash_us = now - pressed
	if hit_us < 0 and hit_tick > 0 and game.hit_time > 0:
		hit_us = now - pressed
	if phase < LENGTH:
		return
	_check(shot_tick == 1 and hit_tick == 1 + 2*link.lag, "shot/hit ticks %d/%d" % [shot_tick, hit_tick])
	_check(game.combat.shots - before_shots == 2, "fire cadence")
	_check(action not in [1,3] or (left and right), "reverse direction")
	_check(action not in [2,3] or ads, "aim")
	_check(action != 3 or (swipe.x > 0 and swipe.y < 0 and drift == 0), "swipe response")
	_check(flash_us >= 0 and hit_us >= flash_us, "missing local or confirmed effect")
	_check(link.shooter.body.ammo() == game.runner.ammo(), "predicted magazine")
	var row := {"pattern": PATTERNS[action], "shot_tick": shot_tick, "hit_tick": hit_tick,
		"ammo": game.runner.ammo(), "swipe_turn": [swipe.x,swipe.y], "drift_ticks": drift}
	if not headless:
		row.flash_us = flash_us
		row.hit_us = hit_us
		if flash_us >= 0:
			flash.add(flash_us)
		if hit_us >= 0:
			confirmation.add(hit_us)
	samples.append(row)
	if samples.size() >= count:
		complete = true
		game.touch.release_all()
	else:
		_start()

func _times(window: Stats) -> Dictionary:
	var r := window.report()
	if r.is_empty():
		return {}
	return {"samples": r.frames, "median_ms": r.median_ms, "p95_ms": r.p95_ms, "max_ms": r.longest_ms[0]}

func result() -> Dictionary:
	return {"actions": samples, "errors": errors, "one_way_ticks": link.lag, "flash": _times(flash),
		"confirmation": _times(confirmation)}

func dispose() -> void:
	link.dispose()
	game = null
