extends SceneTree
## Independent collision layers model the client/server boundary with no
## transport, camera, device or live match required.
const Devices = preload("res://logic/field_devices.gd")
const Gear = Devices.Gear
const Layout = preload("res://logic/arena_layout.gd")
const Lab = preload("res://logic/arena_lab.gd")
const S := 1 << 16
const C := 1 << 17
const BASE := 1 << 11
const BOX := Vector4(4.9,.005,0,1.78)
const AT := Vector3(6.35,0,0)
const TEAMS := {0:0,1:0,2:1,3:1}
var devices := Devices.new()
var replica := Devices.new()
var arena := Layout.new()
var space: PhysicsDirectSpaceState3D
var events: Array[Dictionary] = []
var damage: Dictionary = {}
var checks := 0
var errors := 0
var spawns := PackedVector3Array()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(label)

func _hit(owner: int, victim: int, power: int, zone: int, at: Vector3, kind: int, id: int) -> void:
	_check(owner == 0 and kind == Gear.MINE and id == events.back().id, "wrong attribution")
	_check(zone == Gear.Zones.BODY and at.distance_to(AT + Vector3.UP*.16) < .001, "wrong impact")
	damage[victim] = power

func _deploy(slot := 0, feet := BOX, dir := Vector3.RIGHT, occupants := {}) -> bool:
	return devices.deploy(Gear.MINE,slot,0,feet,dir,occupants)

func _trace(mask: int) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(AT + Vector3.UP,AT + Vector3.UP*.02,mask))

func _solid(at: Vector3, dimensions: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = BASE
	var hull := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dimensions
	hull.shape = shape
	wall.add_child(hull)
	wall.position = at
	root.add_child(wall)
	return wall

func _placement() -> void:
	devices.configure(1,false,spawns,true)
	_check(not devices.can_deploy(Gear.MINE,0), "shared Dust layer")
	devices.configure(BASE | S,false,spawns,false)
	_check(not _deploy(), "deployed outside coop")
	devices.configure(BASE | S,false,spawns,true)
	_check(not _deploy(-1) and not _deploy(0,BOX,Vector3.UP), "invalid owner or direction")
	_check(not _deploy(0,Vector4(0,0,0,1.78)), "defender spawn")
	_check(not _deploy(0,Vector4(20.55,0,0,1.78)), "wave spawn")
	_check(not _deploy(0,Vector4(13.9,0,0,1.78)), "inside pump")
	_check(not _deploy(0,Vector4(4.9,.5,0,1.78)), "midair placement")
	_check(not _deploy(0,BOX,Vector3.RIGHT,{1:Vector4(6,0,0,1.78)}), "under a runner")
	var screen := _solid(AT - Vector3.RIGHT*.7 + Vector3.UP,Vector3(.06,2,2))
	await physics_frame
	_check(not _deploy(), "thin wall")
	screen.position = AT + Vector3.UP
	await physics_frame
	_check(not _deploy(), "low overhang")
	screen.position = AT + Vector3.UP*2.7
	await physics_frame
	_check(not _deploy(), "insufficient headroom")
	screen.queue_free()
	await process_frame
	await physics_frame
	_check(_deploy(0,BOX,Vector3(1,.42,0),{0:BOX}), "clear flat position")
	_check(not _deploy(0,Vector4(4.9,0,2,1.1)) and not _deploy(1), "one per owner or overlapping")
	_check(not ResourceLoader.has_cached("res://logic/device_visual.gd"), "rendering loaded on server")
	_check(devices.active() and devices.count() == 1 and events.size() == 1, "wrong signal count")
	var row: Dictionary = events.back()
	_check(row.pos.distance_to(AT) < .001 and row.vel.is_equal_approx(Vector3(1,20,0)), "origin, aim or HP")
	_check(row.ticks == 106 and row.op == Gear.FIELD, "wrong arming time")

func _replicate() -> void:
	_check(devices.snapshot(1).is_empty() and devices.snapshot(-1).is_empty(), "secret mine leaked")
	var packet := devices.snapshot(0)[0]
	_check(packet.owner == -1 and not packet.has("team") and packet.size() == 7, "unsanitized identity")
	_check(Devices.for_team(events[0],0) == packet and Devices.for_team(events[0],1).is_empty(), "filter mismatch")
	_check(replica.sync([packet]), "initial sync")
	await physics_frame
	var body: StaticBody3D = _trace(C).collider
	var contact := _trace(BASE | S)
	_check(body != contact.collider and _trace(1).is_empty() and _trace(BASE).is_empty(), "cross-room collision")
	_check(not devices.hit(_trace(C),100) and not replica.hit(_trace(C),100), "damage on replica")
	_check(replica.apply(packet) and replica.sync([packet]), "repeat state")
	_check(replica.get_child_count() == 1 and _trace(C).collider == body, "duplicate body")
	_check(not replica.sync([packet,packet]) and body.is_inside_tree(), "partial state replacement")
	for bad in [{}, {"op":Gear.FIELD}, {"id":99999,"kind":Gear.MINE,"op":Gear.END}]:
		_check(not replica.apply(bad), "bad record")
	for key in ["pos","ticks","vel","id","kind","op"]:
		var bad := packet.duplicate()
		bad[key] = Vector3.INF if key in ["pos","vel"] else -2
		_check(not replica.apply(bad), "bad field "+key)
	_check(devices.hit(contact,9), "valid hit")
	var update := Devices.for_team(events.back(),0)
	_check(update.vel.y == 11 and replica.apply(update), "missing HP update")
	replica.apply(packet)
	_check(replica._live[packet.id].hp == 11, "replayed repair")
	_check(devices.hit(contact,11) and devices.count() == 0 and damage.is_empty(), "shot must disarm")
	var clear := Devices.for_team(events.back(),0)
	_check(clear.op == Gear.CLEAR and replica.apply(clear), "missing clean-up")
	_check(not replica.apply(packet) and not replica.apply(clear) and replica.count() == 0, "resurrection or duplicate")
	await physics_frame
	_check(_trace(S | C).is_empty(), "collider survived disarm")

func _activation() -> void:
	_check(_deploy(), "second deployment")
	var row := devices.snapshot(0)[0]
	_check(replica.sync([row]), "second sync")
	var bodies := {0:BOX,1:Vector4(6,0,0,1.78),2:Vector4(AT.x,0,0,1.78),3:Vector4(AT.x,0,-1.62,1.78)}
	for i in Devices.MINE_ARM - 1:
		devices.step(bodies,TEAMS)
		replica.step(bodies,TEAMS)
	_check(devices.active() and damage.is_empty() and devices.snapshot(0)[0].ticks == 2, "early detonation")
	var friendly := {0:BOX,1:bodies[1]}
	devices.step(friendly,TEAMS)
	_check(events.back().ticks == 1 and events.back().op == Gear.FIELD, "no activation update")
	replica.apply(Devices.for_team(events.back(),0))
	_check(replica._live[row.id].model.armed and not replica._live[row.id].model.is_processing(), "inactive lamp")
	for i in 150:
		devices.step(friendly,TEAMS)
	_check(damage.is_empty(), "friendly detonation")
	devices.step(bodies,TEAMS)
	_check(not devices.active() and events.back().op == Gear.END, "not detonated")
	_check(damage.get(2) == 75 and damage.get(3) == 37 and damage.size() == 2, "wrong damage %s" % damage)
	_check(replica.apply(Devices.for_team(events.back(),0)) and not replica.active(), "stale active replica")
	_check(Devices.for_team(events.back(),1).is_empty(), "leaked detonation")
	await physics_frame
	_check(_trace(S | C).is_empty(), "collider survived explosion")

func _leave() -> void:
	_check(_deploy() and _deploy(1,Vector4(4.9,0,2.4,1.1)), "multiple owners")
	_check(replica.sync(devices.snapshot(0)) and replica.count() == 2, "full reconnect")
	var last := events.size()
	devices.forget(0)
	_check(events.size() == last+1 and events.back().op == Gear.CLEAR, "no leave cleanup")
	_check(replica.apply(Devices.for_team(events.back(),0)) and replica.count() == 1, "leave not propagated")
	devices.forget(1)
	_check(replica.sync(devices.snapshot(0)) and not replica.active(), "reconnect retained stale body")
	_check(_trace(S | C).is_empty(), "same-frame stale collider")
	_check(not devices.active(), "active after leave")

func _initialize() -> void:
	root.add_child(arena)
	root.add_child(devices)
	root.add_child(replica)
	devices.event.connect(func(row: Dictionary): events.append(row))
	devices.damage.connect(_hit)
	arena.configure(Layout.LAB,false)
	for p in Lab.DEFENDERS:
		spawns.append(p)
	for gate in Lab.WAVES:
		for p in gate:
			spawns.append(p)
	for i in Lab.SPAWNS.size():
		spawns.append(arena.feet(i))
	replica.configure(BASE | C,true,spawns,true,C)
	await physics_frame
	space = devices.get_world_3d().direct_space_state
	await _placement()
	await _replicate()
	await _activation()
	await _leave()
	print("FAIL " if errors else "PASS ", "mine placement, lifecycle, replication checks=",checks," errors=",errors)
	quit(1 if errors else 0)
