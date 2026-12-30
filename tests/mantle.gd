extends "res://tests/steps.gd"

var occupied := false

func _initialize() -> void:
	super._initialize()
	_box(Vector3(1, 0.55, 14), Vector3(2, 1.1, 2))
	_box(Vector3(1, 0.56, 17), Vector3(2, 1.12, 2))
	_box(Vector3(0.06, 0.45, -14), Vector3(0.12, 0.9, 2))
	_box(Vector3(1, 0.45, -17), Vector3(2, 0.9, 2))
	_box(Vector3(0.7, 2.45, -17), Vector3(1, 0.1, 2))
	body.mantle.blocked = func(_goal): return occupied

func _try(z: float, dt: float) -> Command:
	body.reset(Vector3(-0.49, 0.005, z))
	var cmd := Command.new()
	for i in 4:
		body.run_tick(cmd, dt, sound)
	cmd.jump = true
	cmd.shoot = true
	cmd.move.x = 1.0
	body.run_tick(cmd, dt, sound)
	cmd.jump = false
	return cmd

func _physics_process(delta: float) -> bool:
	if body.get_physics_process_delta_time() <= 0.0:
		return false
	for z in [14.0, 5.0]:
		var cmd := _try(z, delta)
		_check(body.mantle.remaining == 27 and not body.can_fire(), "start climb")
		for i in 27:
			var before := body.position
			body.run_tick(cmd, delta, sound)
			_check(not body.can_fire() and body.position.distance_to(before) < 0.12, "continuous disarmed movement")
		_check(not body.mantle.remaining and body.position.x > 0.4, "finished")
		_check(absf(body.position.y - (1.1 if z == 14 else 0.5)) < 0.01, "feet settled")
		for i in 5:
			body.run_tick(Command.new(), delta, sound)
		_check(body.can_fire() and body.is_on_floor(), "regain control")
	for z in [17.0, -14.0, -17.0, -6.0]:
		_try(z, delta)
		_check(not body.mantle.remaining, "blocked or unsafe ledge at %s" % z)
	occupied = true
	_try(14, delta)
	_check(not body.mantle.remaining, "player on top")
	occupied = false
	var climb := _try(14, delta)
	occupied = true
	body.run_tick(climb, delta, sound)
	_check(not body.mantle.remaining and body.position.x < 0, "late arrival")
	occupied = false
	_try(14, delta)
	body.reset(Vector3.ZERO)
	_check(not body.mantle.remaining and body.slide_ticks == 0, "new life")
	if not failed:
		print("PASS mantle 0.50 and 1.10 m, narrow rim, occupied top, ceiling, tall wall, late arrival, weapon lock")
	quit(int(failed))
	return false
