extends "res://tests/steps.gd"
## Walk into each case so activation uses measured velocity, not a command flag.
func _initialize() -> void:
	super._initialize()
	_box(Vector3(-2, 0.175, 18), Vector3(4, 0.35, 2))

func _approach(z: float, delta: float) -> Command:
	body.reset(Vector3(-2.7, 0.355 if z == 18 else 0.005, z))
	var cmd := Command.new()
	cmd.move.x = 1.0
	cmd.sprint = true
	for i in 23:
		body.run_tick(cmd, delta, sound)
	_check(body.velocity.x > 7.5, "running entry")
	return cmd

func _glide(z: float, delta: float, turn := false) -> float:
	var cmd := _approach(z, delta)
	var start := body.position
	cmd.crouch = true
	for i in Runner.SLIDE_TICKS:
		cmd.look.x = PI * 0.5 if i == 2 and turn else 0.0
		var before := body.position
		body.run_tick(cmd, delta, sound)
		_check(body.crouched and body.slide_ticks == Runner.SLIDE_TICKS - i - 1, "duration")
		var travel := body.position - before
		_check(Vector2(travel.x, travel.z).length() < Runner.RUN * delta + 0.003, "no speed grant")
	var dist := body.position.x - start.x
	_check(dist > 2.0 and dist < 2.4, "braking distance")
	_check(absf(body.position.z - start.z) < 0.60, "restricted steering")
	return dist

func _physics_process(delta: float) -> bool:
	if body.get_physics_process_delta_time() <= 0.0:
		return false
	var flat := _glide(14.0, delta)
	var stairs := _glide(0.0, delta)
	_check(body.position.y > 0.39, "stair")
	var down := _glide(18.0, delta)
	_check(body.position.y < 0.01 and is_equal_approx(down, flat), "descent")
	var turn := _glide(-15.0, delta, true)
	var cmd := _approach(14.0, delta)
	for i in Runner.SLIDE_LOCK:
		cmd.crouch = i % 2 == 0
		body.run_tick(cmd, delta, sound)
		_check(body.slide_ticks == maxi(Runner.SLIDE_TICKS - 1 - i, 0), "repeated crouch")
	cmd = _approach(14.0, delta)
	cmd.jump = true
	body.run_tick(cmd, delta, sound)
	cmd.jump = false
	cmd.crouch = true
	var momentum := body.velocity.x
	for i in 15:
		body.run_tick(cmd, delta, sound)
		_check(body.slide_ticks == 0 and is_equal_approx(body.velocity.x, momentum), "no airborne slide")
	cmd = _approach(-6.0, delta)
	cmd.crouch = true
	for i in 32:
		body.run_tick(cmd, delta, sound)
	_check(body.position.x < -0.35 and body.velocity.length() < 0.02, "no clipping")
	if not failed:
		print("PASS slide flat=%.3f stairs=%.3f down=%.3f turning=%.3f seconds=%.3f" % [flat, stairs, down, turn, Runner.SLIDE_TICKS * delta])
	quit(int(failed))
	return false
