extends SceneTree
## Renderer-only 30v30 workload. No ENet peer, bot AI or OS input. Keeping
## the 59 remote poses and events deterministic isolates client drawing.
## Headless checks use a short simulated cycle and never claim GPU results.
const Run = preload("res://logic/dust_run.gd")
const Gear = preload("res://logic/ordnance.gd")
const WindowStats = preload("res://tests/frame_window.gd")
const Wire = Run.ArenaLink.Wire
const GUN := Run.Ballistics.RIVET
const HZ := int(Wire.HZ)
const DT := 1.0 / HZ
const CYCLE := 20 * HZ
const START := Vector3(35.1, .005, -21.45)
const REMOTE := Wire.TEAM_SLOTS - 1
const WARM := 3 * HZ
var run: Run
var states := []
var armed := false
var finishing := false
var power := "--power" in OS.get_cmdline_user_args()
var manual := "--manual-draw" in OS.get_cmdline_user_args()
var failed := 0
var headless := DisplayServer.get_name() == "headless"
var current_tick := 0
var level := 0
var duration := 20
var report_to := ""
var photos := ""
var photo_count := 0
var started := 0
var first_tick := 0
var warm_at := 0
var previous := 0
var progress := 0
var overall := WindowStats.new()
var early := WindowStats.new()
var late := WindowStats.new()
var fire := WindowStats.new()
var smoke := WindowStats.new()
var blast := WindowStats.new()
var shot_count := 0
var smoke_count := 0
var bursts := 0
var last_burst := -HZ
var serial := 0
var in_frame := Vector2i(REMOTE, 0)
var clear_view := Vector2i(REMOTE, 0)
var peak_draws := 0
var peak_faces := 0
var max_props := 0
var memory := []

func _arg(key: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed += 1
		if failed <= 8:
			printerr("FAIL arena load ", why)

func _initialize() -> void:
	var profile := _arg("--tier", "low")
	level = 0 if profile == "low" else 2
	duration = int(_arg("--seconds", "20"))
	report_to = _arg("--report", "")
	photos = _arg("--photos", "")
	if profile not in ["low", "high"] or duration < 20 or duration > 1800 or "--touch" not in OS.get_cmdline_user_args():
		printerr("FAIL use -- --touch --tier low|high --seconds 20..1800")
		quit(2)
		return
	if not photos.is_empty():
		DirAccess.make_dir_recursive_absolute(photos)
	_setup.call_deferred()

func _setup() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	run.options.change(run, "quality", level)
	if not headless:
		Engine.max_fps = 60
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
	await physics_frame
	_updates()
	_check(run.avatars.size() == REMOTE, "incomplete roster")
	_check(run.runner.weapon == GUN, "wrong weapon")
	_check(not run.arena._peer, "unexpected transport")
	if not headless and not manual:
		RenderingServer.frame_post_draw.connect(_frame)
	print("ARENA_LOAD begin ", _arg("--tier", "low"), " seconds=", duration, " headless=", headless,
			" pixels=", root.size, " scale=", root.scaling_3d_scale)
	armed = true
	warm_at = Time.get_ticks_usec()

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

func _physics_process(_dt: float) -> bool:
	if not armed or finishing:
		return false
	current_tick += 1
	if current_tick % Wire.STATE_TICKS == 0:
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
	if headless and current_tick >= WARM + CYCLE:
		_finish()
	return false

func _process(delta: float) -> bool:
	# A hidden desktop window skips normal rendering. With
	# --disable-render-loop, submit exactly one draw per process frame.
	if not armed or headless or finishing:
		return false
	if manual:
		RenderingServer.force_draw(false, delta)
		_frame()
	elif Time.get_ticks_usec() - maxi(previous, warm_at) > 15000000:
		printerr("FAIL no frames received. Hidden windows need --disable-render-loop and --manual-draw")
		quit(1)
	return false

func _memory() -> Dictionary:
	var record := {"second": progress, "static": OS.get_static_memory_usage(),
		"nodes": get_node_count(), "texture": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)}
	if power and OS.has_method("get_power_percent_left") and OS.has_method("get_power_state"):
		record.battery = OS.call("get_power_percent_left")
		record.power = OS.call("get_power_state")
	return record

func _frame() -> void:
	if not armed or finishing or current_tick < WARM:
		return
	var now := Time.get_ticks_usec()
	if not started:
		started = now
		first_tick = current_tick
		previous = now
		return
	var dt := now - previous
	previous = now
	var at := (now - started) / 1000000.0
	overall.add(dt)
	if at <= minf(duration / 2.0, 120.0):
		early.add(dt)
	if at > duration - minf(duration / 2.0, 120.0):
		late.add(dt)
	if current_tick - last_burst < HZ / 2:
		blast.add(dt)
	elif run.equipment.view.count():
		smoke.add(dt)
	else:
		fire.add(dt)
	if at >= progress:
		peak_draws = maxi(peak_draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		peak_faces = maxi(peak_faces, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		if progress % 30 == 0:
			memory.append(_memory())
			print("ARENA_LOAD second=", progress, " frames=", overall.intervals.size(), " actors=", run.avatars.size())
		progress += 1
	if not photos.is_empty() and photo_count < 3 and at >= [2, 6, 7.1][photo_count]:
		var path := photos.path_join("tier%d-%d.png" % [level, photo_count])
		_check(root.get_texture().get_image().save_png(path) == OK, "capture")
		photo_count += 1
	if at >= duration:
		_finish()

func _finish() -> void:
	finishing = true
	_check(run.avatars.size() == REMOTE and run._steps.size() == REMOTE, "duplicate actors or footsteps")
	_check(run.equipment.view.quality == level and run.trails.quality == level, "profile")
	_check(shot_count > 1000 and smoke_count > 0 and bursts >= 8, "effects not reached")
	_check(in_frame.y >= 50 and clear_view.y >= 50 and clear_view.x < clear_view.y, "visibility")
	_check(max_props == 1 and run.trails.rounds.size() <= run.trails.MAX_ROUNDS, "unbounded effects")
	if not headless:
		_check(peak_draws > 0 and peak_faces > 0, "renderer not active")
		_check(fire.elapsed > 0 and smoke.elapsed > 0 and blast.elapsed > 0, "missing window")
	var output := {"quality": "low" if level == 0 else "high", "headless": headless, "manual": manual,
		"tick": current_tick, "measured_ticks": current_tick - first_tick if first_tick else current_tick - WARM,
		"size": [root.size.x, root.size.y], "scale": root.scaling_3d_scale, "msaa": root.msaa_3d,
		"renderer": RenderingServer.get_video_adapter_name(), "power_requested": power,
		"actors": run.avatars.size(), "projected": [in_frame.x, in_frame.y], "unblocked": [clear_view.x, clear_view.y],
		"shots": shot_count, "clouds": smoke_count, "explosions": bursts, "peak_sample_draws": peak_draws,
		"peak_sample_primitives": peak_faces, "overall": overall.report(), "early": early.report(), "late": late.report(),
		"fire": fire.report(), "smoke": smoke.report(), "blast": blast.report(), "memory": memory,
		"seconds": overall.elapsed / 1000000.0, "photos": photo_count, "errors": failed}
	if not report_to.is_empty():
		var file := FileAccess.open(report_to, FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(output, "  ") + "\n")
			file.close()
		else:
			_check(false, "write report")
	print("ARENA_LOAD_RESULT ", JSON.stringify(output))
	print("FAIL " if failed else "PASS ", "arena load 30v30 tier=", level, " frames=", overall.intervals.size())
	quit(1 if failed else 0)
