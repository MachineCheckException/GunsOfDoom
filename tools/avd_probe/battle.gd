extends RefCounted
## The same rotating volley groups, smoke and bursts as tests/arena_load.
## Measure display frames independently from fixed-rate simulation ticks.
const Run = preload("res://logic/dust_run.gd")
const Gear = preload("res://logic/ordnance.gd")
const Stats = preload("res://tests/frame_window.gd")
const Wire = Run.ArenaLink.Wire
const GUN := Run.Ballistics.RIVET
const HZ := int(Wire.HZ)
const DT := 1.0 / HZ
const CYCLE := 20 * HZ
const START := Vector3(35.1, .005, -21.45)
const REMOTE := Wire.TEAM_SLOTS - 1
const WARM := 3 * HZ
signal sample(data: Dictionary)
var run: Run
var states := []
var complete := false
var headless := false
var level := 0
var duration := 0
var current_tick := 0
var first_tick := 0
var started := -1
var previous := 0
var progress := 0
var elapsed := 0.0
var overall := Stats.new()
var early := Stats.new()
var late := Stats.new()
var fire := Stats.new()
var smoke := Stats.new()
var blast := Stats.new()
var segment := Stats.new()
var shot_count := 0
var smoke_count := 0
var bursts := 0
var last_burst := -HZ
var serial := 0
var in_frame := Vector2i(REMOTE, 0)
var clear_view := Vector2i(REMOTE, 0)
var last_actors := Vector2i.ZERO
var peak_draws := 0
var peak_faces := 0
var max_props := 0
var errors: Array[String] = []
var memory := []

func setup(parent: Node, tier: int, seconds: int, virtual_frames: bool) -> void:
	level = tier
	duration = seconds
	headless = virtual_frames
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	parent.add_child(run)
	run.reset()
	run.options.change(run, "quality", level)
	run.online = true
	run.local_slot = 0
	run.local_team = 0
	run.life = 1
	run.arena.aim_enabled = true
	run.runner.reset(START)
	run.runner.equip_fixed(GUN, false)
	run.runner.yaw = -PI * .5
	run.runner.pitch = -.05
	run._refresh_camera()
	for i in Wire.TEAM_SLOTS:
		states.append({"tick": 0, "slot": i, "team": Wire.side(i), "life": 1, "bot": i != 0,
			"weapon": GUN, "hp": 100, "crouched": false, "grounded": true, "kills": 0, "deaths": 0,
			"position": START, "velocity": Vector3.ZERO, "yaw": PI * .5, "pitch": 0.0})
	run.peers = states

func _check(ok: bool, why: String) -> void:
	if not ok:
		errors.append(why)

func _updates() -> void:
	for slot in range(1, Wire.TEAM_SLOTS):
		var state: Dictionary = states[slot]
		var phase := current_tick * DT * 2.4 + slot * .81
		var cell := (slot * 17) % Wire.TEAM_SLOTS
		state.position = Vector3(33.3 + cell % 4 * 1.2 + sin(phase) * .17, .005, -25.4 - (cell / 4) * 1.64)
		state.velocity = Vector3.RIGHT * cos(phase) * .408
		state.yaw = PI * .5 + sin(phase) * .17
		state.tick = current_tick + 1
		state.crouched = (slot + current_tick / HZ) % 8 == 1
		run._sync_remote(state)

func _shoot() -> void:
	# Two volleys per tick, rotating through the roster in sustained bursts.
	# Weapons fire in groups of 14. Tracer travel and impact use real effects.
	var unit := current_tick / (3 * HZ)
	for j in 2:
		var slot := 1 + (unit * 14 + (current_tick % 7) * 2 + j) % REMOTE
		var origin: Vector3 = states[slot].position + Vector3.UP * 1.4
		var target := START + Vector3((slot % 5 - 2) * .58, .48, .54)
		run._volley(slot, origin, PackedVector3Array([target]), GUN)
		shot_count += int(current_tick > WARM)

func _effects(t: int) -> void:
	var view := run.equipment.view
	if t == 5 * HZ:
		serial += 1
		view.show_event({"op": Gear.FIELD, "kind": Gear.SMOKE, "id": serial,
			"pos": Vector3(33.7, 1.12, -32), "ticks": Gear.SMOKE_TICKS})
		smoke_count += 1
	if t == 7 * HZ or t == 12 * HZ:
		for i in 4:
			serial += 1
			view.show_event({"op": Gear.END, "kind": Gear.FRAG, "id": serial,
				"pos": Vector3(33.4 + i * 1.04, .6 + .4 * (i % 2), -26.5 - i * .82)})
			bursts += 1
		last_burst = current_tick
	max_props = maxi(max_props, view.count())

func _visible() -> void:
	# Count projected torsos, then test actual geometry and smoke at that
	# point. This does not claim per-pixel visibility through other fighters.
	var camera := run.runner.camera
	var ray := PhysicsRayQueryParameters3D.create(camera.global_position, Vector3.ZERO, 1)
	var seeing := 0
	var open := 0
	for model in run.avatars.values():
		var target: Vector3 = model.global_position + Vector3.UP * .99
		if not model.alive or not model.is_visible_in_tree() or not camera.is_position_in_frustum(target):
			continue
		seeing += 1
		ray.to = target
		if not run.equipment.view.obscured(ray.from, target) and run.world.intersect_ray(ray).is_empty():
			open += 1
	in_frame = Vector2i(mini(in_frame.x, seeing), maxi(in_frame.y, seeing))
	clear_view = Vector2i(mini(clear_view.x, open), maxi(clear_view.y, open))

	last_actors = Vector2i(seeing, open)

func tick() -> void:
	if complete:
		return
	current_tick += 1
	if current_tick == 1 or current_tick % Wire.STATE_TICKS == 0:
		_updates()
	var t := posmod(current_tick - WARM, CYCLE)
	run.runner.yaw = -PI * .5 + .13 * sin(current_tick * DT * .9)
	run.runner.pitch = -.058 + .04 * sin(current_tick * DT * .75)
	var cmd := Run.Command.new()
	cmd.aim = t > 16 * HZ and t < 18 * HZ
	run.step(cmd, DT)
	_shoot()
	if current_tick >= WARM:
		_effects(t)
		if current_tick % (HZ / 2) == 0:
			_visible()

static func counters(tree: SceneTree) -> Dictionary:
	var d := {"static_bytes": OS.get_static_memory_usage(), "nodes": tree.get_node_count(),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"texture_bytes": int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)),
		"video_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"battery_pct": null, "power_state": null, "thermal_c": null}
	if OS.has_method("get_power_percent_left"):
		var pct: int = OS.call("get_power_percent_left")
		if pct >= 0:
			d.battery_pct = pct
	if OS.has_method("get_power_state"):
		d.power_state = OS.call("get_power_state")
	return d

func _sample() -> void:
	var record := counters(run.get_tree())
	record.second = snappedf(elapsed, .001)
	if progress % 30 == 0 or complete or not progress:
		memory.append(record.duplicate())
	var s := segment.report()
	segment = Stats.new()
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var faces := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	peak_draws = maxi(peak_draws, draws)
	peak_faces = maxi(peak_faces, faces)
	record.merge({"ticks": current_tick - first_tick, "frames": s.get("frames", 0),
		"fps": s.get("fps",null), "median_ms": s.get("median_ms", null), "p95_ms": s.get("p95_ms",null),
		"max_ms": s.longest_ms[0] if not s.is_empty() else null, "over_100": s.get("over_100", 0),
		"actors": run.avatars.size(), "projected": last_actors.x, "unblocked": last_actors.y,
		"shots": shot_count, "clouds": smoke_count, "blasts": bursts, "draw_calls": draws, "primitives": faces})
	sample.emit(record)

func frame(now: int) -> void:
	if complete or current_tick < WARM:
		return
	if started == -1:
		shot_count = 0
		started = now
		first_tick = current_tick
		previous = now
		_sample()
		return
	var dt := now - previous
	previous = now
	elapsed = (current_tick - first_tick) * DT if headless else (now - started) / 1000000.0
	if not headless:
		overall.add(dt)
		segment.add(dt)
		var band := minf(duration * .5, 120.0)
		if elapsed <= band:
			early.add(dt)
		if elapsed > duration - band:
			late.add(dt)
		if current_tick - last_burst < HZ / 2:
			blast.add(dt)
		elif run.equipment.view.count():
			smoke.add(dt)
		else:
			fire.add(dt)
	complete = elapsed >= duration
	if floori(elapsed) > progress or complete:
		progress = floori(elapsed)
		_sample()

func result() -> Dictionary:
	_check(run.avatars.size() == REMOTE and run._steps.size() == REMOTE, "roster")
	_check(not run.arena._peer and run.runner.weapon == GUN and run.mobile, "client")
	_check(run.equipment.view.quality == level and run.trails.quality == level, "quality")
	_check(shot_count >= 1000 and smoke_count > 0 and bursts >= 8, "incomplete simulated cycle")
	_check(in_frame.y >= 50 and clear_view.y >= 50 and clear_view.x < clear_view.y, "visibility")
	_check(max_props == 1 and run.trails.rounds.size() <= run.trails.MAX_ROUNDS, "effects")
	if not headless:
		_check(peak_draws > 0 and peak_faces > 0, "renderer counters unavailable")
		_check(fire.elapsed > 0 and smoke.elapsed > 0 and blast.elapsed > 0, "missing frame group")
	var view := run.get_viewport()
	var pixels := run.get_window().size if not headless else Vector2i.ZERO
	return {"errors": errors, "seconds": elapsed, "measurement": "simulation" if headless else "frame_post_draw",
		"ticks": current_tick - first_tick, "physics_hz": (current_tick - first_tick) / maxf(.001,elapsed),
		"size": [pixels.x, pixels.y], "scale": view.scaling_3d_scale, "msaa": view.msaa_3d,
		"actors": run.avatars.size(), "projected": [in_frame.x, in_frame.y], "unblocked": [clear_view.x, clear_view.y],
		"shots": shot_count, "clouds": smoke_count, "blasts": bursts, "peak_draw_calls": peak_draws,
		"peak_primitives": peak_faces, "overall": overall.report(), "window_seconds": minf(120,duration/2.0),
		"first": early.report(), "last": late.report(), "fire": fire.report(), "smoke": smoke.report(),
		"explosions": blast.report(), "memory": memory}

func dispose() -> void:
	run.free()
	run = null
