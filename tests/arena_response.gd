extends SceneTree
## Time to first displayed muzzle flash and first confirmed hit. Synthetic
## touches are sent immediately after a draw. Delay is injected separately
## on the input packet and the server reply. Headless checks count ticks.
const Loop = preload("res://tests/arena_loop.gd")
const Stats = preload("res://tests/frame_window.gd")
const PATTERNS := ["hold", "strafe", "aim", "three"]
var link := Loop.new()
var game: Loop.Run
var headless := DisplayServer.get_name() == "headless"
var manual := "--manual-draw" in OS.get_cmdline_user_args()
var level := 0
var repeats := 4
var failures := 0
var phase := -1
var trial := 0
var gesture := 0
var pressed := 0
var started := 0
var shot_baseline := 0
var hit_baseline := 0
var flash_tick := -1
var hit_tick := -1
var local := -1
var confirmed := -1
var moved := false
var reversed := false
var scoped := false
var record := []
var client := Stats.new()
var receipt := Stats.new()
var output := ""
var last_frame := 0

func _option(key: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback

func _initialize() -> void:
	var tier := _option("--tier", "low")
	level = 0 if tier == "low" else 2
	repeats = clampi(int(_option("--samples", "4")), 1, 50)
	link.lag = clampi(int(_option("--delay", "2")), 0, 6)
	output = _option("--report", "")
	if "--touch" not in OS.get_cmdline_user_args() or tier not in ["low", "high"]:
		printerr("FAIL use -- --touch --tier low|high")
		quit(2)
		return
	_prepare.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("FAIL response ", PATTERNS[gesture], " ", why)

func _prepare() -> void:
	link.setup(root, level)
	game = link.game
	await physics_frame
	if not headless:
		Engine.max_fps = 60
		if not manual:
			RenderingServer.frame_post_draw.connect(_draw)
	last_frame = Time.get_ticks_usec()
	started = last_frame

func _begin() -> void:
	gesture = trial % PATTERNS.size()
	link.new_life()
	_check(game.online and game.local_slot == 0 and game.runner.weapon == 1 and not game.arena._peer, "join")
	_check(game.runner.ammo() == 30, "magazine")
	phase = 0
	shot_baseline = game.combat.shots
	hit_baseline = game.combat.hits
	flash_tick = -1
	hit_tick = -1
	local = -1
	confirmed = -1
	moved = false
	reversed = false
	scoped = false
	if gesture in [1, 3]:
		link.press(0, game.touch.stick_home)
		link.drag(0, game.touch.stick_home + Vector2.RIGHT * 18)
	if gesture in [2, 3]:
		link.press(2, game.touch.aim_button)
	pressed = Time.get_ticks_usec()
	link.press(1, game.touch.fire)

func _physics_process(_dt: float) -> bool:
	if phase < 0 or phase >= 34:
		return false
	phase += 1
	if gesture in [1, 3] and phase == 5:
		link.drag(0, game.touch.stick_home + Vector2.LEFT * 18)
	if gesture == 3 and phase in [4, 8]:
		link.drag(1, game.touch.fire + Vector2.RIGHT * (3 if phase == 4 else 0))
	if phase == 17:
		link.press(1, game.touch.fire, false)
		if gesture in [1, 3]:
			link.press(0, game.touch.stick_home, false)
		if gesture in [2, 3]:
			link.press(2, game.touch.aim_button, false)
	var cmd := link.step()
	moved = moved or cmd.move.y > .05
	reversed = reversed or cmd.move.y < -.05
	scoped = scoped or game.runner.aim_blend >= .99
	if flash_tick < 0 and game.combat.shots > shot_baseline:
		flash_tick = phase
	if hit_tick < 0 and game.combat.hits > hit_baseline:
		hit_tick = phase
	return false

func _process(delta: float) -> bool:
	if not started:
		return false
	if headless or manual:
		if not headless:
			RenderingServer.force_draw(false, delta)
		_draw()
	elif Time.get_ticks_usec() - last_frame > 15000000:
		printerr("FAIL no rendered frames")
		quit(1)
	return false

func _draw() -> void:
	last_frame = Time.get_ticks_usec()
	if phase < 0:
		_begin()
		return
	if local < 0 and flash_tick > 0 and game.hands._bursts[0].is_visible_in_tree():
		local = last_frame - pressed
	if confirmed < 0 and hit_tick > 0 and game.hit_time > 0:
		confirmed = last_frame - pressed
	if phase < 34:
		return
	_check(flash_tick == 1 and hit_tick == 1 + 2 * link.lag, "unexpected ticks %d/%d" % [flash_tick, hit_tick])
	_check(game.combat.shots - shot_baseline == 2, "held fire cadence")
	_check(gesture not in [1, 3] or (moved and reversed), "strafe")
	_check(gesture not in [2, 3] or scoped, "sights")
	_check(local >= 0 and confirmed >= local, "missing feedback")
	_check(link.shooter.body.ammo() == game.runner.ammo(), "prediction")
	var row := {"gesture": PATTERNS[gesture], "local_tick": flash_tick, "hit_tick": hit_tick}
	if not headless:
		row.flash_us = local
		row.hit_us = confirmed
		client.add(local)
		receipt.add(confirmed)
	record.append(row)
	trial += 1
	if trial == PATTERNS.size() * repeats:
		_finish()
	else:
		_begin()

func _summary(times: Stats) -> Dictionary:
	if headless:
		return {}
	var stats := times.report()
	return {"count": stats.frames, "median_ms": stats.median_ms,
		"p95_ms": stats.p95_ms, "longest_ms": stats.longest_ms}

func _finish() -> void:
	var result := {"headless": headless, "tier": level, "one_way_ticks": link.lag, "samples": record,
		"flash": _summary(client), "hit": _summary(receipt), "errors": failures}
	if not output.is_empty():
		var file := FileAccess.open(output, FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(result, "  ") + "\n")
			file.close()
		else:
			_check(false, "write report")
	if not headless:
		print("RESPONSE flash ", _summary(client), " hit ", _summary(receipt))
	print("FAIL " if failures else "PASS ", "response holds=", trial, " tier=", level, " one-way ticks=", link.lag,
			" flash/hit ticks=", flash_tick, "/", hit_tick)
	started = 0
	link.dispose()
	quit(1 if failures else 0)
