extends SceneTree
const Shapes = preload("res://logic/ordnance_mesh.gd")
const Gear = Shapes.Gear
const MASK := 1 << 14
var wall := StaticBody3D.new()
var failures := 0

func _initialize() -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10,4,.10)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0,0,-1.3)
	wall.collision_layer = MASK
	root.add_child(wall)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ordnance mesh ", message)

func _physics_process(_dt: float) -> bool:
	if wall.get_physics_process_delta_time() <= 0:
		return false
	var distinct := {}
	for kind in Shapes.COLORS:
		var mesh := Shapes.flight(kind)
		var count := mesh.get_faces().size() / 3
		_check(count > 10 and count <= 200 and mesh.get_surface_count() == 1, "mesh budget %d" % kind)
		_check(mesh.get_aabb().size.z >= .15 and mesh.get_aabb().size.z <= .56, "scale")
		distinct[hash(mesh.get_faces())] = true
	_check(distinct.size() == 7, "duplicate prop")
	var space := wall.get_world_3d().direct_space_state
	var pool := Shapes.fire(Vector3.ZERO, space, MASK)
	_check(pool.get_aabb().position.z >= -1.65, "fire across wall")
	var free := Shapes.fire(Vector3.ZERO, space, 1)
	_check(free.get_aabb().position.z <= -2.69, "wrong fire mask")
	var smoke := Shapes.smoke()
	var fringe := Shapes.vapor()
	_check(fringe.get_surface_count() == 1 and fringe.get_faces().size() == 172 * 6, "vapor shell")
	_check(smoke.height == Gear.SMOKE_RADIUS * 2 and smoke.radius == Gear.SMOKE_RADIUS, "wrong smoke volume")
	_check(smoke.get_surface_count() == 1 and free.get_surface_count() == 1, "field draw calls")
	print("FAIL " if failures else "PASS ", "ordnance meshes, errors=", failures)
	quit(1 if failures else 0)
	return true
