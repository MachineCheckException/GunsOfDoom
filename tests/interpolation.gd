extends SceneTree
## Replay an identical sequence of server states at several render rates.
## Run with -- --bench to measure a revision without applying regression limits.
const Rival = preload("res://logic/rival.gd")
const HZ := 70.0
const SPEED := 6.0
const BASE := 42000
const LAG := [0, 1, 0, 3, 0, 1, 4, 1, 0, 2, 0, 1, 2, 1, 3, 0, 0, 1, 1]
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL interpolation: ", label)
		failed = true

func _runner(tick: int, slot := 1) -> Dictionary:
	return {"tick": BASE + tick, "slot": slot, "team": int(slot >= 5), "life": 1,
		"position": Vector3.RIGHT * (tick * SPEED / HZ), "velocity": Vector3.RIGHT * SPEED,
		"grounded": true, "crouched": false, "yaw": 0.0, "pitch": 0.0, "weapon": 1, "hp": 100}

func _replay(fps: int, jitter: bool, bench: bool) -> void:
	var actor := Rival.new()
	root.add_child(actor)
	var next := 0
	var last := 0.0
	var squared := 0.0
	var latency := 0.0
	var stalls := 0
	var peak := 0.0
	var count := 0
	for frame in fps * 20:
		var now := frame * HZ / fps
		# Ordered delivery. Several packets can drain on the same frame.
		# Lose one packet every 17 snapshots and two in a row every 47.
		while next * 2 + (LAG[next % LAG.size()] if jitter else 0) <= now:
			if not jitter or (next % 17 != 8 and next % 47 not in [31, 32]):
				actor.sync(_runner(next * 2))
			next += 1
		actor._process(1.0 / fps)
		var speed := (actor.position.x - last) * fps
		last = actor.position.x
		if frame < fps: # Exclude initial buffer fill.
			continue
		count += 1
		squared += (speed - SPEED) * (speed - SPEED)
		peak = maxf(peak, absf(speed - SPEED))
		stalls += int(speed < 0.05)
		latency += now - last / SPEED * HZ
	var rms := sqrt(squared / count)
	var age := latency / count
	print("%s %d Hz: RMS %.4f m/s, peak error %.4f m/s, stalls %d/%d, mean age %.3f ticks" %
		["jitter" if jitter else "clean", fps, rms, peak, stalls, count, age])
	if not bench:
		_check(rms < (0.85 if jitter else 0.12), "speed stability at %d Hz" % fps)
		_check(stalls < count * 0.005, "repeated positions at %d Hz" % fps)
		_check(age >= 2.8 and age < (5.8 if jitter else 4.2), "latency at %d Hz" % fps)
	actor.free()

func _cost() -> void:
	var actors: Array[Rival] = []
	for slot in range(1, 10):
		var actor := Rival.new()
		root.add_child(actor)
		actor.sync(_runner(0, slot), 0)
		actors.append(actor)
	var times: Array[float] = []
	for batch in 7:
		var start := Time.get_ticks_usec()
		for i in 700:
			var tick := 700 * batch + i + 1
			for actor in actors:
				if tick % 2 == 0:
					actor.sync(_runner(tick, actor.slot), 0)
				actor._process(1.0 / HZ)
		times.append((Time.get_ticks_usec() - start) / 700.0)
	times.sort()
	print("Nine actors, median headless CPU %.2f us/frame (includes fixture and poses)" % times[3])
	for actor in actors:
		actor.free()

func _boundaries() -> void:
	var actor := Rival.new()
	root.add_child(actor)
	var dt := 1.0 / HZ
	for tick in 9:
		if tick % 2 == 0:
			actor.sync(_runner(tick))
		actor._process(dt)
	var paused := actor.position
	_check(is_equal_approx(paused.x, 5.0 * SPEED / HZ), "exact three-tick delay")
	actor._process(0.0)
	actor._process(1.0)
	_check(actor.position == paused, "resume frame must not fast-forward")
	var last_step := SPEED / HZ
	for tick in 13:
		var before := actor.position.x
		actor._process(dt)
		var step := actor.position.x - before
		_check(step >= -0.0001 and step <= last_step + 0.0001, "smooth braking")
		last_step = step
	var lead := actor.position.x - 8.0 * SPEED / HZ
	_check(lead > 0.08 and lead < 0.30 and is_zero_approx(last_step), "bounded extrapolation")
	var held := actor.position
	actor.fire()
	actor.hit()
	actor._process(dt)
	_check(actor.position == held and actor._flash.visible and actor._wound > 0, "effects while stalled")
	for i in 40:
		actor._process(dt)
	_check(actor.position == held and is_zero_approx(actor._motion), "no running in place")
	# New data after a long gap, same life and a short correction.
	var resumed := _runner(70)
	resumed.position = held + Vector3.RIGHT
	actor.sync(resumed)
	_check(actor.position == resumed.position, "old path discarded")
	var jump := _runner(72)
	jump.position = Vector3(12, 4, -10)
	actor.sync(jump)
	_check(actor.position == jump.position, "same-life teleport")
	var stale := _runner(70)
	stale.hp = 0
	stale.weapon = 2
	actor.sync(stale)
	stale.tick = jump.tick
	actor.sync(stale)
	_check(actor.alive and actor.weapon == 1 and actor.position == jump.position, "late and duplicate states")
	# A stationary snapshot can still carry the last nonzero input velocity.
	var blocked := jump.duplicate()
	blocked.tick += 2
	actor.sync(blocked)
	for i in 12:
		actor._process(dt)
	_check(actor.position == jump.position, "stationary source must not predict")
	var spawn := _runner(86)
	spawn.life = 2
	spawn.weapon = 2
	spawn.crouched = true
	spawn.position = jump.position + Vector3.LEFT * 0.2
	spawn.velocity = Vector3.ZERO
	spawn.yaw = PI - 0.08
	actor.sync(spawn)
	_check(actor.position == spawn.position and actor._duck == 1.0, "new life snaps nearby")
	actor.sync(stale)
	_check(actor.alive and actor.life == 2, "stale packet from previous life")
	actor._process(dt)
	actor._process(dt)
	var turn := spawn.duplicate()
	turn.tick += 2
	turn.yaw = -PI + 0.08
	turn.pitch = 0.4
	turn.crouched = false
	turn.grounded = false
	actor.sync(turn)
	for i in 3:
		actor._process(dt)
	_check(actor._unit.basis.z.x > 0.99, "shortest turn across yaw wrap")
	_check(actor._duck < 1 and actor._air > 0 and actor._head.rotation.x > 0, "stance and aim")
	actor.fire()
	for i in 24:
		actor._process(dt)
	_check(actor._pump.position.z > 0.1, "shotgun pump")
	actor.clear()
	actor._process(dt)
	var legacy := _runner(0)
	legacy.erase("tick")
	actor.sync(legacy)
	actor._process(dt)
	actor._process(dt)
	legacy.position.x = 0.2
	actor.sync(legacy)
	for i in 3:
		actor._process(dt)
	_check(actor.position.x > 0.0 and actor.position.x < 0.2, "unstamped reusable state")
	actor.free()

func _run() -> void:
	var bench := "--bench" in OS.get_cmdline_user_args()
	for fps in [30, 60, 70, 120]:
		_replay(fps, false, bench)
		_replay(fps, true, bench)
	if bench:
		_cost()
	else:
		_boundaries()
		if not failed:
			print("PASS: server-clock interpolation, bounded prediction, pauses, respawn and poses")
	quit(1 if failed else 0)
