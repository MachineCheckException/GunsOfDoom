extends SceneTree
const Geometry = preload("res://models/arenas/geometry.gd")
const Plan = preload("res://models/arenas/terminal.gd")
const Data = preload("res://logic/arena_terminal.gd")
const Probe = preload("res://tests/arena_traversal.gd")
const Series = preload("res://tests/arena_sparring.gd")
var probe := Probe.new()
var series := Series.new()

func _initialize() -> void:
	root.add_child(Geometry.build(Plan.blocks(), 128))
	probe.setup(root, Data, 128)

func _physics_process(_dt: float) -> bool:
	if probe.actor.get_physics_process_delta_time() <= 0:
		return false
	series.setup(root, probe)
	probe.measure()
	series.series()
	var space := probe.actor.get_world_3d().direct_space_state
	var eye := Data.SITES.C + Vector3.UP * 1.6
	for z in [-10.35, 10.35]:
		var ray := PhysicsRayQueryParameters3D.create(eye, Vector3(3.2, 1.5, z), 128)
		probe.check(space.intersect_ray(ray).is_empty() == (z > 0), "platform sector")
	print("FAIL " if probe.errors else "PASS ", "terminal routes=", probe.paths, " failures=", probe.errors)
	quit(1 if probe.errors else 0)
	return true
