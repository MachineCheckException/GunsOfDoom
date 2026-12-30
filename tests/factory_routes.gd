extends SceneTree
const Wood = preload("res://logic/wood_panel.gd")
const Geometry = preload("res://models/arenas/geometry.gd")
const Plan = preload("res://models/arenas/factory.gd")
const Data = preload("res://logic/arena_factory.gd")
const Probe = preload("res://tests/arena_traversal.gd")
const Series = preload("res://tests/arena_sparring.gd")
var probe := Probe.new()
var series := Series.new()

func _initialize() -> void:
	var map := Geometry.build(Plan.blocks(), 256)
	Wood.mount(map, Wood.FACTORY, PI * .5, 256, false)
	root.add_child(map)
	probe.setup(root, Data, 256)

func _physics_process(_dt: float) -> bool:
	if probe.actor.get_physics_process_delta_time() <= 0:
		return false
	series.setup(root, probe)
	probe.measure()
	series.series()
	var space := probe.actor.get_world_3d().direct_space_state
	var lane := PhysicsRayQueryParameters3D.create(Vector3(-24.4, 1.60, 0), Vector3(24.4, 1.6, 0), 256)
	probe.check(space.intersect_ray(lane).is_empty(), "hall sightline")
	for name: String in Data.SITES:
		var site: Vector3 = Data.SITES[name]
		lane.from = Vector3(0, 1.6, 0)
		lane.to = site + Vector3.UP
		probe.check(not space.intersect_ray(lane).is_empty(), "no cover from centre on " + name)
		for n in 16:
			var dir := Vector2.from_angle(n * TAU / 16.0)
			var p := site + Vector3(dir.x, 0, dir.y) * Data.RADIUS
			var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.78, p - Vector3.UP * .12, 256)
			var floor := space.intersect_ray(ray)
			probe.check(not floor.is_empty() and absf(floor.position.y - p.y) < .01, "site floor " + name)
	print("FAIL " if probe.errors else "PASS ", "factory routes=", probe.paths, " failures=", probe.errors)
	quit(1 if probe.errors else 0)
	return true
