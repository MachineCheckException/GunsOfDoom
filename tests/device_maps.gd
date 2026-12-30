extends SceneTree
## Sample deployable surfaces along all three authored objective paths.
## The two orthogonal casts prove that the wall affects only its room.
const Layout = preload("res://logic/arena_layout.gd")
const Spawns = preload("res://logic/net_spawns.gd")
const Lab = preload("res://logic/arena_lab.gd")
const Devices = preload("res://logic/field_devices.gd")
const Gear = Devices.Gear
var layout := Layout.new()
var field := Devices.new()
var errors := 0
var count := 0
var accepted := 0
var space: PhysicsDirectSpaceState3D

func _check(ok: bool, why: String) -> void:
	if not ok:
		errors += 1
		push_error(why)

func _spawns(id: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	if id == Layout.FULL:
		for i in Spawns.POINTS.size():
			out.append(Spawns.feet(i))
	else:
		for i in Layout.DATA[id].SPAWNS.size():
			out.append(layout.feet(i))
	if id == Layout.LAB:
		for gate in Lab.WAVES:
			for p in gate:
				out.append(p)
		for p in Lab.DEFENDERS:
			out.append(p)
	return out

func _measure(id: int) -> void:
	var world := Layout.mask(id)
	var spawns := _spawns(id)
	var initial := count
	var passed := accepted
	field.configure(world | Devices.PRIVATE_LAYER,false,spawns,id == Layout.LAB)
	for p in spawns:
		var b := Vector4(p.x,p.y+.005,p.z,1.78)
		_check(not field.candidate(Gear.BARRIER,b,Vector3.RIGHT,{}).is_finite(),"blocked spawn %d" % id)
		if id == Layout.LAB:
			_check(not field.candidate(Gear.MINE,b,Vector3.RIGHT,{}).is_finite(),"trapped spawn")
	var objectives := Layout.objectives(id)
	var example := {}
	for path: Array in [objectives.route,objectives.to_a,objectives.to_b]:
		for i in range(1,path.size()):
			var a: Vector3 = path[i-1]
			var b: Vector3 = path[i]
			var dir := (b-a).normalized()
			var n := ceili(a.distance_to(b)/1.4)
			for j in n:
				var p := a.lerp(b,(j+.5)/n)
				var box := Vector4(p.x,p.y+.005,p.z,1.78)
				for way: Vector3 in [dir,-dir,dir.cross(Vector3.UP),dir.cross(Vector3.DOWN)]:
					count += 1
					var at := field.candidate(Gear.BARRIER,box,way,{1:box})
					if not at.is_finite():
						continue
					accepted += 1
					if example.is_empty():
						example = {"origin":box,"dir":Vector3(way.x,0,way.z).normalized(),"pos":at}
	print("arena ",id," viable sampled poses ",accepted - passed,"/",count-initial)
	_check(not example.is_empty(), "no placement on arena %d" % id)
	if example.is_empty():
		return
	_check(field.deploy(Gear.BARRIER,1,0,example.origin,example.dir,{1:example.origin}),"deployment mismatch")
	await physics_frame
	var middle: Vector3 = example.pos + Vector3.UP*.8
	var query := PhysicsRayQueryParameters3D.create(middle - example.dir*.78, middle + example.dir*.78,world)
	_check(space.intersect_ray(query).is_empty(),"body leaked %d" % id)
	query.collision_mask |= Devices.PRIVATE_LAYER
	var wall := space.intersect_ray(query)
	_check(not wall.is_empty() and wall.collider.collision_layer == Devices.PRIVATE_LAYER, "missing private body")
	field.forget(1)
	_check(space.intersect_ray(query).is_empty(),"delayed collision %d" % id)

func _initialize() -> void:
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	root.add_child(layout)
	root.add_child(field)
	for i in range(Layout.FULL, Layout.LAB+1):
		layout.configure(i,false)
		await physics_frame
		space = layout.get_world_3d().direct_space_state
		await _measure(i)
	print("FAIL " if errors else "PASS ", "device maps accepted=",accepted,"/",count," errors=",errors)
	quit(1 if errors else 0)
