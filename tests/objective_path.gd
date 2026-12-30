extends SceneTree
const Layout = preload("res://logic/arena_layout.gd")
const Route = preload("res://logic/objective_path.gd")
var checks := 0
var failed := false

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL objective path: ", message)
		failed = true

func _initialize() -> void:
	_drive.call_deferred()

func _drive() -> void:
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	var board := Layout.new()
	root.add_child(board)
	var route := Route.new()
	for arena in range(Layout.FULL, Layout.LAB + 1):
		board.configure(arena, false)
		await physics_frame
		var space := board.get_world_3d().direct_space_state
		var goals := Layout.objectives(arena)
		for a: Vector3 in [goals.red, goals.yellow]:
			for b: Vector3 in [goals.center, goals.a, goals.b]:
				var result := route.find(space, arena, a, b)
				_check(result.size() > 1, "verified lane %d" % arena)
				if result.is_empty():
					continue
				_check(result[0].is_equal_approx(a) and result[-1].distance_to(b) < 0.05, "start and finish")
				_check(result == route.find(space, arena, a, b), "cached route")
		_check(route.find(space, arena, goals.red + Vector3.UP * 30, goals.center).is_empty(), "wrong floor")
		_check(route.find(space, arena, goals.red, Vector3.INF).is_empty(), "bad target")
	var world := board.get_world_3d().direct_space_state
	var demo := Layout.objectives(Layout.LAB)
	_check(route.find(world, Layout.LAB, demo.red, demo.yellow).size() > 3, "take a corner")
	if not failed:
		print("PASS objective paths: ", checks, " checks, 10 arenas, surveyed lanes, disconnected starts")
	quit(1 if failed else 0)
