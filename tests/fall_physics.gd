extends "res://tests/bodies.gd"
## Exercise the same solver at different render rates and compete for three
## local animation slots. No network, physics bodies or server state needed.
const Fall = preload("res://logic/fall_physics.gd")

func _solver() -> void:
	for crouch in [false, true]:
		for velocity: Vector3 in [Vector3.ZERO, Vector3(5, 0, 0), Vector3(-3.2, 1, 4), Vector3(6, -8, 0)]:
			var start := Vector3(0, 0.30 if crouch else 0.89, 0)
			var floor_y := -0.5 if velocity.y != 0.0 else 0.0
			var reference := Vector3.ZERO
			for fps in [30, 60, 70, 120, 144]:
				var sim := Fall.new(start, velocity, floor_y)
				var max_error := 0.0
				var valid := true
				for frame in fps:
					sim.advance(1.0 / fps)
					max_error = maxf(max_error, absf(sim.chest.distance_to(sim.pelvis) - Fall.LINK))
					valid = valid and sim.pelvis.y >= floor_y + Fall.HIP - 0.001 \
							and sim.chest.y >= floor_y + Fall.CHEST - 0.001 and sim.orientation.is_normalized()
				_check(valid and max_error < 0.008, "joint and contacts %.5f" % max_error)
				_check(sim.pelvis.y < floor_y + 0.19 and sim.collapse > 0.95, "settles at %d Hz" % fps)
				if fps == 30:
					reference = sim.chest
				else:
					_check(reference.distance_to(sim.chest) < 0.0001, "frame independence at %d Hz" % fps)
				if velocity.x != 0:
					_check(sim.chest.x * velocity.x > 0.0, "sideways momentum")
				sim.advance(1)
				var resting := sim.chest
				sim.advance(12)
				_check(resting == sim.chest, "sleep after settlement")

func _fall(z: float, mask := 1, velocity := Vector3.ZERO, quality := Options.Quality.HIGH) -> Rival:
	var actor := Rival.new()
	actor.quality = quality
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(actor)
	var state := _state()
	state.position.z = z
	state.velocity = velocity
	actor.sync(state, 0, mask)
	actor._process(DT)
	state.tick += 2
	state.hp = 0
	actor.sync(state, 0, mask)
	actor._process(DT)
	return actor

func _active() -> int:
	return get_nodes_in_group(Fall.GROUP).size()

func _limits() -> void:
	var medium := _fall(-2, 1, Vector3.ZERO, Options.Quality.MEDIUM)
	var low := _fall(-2, 1, Vector3.ZERO, Options.Quality.LOW)
	var far := _fall(-8.5)
	var behind := _fall(7)
	var missing := _fall(-1, 256)
	_check(_active() == 0, "no high-quality work for other tiers, void, distant or offscreen bodies")
	for actor in [medium, low, far, behind, missing]:
		_check(not actor._dynamics, "ordinary fall")
		actor.free()
	var distant := _fall(-5)
	var middle := _fall(-3)
	var near := _fall(-1)
	_check(_active() == Fall.LIMIT and distant._dynamics != null, "three visible falls")
	var nearer := _fall(0)
	var excluded := _fall(-6)
	_check(_active() == 3 and nearer._dynamics and not excluded._dynamics, "prefer nearby")
	for i in 12:
		distant._process(DT)
	_check(not distant._dynamics and distant._unit.visible, "smooth fallback")
	nearer.quality = Options.Quality.LOW
	_check(_active() == 2 and not nearer._unit.visible and not nearer._dynamics, "low stops immediately")
	middle.clear()
	_check(_active() == 1, "leave")
	near.free()
	_check(_active() == 0, "removed node")
	for actor in [distant, middle, nearer, excluded]:
		actor.free()

func _run() -> void:
	_stage()
	await physics_frame
	_solver()
	_limits()
	var floor_body := root.find_children("*", "StaticBody3D", true, false)[0] as StaticBody3D
	floor_body.collision_layer = 256
	await physics_frame
	var other_map := _fall(-1, 256)
	_check(other_map._dynamics != null and other_map._probe.collision_mask == 256, "arena-specific floor")
	other_map.free()
	floor_body.collision_layer = 1
	await physics_frame
	var ledge := _fall(-1)
	var state_at_edge := _state()
	ledge.clear()
	state_at_edge.position = Vector3(8.7, 0, -3)
	var camera := root.get_camera_3d()
	var home := camera.transform
	camera.position.x += 8.7
	camera.look_at(state_at_edge.position + Vector3.UP)
	ledge.sync(state_at_edge, 0)
	state_at_edge.hp = 0
	state_at_edge.tick += 2
	ledge.sync(state_at_edge, 0)
	ledge._process(DT)
	_check(not ledge._dynamics and ledge._unit.visible, "ledge safely uses ordinary fall")
	ledge.free()
	camera.transform = home
	var actor := _fall(0, 1, Vector3(0, 0, -4))
	_check(actor._dynamics != null, "local motion starts")
	for i in 80:
		actor._process(DT)
		if i in [13, 23, 35, 65]:
			await _photo("body_%02d" % i)
	_no_obstacle(actor)
	_check(actor._shadow.visible and actor._shadow.position.length() > 0.1, "contact follows moving pelvis")
	var state := _state()
	state.tick += 160
	state.life += 1
	actor.sync(state, 0)
	_check(_active() == 0 and not actor._dynamics and actor.alive, "respawn releases slot")
	actor.free()
	var again := _fall(0)
	for i in 110:
		again._process(DT)
	_gone(again)
	_check(_active() == 0 and not again._dynamics, "timeout releases slot")
	again.free()
	if not failed:
		print("PASS physical falls: ", checks, " checks, fixed timestep, floor, priority, cleanup")
	quit(1 if failed else 0)
