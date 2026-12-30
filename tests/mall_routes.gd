extends SceneTree
const Geometry = preload("res://models/arenas/geometry.gd")
const Plan = preload("res://models/arenas/mall.gd")
const Data = preload("res://logic/arena_mall.gd")
const Probe = preload("res://tests/arena_traversal.gd")
const Series = preload("res://tests/arena_sparring.gd")
var probe := Probe.new()
var series := Series.new()

func _initialize() -> void:
	root.add_child(Geometry.build(Plan.blocks(), 1024))
	probe.setup(root, Data, 1024)

func _physics_process(_dt: float) -> bool:
	if probe.actor.get_physics_process_delta_time() <= 0:
		return false
	series.setup(root, probe)
	probe.measure()
	series.series()
	var space := probe.actor.get_world_3d().direct_space_state
	for floor_y in [0.0, 3.0]:
		var ray := PhysicsRayQueryParameters3D.create(Vector3(-7.3, floor_y + 1.6, -9.5), Vector3(7.3, floor_y + 1.6, -9.5), 1024)
		probe.check(space.intersect_ray(ray).is_empty(), "blocked level %s" % floor_y)
		ray.from = Vector3(0, floor_y + 1.6, -9.5)
		ray.to = Vector3(0, floor_y - .08, -9.5)
		var floor := space.intersect_ray(ray)
		probe.check(not floor.is_empty() and absf(floor.position.y - floor_y) < .01, "missing floor %s" % floor_y)
	var level_ray := PhysicsRayQueryParameters3D.create(Vector3(0, 4.6, -9.5), Vector3(0, 1.6, -9.5), 1024)
	probe.check(not space.intersect_ray(level_ray).is_empty(), "shot between floors")
	print("FAIL " if probe.errors else "PASS ", "mall routes=", probe.paths, " failures=", probe.errors)
	quit(1 if probe.errors else 0)
	return true
