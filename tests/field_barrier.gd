extends "res://tests/field_mine.gd"
## Authoritative and replica layers share a test floor. The production
## controller walks both bypasses without jumping or vaulting.
const Runner = Devices.Runner
const Cmd = preload("res://logic/controls.gd")
const Sound = preload("res://logic/sound.gd")
const Wood = preload("res://logic/wood_panel.gd")
var actor: Runner
var audio := Sound.new()

func _cover(slot := 0, feet := BOX, dir := Vector3.RIGHT, occupants := {}) -> bool:
	return devices.deploy(Gear.BARRIER,slot,-1,feet,dir,occupants)

func _ray(height: float, mask: int) -> Dictionary:
	return Wood.trace(space,PhysicsRayQueryParameters3D.create(AT + Vector3(-2,height,0),
			AT + Vector3(2,height,0),mask),1)

func _places() -> void:
	devices.configure(BASE | S,false,PackedVector3Array([AT]),false)
	_check(not _cover(), "spawn protection")
	devices.configure(BASE | S,false,spawns,false)
	_check(not devices.can_deploy(Gear.MINE,0) and devices.can_deploy(Gear.BARRIER,0), "barrier-only mode")
	_check(not _cover(0,BOX,Vector3.RIGHT,{1:Vector4(AT.x+.02,0,.98,1.1)}), "folded around teammate")
	_check(not _cover(0,Vector4(4.9,0,5.25,1.78)), "escape over edge")
	var door := []
	for side: int in [-1,1]:
		door.append(_solid(AT + Vector3(0,1.4,side*1.22),Vector3(1,2.8,.4)))
	await physics_frame
	_check(not _cover(), "plugged a 2.04 m doorway")
	door[0].queue_free()
	await process_frame
	await physics_frame
	_check(not _cover(), "one side pinched")
	door[1].queue_free()
	await process_frame
	await physics_frame
	for i in 16:
		var dir := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/16)
		var feet := AT - dir*Devices.OFFSET
		var b := Vector4(feet.x,feet.y+.005,feet.z,1.78)
		var placement := devices.candidate(Gear.BARRIER,b,dir,{0:b})
		_check(placement.distance_to(AT) < .001, "angle %d" % i)
	_check(_cover(), "flat unobstructed floor")
	_check(not _cover(1,Vector4(4.9,0,2.2,1.78)), "narrow gap between two new covers")
	_check(not _cover(0,Vector4(4.9,0,3.8,1.1)), "multiple walls per player")

func _move(point: Vector3, low: bool, frames := 128) -> bool:
	var cmd := Cmd.new()
	cmd.crouch = low
	for i in frames:
		var d := Vector2(point.x - actor.position.x,point.z - actor.position.z)
		if d.length() < .123:
			return true
		actor.yaw = d.angle()
		cmd.move.x = clampf(d.length()*2,.28,1)
		actor.run_tick(cmd,Gear.DT,audio)
	return false

func _bypass() -> void:
	var start := Vector3(BOX.x,BOX.y,BOX.z)
	var end := AT + Vector3.RIGHT*1.45
	for layer in [S,C]:
		actor.world_mask(BASE | layer)
		for low in [false,true]:
			actor.reset(start)
			_check(not _move(end,low,96) and actor.position.x < AT.x-.49, "walk through solid body")
			for side: int in [-1,1]:
				actor.reset(start)
				_check(_move(AT+Vector3(-.84,0,1.41*side),low), "near corner")
				_check(_move(AT+Vector3(.84,0,1.41*side),low), "bypass")
				_check(_move(end,low), "far corner")

func _bullet_test() -> void:
	var rows := devices.snapshot(1)
	_check(rows.size() == 1 and rows == devices.snapshot(-1) and rows == devices.snapshot(0), "public collision")
	var row := rows[0]
	_check(row.owner == -1 and not row.has("team") and row.vel.y == 180 and row.ticks == 1260, "wire identity or limits")
	_check(replica.sync(rows), "first sync")
	await physics_frame
	_check(_ray(Runner.LOW_EYE,1 | BASE).is_empty(), "visible in shared room")
	for layer in [S,C]:
		var contact := _ray(Runner.LOW_EYE,layer)
		_check(not contact.is_empty() and not contact.has("wood"), "failed low cover")
		_check(_ray(Runner.EYE,layer).is_empty(), "obstructed standing eye")
	var body: StaticBody3D = _ray(Runner.LOW_EYE,C).collider
	_check(replica.sync(rows) and replica.apply(row), "snapshot or delta repeat")
	_check(body == _ray(Runner.LOW_EYE,C).collider and replica.count() == 1, "duplicate collision")
	_bypass()
	for i in 8:
		var contact := _ray(Runner.LOW_EYE,S)
		_check(devices.hit(contact,22), "server hit %d" % i)
		var update := Devices.for_team(events.back(),1)
		_check(replica.apply(update) and update.vel.y == 180 - (i+1)*22, "lost HP change")
	_check(devices.active() and replica._live[row.id].hp == 4, "early destruction")
	var lamp: MeshInstance3D = replica._live[row.id].model._lamp
	_check(lamp.scale.x > 0 and lamp.scale.x < .03, "stale integrity light")
	_check(devices.hit(_ray(Runner.LOW_EYE,S),22), "last hit")
	var clear := Devices.for_team(events.back(),1)
	_check(clear.op == Gear.CLEAR and clear.vel.y == 0 and replica.apply(clear), "missing destruction")
	_check(_ray(Runner.LOW_EYE,S|C).is_empty(), "ghost after destruction")
	_check(not replica.apply(row), "stale resuscitation")

func _timer() -> void:
	_check(_cover(), "rebuild after destruction")
	_check(replica.sync(devices.snapshot(0)), "rebuild replication")
	for i in Devices.BARRIER_TICKS - Devices.BARRIER_WARNING:
		devices.step({},{})
	var warning := Devices.for_team(events.back(),0)
	_check(warning.ticks == 210 and replica.apply(warning), "warning timing")
	_check(replica._live[warning.id].model.is_processing(), "inactive warning")
	for i in Devices.BARRIER_WARNING - 1:
		devices.step({},{})
	_check(devices.active() and devices.snapshot()[0].ticks == 1, "early expiry")
	devices.step({},{})
	_check(not devices.active() and Devices.for_team(events.back(),0).op == Gear.CLEAR, "late expiry")
	_check(replica.sync([]) and not replica.active(), "stale reconnect")
	_check(_cover() and _cover(1,Vector4(4.9,0,3.4,1.78)), "independent owners")
	_check(replica.sync(devices.snapshot()), "two owners snapshot")
	devices.forget(0)
	_check(replica.apply(Devices.for_team(events.back(),1)) and replica.count() == 1, "owner leave failed")
	devices.forget(1)
	_check(replica.apply(Devices.for_team(events.back(),1)) and not replica.active(), "second leave failed")

func _initialize() -> void:
	root.add_child(arena)
	root.add_child(devices)
	root.add_child(replica)
	devices.event.connect(func(row: Dictionary): events.append(row))
	replica.configure(BASE | C,true,spawns,false,C)
	var player := preload("res://scenes/player.tscn").instantiate()
	player.set_script(Runner)
	actor = player
	audio.muted = true
	root.add_child(actor)
	root.add_child(audio)
	_solid(Vector3(2,-.25,0),Vector3(20,.5,12))
	await physics_frame
	space = devices.get_world_3d().direct_space_state
	await _places()
	await _bullet_test()
	_timer()
	print("FAIL " if errors else "PASS ", "barrier deployment, bypass, durability, expiry checks=",checks," errors=",errors)
	quit(1 if errors else 0)
