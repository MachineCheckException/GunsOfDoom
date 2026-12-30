extends SceneTree
## Baseline for the symmetric terminal before opening the container route.
const Geometry = preload("res://models/arenas/geometry.gd")
const Plan = preload("res://models/arenas/terminal.gd")
const Data = preload("res://logic/arena_terminal.gd")
const Probe = preload("res://tests/arena_traversal.gd")
var probe := Probe.new()

func _initialize() -> void:
	root.add_child(Geometry.build(Plan.blocks(true), 128, true))
	probe.setup(root, Data, 128, true)

func _physics_process(_dt: float) -> bool:
	if probe.actor.get_physics_process_delta_time() <= 0:
		return false
	probe.measure()
	print("FAIL " if probe.errors else "PASS ", "terminal gray routes=", probe.paths, " failures=", probe.errors)
	quit(1 if probe.errors else 0)
	return true
