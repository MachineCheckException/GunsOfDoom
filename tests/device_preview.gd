extends SceneTree
const Slot = preload("res://logic/gear_slot.gd")
const Gear = Slot.Gear
const Devices = Slot.Hint.Devices
const Run = preload("res://logic/dust_run.gd")
const MASK := Run.RangeSession.MASK
var game: Run = preload("res://scenes/dust_run.tscn").instantiate()
var field := Devices.new()
var slot := Slot.new()
var used: Array[int] = []
var failures := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _key(down: bool, code := KEY_X) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	slot.handle(event)

func _press(at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 4
	event.pressed = down
	event.position = at
	slot.handle(event)

func _show() -> void:
	var actor := game.runner
	slot.preview(actor.eye(),-actor.camera.global_basis.z,game.get_world_3d().direct_space_state,MASK)

func _initialize() -> void:
	game.automated = true
	root.add_child(game)
	await process_frame
	game.begin_range()
	game.add_child(field)
	field.configure(MASK,true,PackedVector3Array(),true)
	game.get_node("Interface").add_child(slot)
	slot.bind(false,null)
	slot.placement(field,game.runner)
	slot.used.connect(func(kind: int): used.append(kind))
	await physics_frame
	var space := game.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0,.1,0),Vector3(0,.1,-2),MASK)
	for kind in [Gear.MINE,Gear.BARRIER]:
		slot.present(kind)
		_key(true)
		_show()
		_check(slot._marker.visible and slot._marker.valid, "no valid hint")
		_check(field.count() == 0 and space.intersect_ray(ray).is_empty(), "colliding preview")
		var at := slot._marker.global_position
		var b := Vector4(0,.005,0,1.78)
		_check(at.distance_to(field.candidate(kind,b,Vector3.FORWARD,{})) < .001, "server and preview pose")
		var first := slot._marker.mesh
		for i in 200:
			_show()
		_check(first == slot._marker.mesh and slot._marker._meshes.size() <= 4, "uncached mesh")
		_key(true,KEY_ESCAPE)
		_key(false)
		_check(not slot._marker.visible and used.is_empty(), "cancel")
		field.configure(MASK,true,PackedVector3Array([at]),true)
		_key(true)
		_show()
		_check(slot._marker.visible and not slot._marker.valid, "failed to signal protected spawn")
		slot.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		_key(false)
		_check(not slot._marker.visible and used.is_empty(), "lost focus")
		field.configure(MASK,true,PackedVector3Array(),true)
	if game.mobile:
		slot.bind(true,game.touch)
	else:
		var hand := Slot.Layout.new()
		hand.resize(slot.size,Rect2(Vector2.ZERO,slot.size))
		slot.bind(true,hand)
	slot.placement(field,game.runner)
	_press(slot.center,true)
	_show()
	_check(slot._marker.visible and slot._marker.valid, "lost mobile marker")
	var drag := InputEventScreenDrag.new()
	drag.index = 4
	drag.position = slot.cancel_area.get_center()
	slot.handle(drag)
	_check(not slot._marker.visible, "dragged into cancel")
	_press(drag.position,false)
	_check(used.is_empty(), "sent canceled intent")
	_press(slot.center,true)
	_show()
	_press(slot.center,false)
	_check(used == [Gear.BARRIER] and not slot._marker.visible, "release")
	slot.placement(null,null)
	await process_frame
	_check(field.get_child_count() == 0, "marker leak")
	print("FAIL " if failures else "PASS ", "device placement hint, input and geometry errors=",failures)
	quit(1 if failures else 0)
