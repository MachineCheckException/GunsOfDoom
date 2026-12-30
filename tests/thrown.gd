extends SceneTree
## Hand-thrown ordnance uses world collisions but never teleports to the
## requested destination. Exercise real fuses, occlusion and reconnection.
const Gear = preload("res://logic/ordnance.gd")
const MASK := 1 << 14
var system := Gear.new()
var world := StaticBody3D.new()
var space: PhysicsDirectSpaceState3D
var events: Array[Dictionary] = []
var damage: Dictionary = {}
var failures := 0

func _box(center: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.position = center
	shape.shape = box
	world.add_child(shape)

func _initialize() -> void:
	world.collision_layer = MASK
	_box(Vector3(0, -.1, -8), Vector3(80, .2, 70))
	_box(Vector3(0, 3, -1), Vector3(6, 6, .04))
	root.add_child(world)
	system.event.connect(func(record: Dictionary): events.append(record))
	system.damage.connect(func(_src: int, dst: int, power: int, _zone: int, _point: Vector3, _kind: int, _id: int):
		damage[dst] = damage.get(dst, 0) + power)

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL thrown ", why)

func _run(ticks: int, targets: Dictionary = {}, teams: Dictionary = {}) -> void:
	for i in ticks:
		system.step(space, MASK, targets, teams)

func _reset() -> void:
	system.reset()
	events.clear()
	damage.clear()

func _frag() -> void:
	var boxes := {0:Vector4(0,0,0,1.78), 1:Vector4(2,0,0,1.78), 2:Vector4(4,0,0,1.78),
			3:Vector4(0,0,-1.2,1.78), 4:Vector4(-1,0,0,1.78)}
	var teams := {0:0, 1:1, 2:1, 3:1, 4:0}
	var id := system.launch(Gear.FRAG, 0, Vector3.UP*1.6, Vector3.DOWN, 0)
	_run(174, boxes, teams)
	var snapshot := system.snapshot()
	_check(snapshot.size() == 1 and snapshot[0].ticks == 1, "wrong fuse")
	_check(events.size() > 2 and events.back().op == Gear.BOUNCE and events.back().vel.is_zero_approx(), "did not settle")
	_check(damage.is_empty(), "premature damage")
	_run(1, boxes, teams)
	_check(not system.active() and events.back().op == Gear.END and events.back().id == id, "terminal")
	_check(damage == {0:90, 1:45}, "self, radius, wall, allies or falloff %s" % damage)
	_run(500, boxes, teams)
	_check(damage == {0:90, 1:45}, "duplicate explosion")
	_reset()
	system.friendly_fire = true
	system.launch(Gear.FRAG, 0, Vector3.UP, Vector3.DOWN, 0)
	_run(175, boxes, teams)
	_check(damage.has(4), "friendly-fire flag")
	_reset()
	system.launch(Gear.FRAG, 2, Vector3.UP, Vector3.FORWARD)
	_run(6)
	_check(events.size() > 1 and events[1].op == Gear.BOUNCE and events[1].vel.z > 0, "wall reflection")
	_check(system.snapshot()[0].pos.z > -.99, "tunnelled through wall")

func _smoke() -> void:
	_reset()
	var id := system.launch(Gear.SMOKE, 3, Vector3(10,1,0), Vector3.DOWN)
	var start := Vector3(10,1,5)
	var end := Vector3(10,1,-5)
	_run(Gear.SMOKE_FUSE - 1)
	_check(not system.obscured(start, end), "premature smoke")
	_run(1)
	var cloud := system.snapshot()[0]
	_check(cloud.op == Gear.FIELD and cloud.ticks == 700 and cloud.id == id, "missing field")
	var center: Vector3 = cloud.pos
	_check(system.obscured(start, end) and system.obscured(center, center), "inside smoke")
	_check(system.obscured(center + Vector3.RIGHT * 3.49, center + Vector3.RIGHT * 7), "missing rim")
	_check(not system.obscured(center + Vector3.RIGHT * 3.51, center + Vector3.RIGHT * 7), "oversized smoke")
	_check(not system.obscured(start, start + Vector3.BACK), "behind camera")
	system.launch(Gear.BOLT, 2, start, Vector3.FORWARD)
	_run(20, {1:Vector4(10,0,-5,1.78)})
	_check(damage.get(1) == 80, "smoke blocked projectile")
	_run(679)
	_check(system.obscured(start, end) and system.snapshot()[0].ticks == 1, "short smoke")
	_run(1)
	_check(not system.active() and not system.obscured(start,end) and events.back().op == Gear.CLEAR, "stale smoke")
	_reset()
	system.launch(Gear.SMOKE, 3, Vector3(10,1,0), Vector3.DOWN)
	_run(Gear.SMOKE_FUSE)
	system.forget(3)
	_check(not system.obscured(start,end) and system.snapshot().is_empty(), "leftover field")
	_reset()
	system.launch(Gear.FRAG, 3, Vector3(10,1,0), Vector3.DOWN)
	_run(174)
	system.forget(3)
	_run(20, {1:Vector4(10,0,0,1.78)})
	_check(damage.is_empty() and events.back().op == Gear.CLEAR, "orphan damage")

func _physics_process(_dt: float) -> bool:
	if world.get_physics_process_delta_time() <= 0:
		return false
	space = world.get_world_3d().direct_space_state
	_frag()
	_smoke()
	print("FAIL " if failures else "PASS ", "thrown, errors=", failures)
	quit(1 if failures else 0)
	return true
