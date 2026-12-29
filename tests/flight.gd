extends SceneTree
## Test the player's real collision body at T Spawn. The ledge is test-only.
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const DT := 1.0 / 70.0
var level: Run
var failed := false

func _initialize() -> void:
	level = load("res://scenes/dust_run.tscn").instantiate()
	level.automated = true
	root.add_child(level)
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL ", message, " tick ", level.ticks, " at ", level.runner.position)

func _step(control: Command) -> void:
	await physics_frame
	level.step(control, DT)

func _run() -> void:
	await physics_frame
	level.reset()
	var p := level.runner
	p.yaw = 0.0
	for i in 12:
		await _step(Command.new())
	var start := p.position
	var jump := Command.new()
	jump.jump = true
	await _step(jump)
	var apex := p.position.y
	var ticks := 1
	while not p.is_on_floor() and ticks < 75:
		var control := Command.new()
		control.move.y = 1.0
		control.sprint = true
		control.look.x = 0.04
		control.jump = ticks == 15
		var previous := p.velocity.y
		await _step(control)
		apex = maxf(apex, p.position.y)
		ticks += 1
		if not p.is_on_floor():
			_check(p.velocity.y < previous, "vertical speed must decrease throughout flight")
	_check(p.is_on_floor() and ticks >= 37 and ticks <= 41, "time to land")
	_check(absf(apex - start.y - 1.22) < 0.025, "box clearance")
	_check(p.position.distance_to(start) < 0.005, "sideways steering from a standing jump")
	_check(p.yaw > 1.2, "free look in flight")
	print("Jump %.3f s / apex %.3f m / lateral drift %.4f m" % [ticks * DT, apex - start.y, absf(p.position.z - start.z)])
	# Run off an edge, reverse the stick and turn while falling four metres.
	var platform := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(2.4, 0.1, 2.4)
	platform.add_child(shape)
	platform.position = start + Vector3.UP * 3.95
	level.add_child(platform)
	p.reset(start + Vector3.UP * 4.01)
	for i in 8:
		await _step(Command.new())
	_check(p.is_on_floor(), "test ledge")
	var run := Command.new()
	run.move.x = 1.0
	run.sprint = true
	for i in 35:
		await _step(run)
		if not p.is_on_floor():
			break
	var takeoff := p.position
	var speed := p.velocity.x
	_check(speed > 7.5 and not p.is_on_floor(), "leave ledge at running speed")
	ticks = 0
	while not p.is_on_floor() and ticks < 70:
		var reverse := Command.new()
		reverse.move.x = -1
		reverse.look.x = -0.07
		await _step(reverse)
		ticks += 1
		_check(absf(p.velocity.x - speed) < 0.01 and absf(p.velocity.z) < 0.01, "fall momentum")
	_check(ticks >= 34 and ticks <= 37 and p.is_on_floor(), "four metre fall")
	_check(absf(p.position.y - start.y) < 0.015, "land on map")
	_check(absf(p.position.x - takeoff.x - speed * ticks * DT) < 0.02, "no horizontal thrust")
	await _step(Command.new())
	_check(p.velocity.x < speed - 0.5, "braking resumes on landing")
	if not failed:
		print("PASS: standing jump, free look, constant airborne momentum, ledge fall and landing")
	quit(1 if failed else 0)
