extends SceneTree
const Geometry = preload("res://models/arenas/geometry.gd")
const Plan = preload("res://models/arenas/roofs.gd")
const Data = preload("res://logic/arena_roofs.gd")
const Probe = preload("res://tests/arena_traversal.gd")
const Series = preload("res://tests/arena_sparring.gd")
var probe := Probe.new()
var series := Series.new()

func _initialize() -> void:
	root.add_child(Geometry.build(Plan.blocks(), 512))
	probe.setup(root, Data, 512)

func _fall(side: int) -> void:
	var f = series.room.fighters[1]
	var before: int = f.deaths
	series.room._start_life(f, 0, Vector3(0, .005, 0), side * PI * .5)
	for tick in 95:
		series.room.tick += 1
		var cmd := Probe.Command.new()
		cmd.move.x = 1
		cmd.look.x = side * PI * .5
		f.queue.append({"seq": tick + 1, "seen": series.room.tick, "cmd": cmd})
		series.room._move(f, Probe.DT)
		if f.deaths > before:
			probe.check(f.body.position.y < -8 and f.body.hp == 0 and f.respawn > 0, "fall recovery")
			return
	probe.check(false, "fall blocked at %s" % f.body.position)

func _physics_process(_dt: float) -> bool:
	if probe.actor.get_physics_process_delta_time() <= 0:
		return false
	series.setup(root, probe)
	probe.measure()
	series.series()
	var space := probe.actor.get_world_3d().direct_space_state
	var lane := PhysicsRayQueryParameters3D.create(Vector3(-20, 1.6, 0), Vector3(20, 1.6, 0), 512)
	probe.check(space.intersect_ray(lane).is_empty(), "open rooftop sightline")
	for side in [-1, 1]:
		_fall(side)
		lane.from = Vector3(16 * side, 1.6, 0)
		lane.to = Vector3(2, 1.6, 10)
		probe.check(not space.intersect_ray(lane).is_empty(), "indoor cover")
		lane.from = Vector3(0, 1.6, 4 * side)
		lane.to = Vector3(0, -10, 4 * side)
		probe.check(space.intersect_ray(lane).is_empty(), "floored courtyard")
	print("FAIL " if probe.errors else "PASS ", "roofs routes=", probe.paths, " failures=", probe.errors)
	quit(1 if probe.errors else 0)
	return true
