extends SceneTree
## Drive the real flight simulation and its independent renderer side by side.
const View = preload("res://logic/ordnance_view.gd")
const Gear = View.Gear
const MASK := 1 << 14
var system := Gear.new()
var view := View.new()
var camera := Camera3D.new()
var interface := CanvasLayer.new()
var sound := View.Sound.new()
var floor_body := StaticBody3D.new()
var space: PhysicsDirectSpaceState3D
var events: Array[Dictionary] = []
var failures := 0

func _box(center: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.position = center
	shape.shape = box
	floor_body.add_child(shape)

func _initialize() -> void:
	floor_body.collision_layer = MASK
	_box(Vector3(0,-.1,-8),Vector3(80,.2,70))
	_box(Vector3(0,2,-5),Vector3(8,4,.02))
	root.add_child(floor_body)
	root.add_child(camera)
	root.add_child(interface)
	sound.muted = true
	root.add_child(sound)
	root.add_child(view)
	camera.position = Vector3(0,1.58,0)
	view.mask = MASK
	view.bind(sound,camera,interface)
	system.event.connect(func(record:Dictionary):
		events.append(record)
		view.show_event(record))

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ordnance view ", why)

func _run(steps: int) -> void:
	for i in steps:
		system.step(space,MASK,{})
		view.tick(Gear.DT)

func _reset() -> void:
	system.reset()
	view.clear()
	events.clear()

func _flight() -> void:
	_reset()
	for quality in 3:
		view.quality = quality
		var id := system.launch(Gear.BOLT, 2, camera.position, Vector3.FORWARD)
		view.show_event(events.back())
		_check(view.count() == 1, "duplicate launch")
		_run(4)
		var server := system.snapshot()[0]
		_check(view._props[id].pos.distance_to(server.pos) < .001, "client velocity")
		_check(view._props[id].body.mesh == view._models[Gear.BOLT], "missing flight rig")
		_run(4)
		_check(view.count() == 0 and view.trails.bursts.size() == 1, "impact")
		view.show_event(events.back())
		view.show_event(events[0])
		_check(view.count() == 0 and view.trails.bursts.size() == 1, "out-of-order event")
		_run(36)
		_check(not view.active(), "stuck burst")

func _shots() -> void:
	_reset()
	view.preview(Gear.FRAG, camera.position,Vector3.FORWARD,space,MASK)
	var arc := view.trails.arc
	_check(arc.size() > 5 and absf(arc[-1].z+4.99) < .002, "arc crossed wall")
	view.tick(Gear.DT)
	view.hide_preview()
	view.tick(Gear.DT)
	_check(not view.active() and view.trails.arc.is_empty(), "preview not dismissed")
	system.launch(Gear.FRAG,0,Vector3(2,1,-1),Vector3.DOWN)
	_run(80)
	_check(view.overlay.warning == Gear.FRAG and view.overlay.tenths > 0, "missing warning")
	view.sync(system.snapshot())
	_check(view.count() == 1, "no correction")
	_run(Gear.FRAG_FUSE - 80)
	_check(view.count() == 0 and view.overlay.warning == 0, "warning survived explosion")
	_reset()
	system.launch(Gear.FRAG,0,Vector3(0,1,-6),Vector3.DOWN)
	_run(50)
	_check(view.overlay.warning == 0, "warning revealed concealed grenade")
	_reset()
	system.launch(Gear.FRAG,0,Vector3(0,1,1),Vector3.DOWN)
	_run(50)
	_check(view.overlay.warning == Gear.FRAG, "missing rear warning")
	system.forget(0)
	view.tick(Gear.DT)
	_check(view.count() == 0 and view.overlay.warning == 0, "forgotten grenade")
	view.flash(Gear.FLASH_LIMIT + 500)
	view.tick(Gear.DT)
	_check(view.overlay.shade > .9, "no dark veil")
	for i in Gear.FLASH_LIMIT+1:
		view.tick(Gear.DT)
	_check(view.overlay.shade == 0 and not view.active(), "permanent veil")

func _fields() -> void:
	_reset()
	system.launch(Gear.SMOKE, 3, Vector3(0,1,-1), Vector3.DOWN)
	system.launch(Gear.FIRE, 4, Vector3(6,1,-2), Vector3.DOWN)
	_run(Gear.SMOKE_FUSE)
	var state := system.snapshot()
	_check(view.count() == 2 and view.overlay.smoke, "missing inside-smoke overlay")
	view.sync(state)
	_check(view.count() == 2 and view.trails.bursts.is_empty(), "replayed terminal effects")
	camera.position.x = 5.2
	view.tick(Gear.DT)
	_check(not view.overlay.smoke and view.overlay.warning == Gear.FIRE, "warning after leaving smoke")
	for quality in 3:
		view.quality = quality
		var a := Vector3(0,1,5)
		var b := Vector3(0,1,-8)
		_check(view.obscured(a,b) and system.obscured(a,b), "quality changed visibility")
		_check(not view.obscured(a+Vector3.RIGHT*3.51,b+Vector3.RIGHT*3.51), "expanded smoke")
	system.forget(3)
	_check(not view.obscured(Vector3.ZERO,Vector3.FORWARD*5), "stuck smoke")
	view.sync([])
	_check(view.count() == 0 and not view.active() and not view.overlay.smoke, "empty sync")

func _physics_process(_dt: float) -> bool:
	if view.get_physics_process_delta_time() <= 0:
		return false
	space = view.get_world_3d().direct_space_state
	_flight()
	_shots()
	_fields()
	view.clear()
	print("FAIL " if failures else "PASS ", "ordnance view, errors=", failures)
	quit(1 if failures else 0)
	return true
