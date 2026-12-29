extends SceneTree
## Exercise the same trigger, camera, firing and impact code as the touch client.
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const Spread = preload("res://logic/ballistics.gd")
const DT := 1.0 / 70.0
var level: Run
var photos := ""
var failed := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dest := args.find("--photos")
	if dest >= 0:
		if dest + 1 >= args.size() or DisplayServer.get_name() == "headless":
			printerr("FAIL --photos requires graphics and a destination directory")
			quit(1)
			return
		photos = ProjectSettings.globalize_path(args[dest + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	level = load("res://scenes/dust_run.tscn").instantiate()
	level.automated = true
	root.add_child(level)
	_run.call_deferred()

func _check(condition: bool, label: String) -> void:
	if not condition:
		printerr("FAIL ", label, " at tick ", level.ticks)
		failed = true

func _frame(label: String) -> void:
	if photos.is_empty():
		return
	level.touch.queue_redraw()
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.save_png(photos.path_join("shot_" + label + ".png")) == OK, "photo " + label)

func _step(shoot := false, change := 0) -> void:
	await physics_frame
	var control := Command.new()
	control.shoot = shoot
	control.switch_to = change
	level.step(control, DT)

func _run() -> void:
	await physics_frame
	level.reset()
	var p := level.runner
	var trails := level.trails
	p.yaw = 0.0
	p.pitch = -0.095
	for i in 12:
		await _step()
	var aim := -p.camera.global_basis.z
	var eye := p.camera.global_position
	var ray := level.trace(eye, eye + aim * 180.0)
	_check(not ray.is_empty() and p.is_on_floor(), "test lane with wall or ground")
	_check(p.shot_directions()[0].distance_to(aim) < 0.00001, "stationary first round")
	await _step(true)
	_check(level.combat.shots == 1 and trails.rounds.size() == 1, "one pulse")
	if failed:
		quit(1)
		return
	var point := trails.rounds[0]
	_check(point.stop.distance_to(ray.position) < 0.005, "precise hit")
	_check(point.age < point.travel and trails.impacts == 0, "round is travelling")
	_check(trails.mesh.get_surface_count() == 1, "visible tracer geometry")
	_check(p.camera.rotation.x > p.pitch and p.ballistics.aim().y > 0.0 and p.ballistics.offset.is_zero_approx(), "view kick")
	await _frame("pulse")
	for i in 3:
		await _step()
		if i == 1:
			await _frame("streak")
		if i == 2:
			await _frame("streak2")
	for i in 9:
		await _step()
	_check(trails.impacts == 1 and point.impact, "one impact after flight")
	await _frame("impact")
	var previous_cone := 0.0
	for i in 115:
		var before := level.combat.shots
		await _step(true)
		if level.combat.shots == before:
			continue
		if before < 3:
			_check(trails.rounds.back().stop.distance_to(point.stop) < 0.005, "three precise rounds")
		if before < 2:
			_check(p.ballistics.deviation() == 0.0, "no early bloom")
		elif before < 12:
			var cone := p.ballistics.deviation()
			_check(cone > previous_cone and cone - previous_cone < deg_to_rad(0.55), "progressive spread")
			previous_cone = cone
		if before == 6:
			await _frame("burst")
	_check(level.combat.shots == 13, "fire rate")
	_check(is_equal_approx(p.ballistics.deviation(), deg_to_rad(3.15)), "automatic spread cap")
	_check(p.ballistics.aim().y > 0.036 and absf(p.ballistics.aim().x) > 0.001, "burst climb and drift")
	for i in 29:
		await _step()
	_check(p.ballistics.deviation() == 0.0 and p.shot_directions()[0].distance_to(aim) < 0.00001, "recovery")
	_check(trails.rounds.is_empty() and trails.mesh.get_surface_count() == 0, "no stale strips")
	await _step(false, 2)
	for i in 18:
		await _step()
	var pattern := p.shot_directions()
	_check(pattern.size() == 9 and pattern[0].distance_to(aim) < 0.00001, "buckshot centre")
	for i in pattern.size():
		_check(is_equal_approx(pattern[i].length(), 1.0) and pattern[i].angle_to(aim) <= Spread.PELLET_CONE, "buckshot cone")
		for j in i:
			_check(pattern[i].distance_to(pattern[j]) > 0.002, "distinct pellet")
	await _step(true)
	_check(trails.rounds.size() == 9 and p.ballistics.aim().y > 0.04, "scatter and greater kick")
	var limited := 0
	for pellet in trails.rounds:
		var distance := eye.distance_to(pellet.stop)
		_check(distance <= 15.001, "pellet range cap")
		if distance > 14.999:
			limited += 1
			_check(pellet.normal.is_zero_approx(), "no marks at the range cap")
	_check(limited > 0, "scatter reaches its maximum range")
	_check(Spread.damage(2, 5) == 16 and Spread.damage(2, 10) == 8 and Spread.damage(2, 15) == 0, "per-pellet falloff")
	_check(Spread.damage(1, 25) == 22 and Spread.shot_range(1) == 180.0, "rifle retains range")
	await _frame("scatter")
	for i in 18:
		await _step()
		if i == 2:
			await _frame("fan")
		if i == 15:
			await _frame("eject")
	var spread := Spread.new()
	for i in 5:
		spread.kick(false)
	var standing := spread.deviation()
	spread.tick(DT, Vector3.ZERO, true, true)
	_check(spread.deviation() < standing, "crouching reduces spread")
	for i in 12:
		spread.tick(DT, Vector3(7.6, 0, 0), true, false)
	var running := spread.deviation()
	spread.tick(DT, Vector3(7.6, 0, 0), false, false)
	_check(spread.deviation() > running and running > standing, "running and jumping")
	for i in 16:
		trails.launch(eye, eye, PackedVector3Array([ray.position, ray.position, ray.position, ray.position,
			ray.position, ray.position, ray.position, ray.position, ray.position]), 2, true)
	_check(trails.rounds.size() == trails.MAX_ROUNDS, "bounded rounds")
	trails.tick(0.5, p.camera)
	_check(trails.rounds.is_empty(), "old rounds released")
	level.reset()
	_check(trails.impacts == 0 and trails.rounds.is_empty() and p.ballistics.heat == 0.0, "reset")
	await _opponent()
	if not failed:
		print("PASS: three precise rounds, progressive bloom, reset, scatter range, falloff, tracers and impacts")
	quit(1 if failed else 0)

func _opponent() -> void:
	var p := level.runner
	p.yaw = 0.0
	p.pitch = -0.12
	await _step()
	var foe := p.position + Vector3(3.55, 0, -1.05)
	var state := {"slot": 1, "life": 1, "hp": 100, "crouched": false, "grounded": true,
		"position": foe, "velocity": Vector3.ZERO, "yaw": PI - 0.54, "pitch": 0.0, "weapon": 1}
	var rival = level.rival
	rival.sync(state)
	rival.set_process(false)
	rival._process(DT)
	await _frame("opponent")
	var origin := foe + Vector3.UP * 1.6
	var near := p.position + Vector3(0.9, 1.14, 1.1)
	level.online = true
	level.local_slot = 0
	level._volley(1, origin, PackedVector3Array([near]), 1)
	level.online = false
	rival._process(DT)
	level.trails.tick(0.025, p.camera)
	_check(rival.visible and level.trails.rounds.size() == 1 and level.trails.impacts == 0, "remote muzzle")
	await _frame("incoming")
	state = state.duplicate()
	state.life = 2
	state.slot = 0
	state.weapon = 2
	state.yaw = PI + 0.11
	state.crouched = true
	rival.sync(state)
	rival.set_process(false)
	rival._process(DT)
	level.trails.tick(0.2, p.camera)
	_check(level.trails.impacts == 0, "air or player hit leaves no floating hole")
	await _frame("crouch")
	rival.clear()
