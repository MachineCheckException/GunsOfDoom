extends SceneTree
## Fixed exposure, opposite views, vertical separation and extinguishing.
const Gear = preload("res://logic/ordnance.gd")
const MASK := 1 << 14
var system := Gear.new()
var world := StaticBody3D.new()
var space: PhysicsDirectSpaceState3D
var events: Array[Dictionary] = []
var damage: Dictionary = {}
var blinded: Dictionary = {}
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
	system.damage.connect(func(_src: int, dst: int, power: int, zone: int, _point: Vector3, kind: int, _id: int):
		_check(kind == Gear.FIRE and zone == 0, "wrong damage origin")
		damage[dst] = damage.get(dst, 0) + power)
	system.blinded.connect(func(dst: int, ticks: int): blinded[dst] = ticks)

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL fields ", why)

func _run(ticks: int, targets: Dictionary = {}, looks: Dictionary = {}) -> void:
	for i in ticks:
		system.step(space, MASK, targets, {}, looks)

func _reset() -> void:
	system.reset()
	events.clear()
	damage.clear()
	blinded.clear()

func _fire() -> void:
	var boxes := {0:Vector4(0,0,0,1.78), 1:Vector4(2.1,0,0,1.78), 2:Vector4(2.8,0,0,1.78),
			3:Vector4(0,0,-1.2,1.78), 4:Vector4(0,2.1,0,1.78)}
	var id := system.launch(Gear.FIRE, 0, Vector3.UP, Vector3.DOWN)
	system.launch(Gear.FIRE, 1, Vector3.UP, Vector3.DOWN)
	_run(10, boxes)
	_check(system.count() == 2 and events.back().op == Gear.FIELD, "no field")
	var active := system.snapshot()[0]
	_check(active.id == id and active.ticks > 340, "fire snapshot")
	_check(damage == {0:10,1:10}, "wall, height, radius or stacking %s" % damage)
	_run(active.ticks - 1, boxes)
	_check(system.count() == 2 and damage == {0:100,1:100}, "five seconds or fixed cadence")
	_run(1, boxes)
	_check(not system.active() and events.back().op == Gear.CLEAR, "fire expiry")
	_reset()
	system.launch(Gear.FIRE, 0, Vector3.UP, Vector3.DOWN)
	_run(10, boxes)
	_run(500, {})
	_check(damage == {0:10,1:10}, "damage followed escaped player")

func _smother() -> void:
	_reset()
	system.launch(Gear.FIRE, 0, Vector3.UP, Vector3.DOWN)
	system.launch(Gear.SMOKE, 1, Vector3.UP, Vector3.DOWN)
	_run(Gear.SMOKE_FUSE, {0:Vector4(0,0,0,1.78)})
	_check(system.count() == 1 and events.back().kind == Gear.FIRE and events.back().op == Gear.CLEAR, "smoke missed fire")
	var old: int = damage.get(0, 0)
	system.launch(Gear.FIRE, 3, Vector3.UP, Vector3.DOWN)
	_run(150, {0:Vector4(0,0,0,1.78)})
	_check(system.count() == 1 and damage.get(0) == old and old > 0, "ignition inside smoke")
	system.launch(Gear.FIRE, 4, Vector3(0,1,-1.75), Vector3.DOWN)
	_run(20)
	_check(system.count() == 2, "smoke extinguished through wall")

func _flash() -> void:
	_reset()
	var boxes := {0:Vector4(0,0,1,1.78), 1:Vector4(0,0,1,1.78), 2:Vector4(0,0,-1.2,1.78),
			3:Vector4(1,0,9,1.78), 4:Vector4(0,0,15,1.78)}
	var sight := (Vector3(0,.055,0) - Vector3(0,1.58,1)).normalized()
	var looks := {0:sight, 1:-sight, 2:Vector3.BACK, 3:Vector3.FORWARD, 4:Vector3.FORWARD}
	system.launch(Gear.FLASH, 0, Vector3.UP, Vector3.DOWN)
	_run(Gear.FLASH_FUSE - 1, boxes, looks)
	_check(blinded.is_empty(), "premature flash")
	_run(1, boxes, looks)
	_check(blinded.get(0) == Gear.FLASH_TICKS and blinded.get(1,999) < 30 and blinded.get(3,999) < 80,
			"angle or distance %s" % blinded)
	_check(not blinded.has(2) and not blinded.has(4), "flash through wall or outside radius")
	system.launch(Gear.FLASH, 0, Vector3.UP, Vector3.DOWN)
	_run(Gear.FLASH_FUSE, boxes, looks)
	_check(system.flash_left(0) == Gear.FLASH_LIMIT - Gear.FLASH_FUSE, "chain not capped")
	_run(Gear.FLASH_LIMIT - Gear.FLASH_FUSE)
	_check(system.flash_left(0) == 0, "permanent veil")
	_run(Gear.FLASH_GRACE)
	_check(not system.active(), "stale flash protection")
	_reset()
	system.launch(Gear.SMOKE, 3, Vector3.UP, Vector3.DOWN)
	_run(Gear.SMOKE_FUSE)
	system.launch(Gear.FLASH, 0, Vector3.UP, Vector3.DOWN)
	_run(Gear.FLASH_FUSE, boxes, looks)
	_check(blinded.is_empty(), "flash through smoke")
	system.forget(3)
	system.launch(Gear.FLASH, 0, Vector3.UP, Vector3.DOWN)
	_run(Gear.FLASH_FUSE, boxes, looks)
	_check(system.flash_left(0) > 0, "missing flash after smoke")
	system.forget(0)
	_check(system.flash_left(0) == 0, "stale flash after leave")

func _physics_process(_dt: float) -> bool:
	if world.get_physics_process_delta_time() <= 0:
		return false
	space = world.get_world_3d().direct_space_state
	_fire()
	_smother()
	_flash()
	print("FAIL " if failures else "PASS ", "ordnance fields, errors=", failures)
	quit(1 if failures else 0)
	return true
