extends SceneTree
## Exercise ledges with a real player cylinder. The normal sweep and a
## successful step retry must together consume only one tick of movement.
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
const Sound = preload("res://logic/sound.gd")
var body: Runner
var sound := Sound.new()
var failed := false

func _box(center: Vector3, size: Vector3) -> void:
	var block := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	block.position = center
	block.add_child(shape)
	root.add_child(block)

func _initialize() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(30, 1, 40))
	for i in 4:
		var height := 0.4 * (i + 1)
		_box(Vector3(i + 0.5, height * 0.5, 0), Vector3(1, height, 3))
	_box(Vector3(2, 0.25, 5), Vector3(4, 0.5, 3))
	_box(Vector3(2, 0.2, 10), Vector3(4, 0.4, 3))
	_box(Vector3(2, 2.1, 10), Vector3(5, 0.2, 3))
	_box(Vector3(2, 1.5, -6), Vector3(4, 3, 10))
	var player: Node = load("res://scenes/player.tscn").instantiate()
	player.set_script(Runner)
	root.add_child(player)
	body = player
	sound.muted = true
	root.add_child(sound)

func _check(ok: bool, label: String) -> void:
	if not ok and not failed:
		failed = true
		printerr("FAIL ", label, " at ", body.position)

func _walk(z: float, ticks: int, delta: float, crouch := false, strafe := false) -> void:
	body.reset(Vector3(-2, 0.005, z))
	var cmd := Command.new()
	for i in 5:
		body.run_tick(cmd, delta, sound)
	cmd.move = Vector2(1, 0.5) if strafe else Vector2.RIGHT
	cmd.sprint = true
	cmd.crouch = crouch
	for i in ticks:
		var before := body.position
		body.run_tick(cmd, delta, sound)
		var offset := body.position - before
		_check(Vector2(offset.x, offset.z).length() <= Runner.RUN * delta + 0.002, "extra horizontal travel")
		_check(offset.y <= Runner.STEP_HEIGHT + 0.002, "step height")

func _physics_process(delta: float) -> bool:
	if body.get_physics_process_delta_time() <= 0:
		return false
	_walk(0, 58, delta)
	_check(body.position.x > 3 and absf(body.position.y - 1.6) < 0.01, "four stair treads")
	_walk(5, 50, delta)
	_check(body.position.x < -0.35 and body.position.y < 0.01, "ledge above step height")
	_walk(10, 50, delta)
	_check(body.position.x < -0.35 and body.position.y < 0.01, "low ceiling")
	_walk(10, 85, delta, true)
	_check(body.position.x > 0.5 and absf(body.position.y - 0.4) < 0.01, "crouched stair")
	body.run_tick(Command.new(), delta, sound)
	_check(body.crouched, "standing into the ceiling")
	_walk(-8, 52, delta, false, true)
	_check(body.position.x < -0.35 and body.position.z > -6, "diagonal wall slide")
	if not failed:
		print("PASS: stair ascent, single-tick travel, tall ledge, headroom, crouching and wall slide")
	quit(1 if failed else 0)
	return false
