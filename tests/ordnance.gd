extends SceneTree
## Real Godot physics with a 12 mm sheet (one 45 m/s step is 643 mm), a
## separate partial cover and a stationary floor. No graphics or network.
const Ordnance = preload("res://logic/ordnance.gd")
const Zones = preload("res://logic/hit_zones.gd")
const MASK := 1 << 14
var system := Ordnance.new()
var world := StaticBody3D.new()
var space: PhysicsDirectSpaceState3D
var events: Array[Dictionary] = []
var impacts: Array[Dictionary] = []
var failures := 0

func _box(center: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.position = center
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	world.add_child(shape)

func _initialize() -> void:
	world.collision_layer = MASK
	_box(Vector3(0, -.1, -50), Vector3(80, .2, 150))
	_box(Vector3(10, 2, -5), Vector3(5, 4, .012))
	_box(Vector3(20, 2, -5), Vector3(5, 4, .012))
	_box(Vector3(20, .52, -4.25), Vector3(5, 1.04, .03))
	root.add_child(world)
	system.event.connect(func(record: Dictionary): events.append(record))
	system.damage.connect(func(src: int, dst: int, power: int, zone: int, at: Vector3, kind: int, id: int):
		impacts.append({"src":src, "dst":dst, "power":power, "zone":zone, "point":at, "kind":kind, "id":id}))

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ordnance ", why)

func _reset() -> void:
	events.clear()
	impacts.clear()
	system.reset()

func _run(steps: int, boxes: Dictionary, teams: Dictionary = {}, mask := MASK) -> void:
	for i in steps:
		system.step(space, mask, boxes, teams)

func _bolt() -> void:
	for j in 3:
		_reset()
		var p := Vector3(0, [1.1, 1.6, .39][j], 0)
		var id := system.launch(Ordnance.BOLT, 2, p, Vector3.FORWARD)
		var targets := {3: Vector4(0, 0, -22.5, 1.78), 4: Vector4(0, 0, -25, 1.78)}
		_check(id > 0 and events.size() == 1 and events[0].op == Ordnance.SPAWN, "launch")
		_run(34, targets)
		_check(impacts.is_empty() and system.count() == 1, "premature hit")
		var snapshot := system.snapshot()
		_check(is_equal_approx(snapshot[0].pos.z, -34 * 45.0 / 70), "speed")
		snapshot[0].pos = Vector3.ZERO
		_run(20, targets)
		_check(events.size() == 2 and events.back().id == id and events.back().op == Ordnance.END, "duplicate terminal")
		_check(impacts.size() == 1 and impacts[0].dst == 3 and impacts[0].zone == j, "zone or enemy order %d" % j)
		_check(impacts.size() == 1 and impacts[0].power == Ordnance.direct_damage(Ordnance.BOLT,22.5,j), "zone damage")
		_check(not system.active(), "stuck bolt")
	_reset()
	system.launch(Ordnance.BOLT, 0, Vector3(0, 1, 0), Vector3.FORWARD)
	for i in 60:
		system.step(space, MASK, {1:Vector4((i+1)*2.4/70, 0, -22.5, 1.78)})
	_check(impacts.is_empty(), "movement after launch ignored")
	_run(500, {})
	_check(not system.active(), "infinite bolt lifetime")
	_reset()
	var victim := {4:Vector4(10, 0, -5.8, 1.78)}
	for layer in [MASK, 1]:
		system.launch(Ordnance.BOLT, 0, Vector3(10, 1, 0), Vector3.FORWARD)
		_run(15, victim, {}, layer)
		_check(impacts.size() == int(layer == 1), "tunnelling or wrong mask")
	_reset()
	system.launch(Ordnance.BOLT, 1, Vector3(0,1,0), Vector3.FORWARD, 0)
	_run(20, {1:Vector4(0,0,0,1.78),2:Vector4(0,0,-1,1.78),3:Vector4(0,0,-2,1.78)}, {2:0,3:1})
	_check(impacts.size() == 1 and impacts[0].dst == 3, "ally intercepted bolt")

func _hammer() -> void:
	_reset()
	system.launch(Ordnance.HAMMER, 0, Vector3(0,1,0), Vector3.FORWARD, 1)
	_run(4, {})
	_check(system.snapshot()[0].pos.y < 1 and system.snapshot()[0].vel.y < 0, "missing arc")
	_run(20, {1:Vector4(0,0,-3.2,1.78)})
	_check(impacts.size() == 1 and impacts[0].power == 80, "direct damage")
	_reset()
	system.launch(Ordnance.HAMMER, 0, Vector3(10,1.33,0), Vector3.FORWARD, 1)
	var boxes := {0: Vector4(10,0,-3.5,1.78), 1:Vector4(10,0,-5.7,1.78),
			2:Vector4(10.9,0,-4,1.78), 3:Vector4(11,0,-4.3,1.78), 4:Vector4(6.99,0,-4.95,1.78)}
	_run(70, boxes, {0:1, 1:0, 2:1, 3:0, 4:0})
	var seen := {}
	for hit in impacts:
		seen[hit.dst] = hit.power
	_check(impacts.size() == 2 and seen.get(0, 0) in [40,41] and seen.get(3,0) > 40,
			"splash, owner, friendly fire, cover or radius %s" % seen)
	_check(events.size() == 2, "duplicate blast")
	_reset()
	system.launch(Ordnance.HAMMER, 0, Vector3(20,1.33,0), Vector3.FORWARD)
	_run(50, {1:Vector4(20.8,0,-3.5,1.78)})
	_check(impacts.size() == 1 and impacts[0].power > 0 and impacts[0].power < 35, "partial cover")

func _knife() -> void:
	for hits in [false, true]:
		_reset()
		system.launch(Ordnance.KNIFE, 3, Vector3(10,1.26,0), Vector3.FORWARD)
		_check(not system.can_launch(Ordnance.KNIFE, 3), "duplicate knife")
		_run(140, {1:Vector4(10,0,-4,1.78)} if hits else {})
		_check(impacts.size() == int(hits), "knife contact")
		_check(events.size() == 2 and events[1].op == Ordnance.END and absf(events[1].pos.y) < .001, "pickup position")

func _limits() -> void:
	_reset()
	for kind in [-1, 1, 7, Ordnance.MEDKIT, Ordnance.BARRIER, 100000]:
		_check(not system.launch(kind, 0, Vector3.UP, Vector3.FORWARD), "accepted non-projectile")
	_check(not system.launch(Ordnance.BOLT, 0, Vector3.INF, Vector3.FORWARD), "invalid start")
	_check(not system.launch(Ordnance.BOLT, 0, Vector3.UP, Vector3.ZERO), "invalid velocity")
	for i in Ordnance.CAP:
		_check(system.launch(Ordnance.BOLT, i / Ordnance.PER_OWNER, Vector3.UP, Vector3.FORWARD) > 0, "lower cap")
	_check(not system.can_launch(Ordnance.BOLT, 99), "global cap")
	system.forget(0)
	_check(system.count() == Ordnance.CAP - Ordnance.PER_OWNER and events.back().op == Ordnance.CLEAR, "departure")
	_check(not system.can_launch(Ordnance.BOLT, 1) and system.can_launch(Ordnance.BOLT, 0), "owner cap")
	system.reset()
	_check(system.snapshot().is_empty(), "snapshot leak")

func _physics_process(_dt: float) -> bool:
	if world.get_physics_process_delta_time() <= 0:
		return false
	space = world.get_world_3d().direct_space_state
	_bolt()
	_hammer()
	_knife()
	_limits()
	print("FAIL " if failures else "PASS ", "ordnance flight, errors=", failures)
	quit(1 if failures else 0)
	return true
