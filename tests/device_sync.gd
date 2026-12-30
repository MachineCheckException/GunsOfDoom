extends SceneTree
## The actual packet codec carries simultaneous projectiles and fixed
## equipment. Exercise two recipient teams in separate collision layers.
const Devices = preload("res://logic/field_devices.gd")
const Gear = Devices.Gear
const Packet = preload("res://logic/device_wire.gd")
var sends: Array[Dictionary] = []
var server := Devices.new()
var ally := Devices.new()
var observer := Devices.new()
var shots := Gear.new()
var checks := 0
var errors := 0

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(label)

func _sync(team: int) -> void:
	var visible := server.snapshot(team)
	var data := Packet.pack(shots.snapshot() + visible)
	var active := Packet.unpack(data)
	_check(active.get("op") == Packet.SYNC and active.get("records",[]).size() == 4 - team, "snapshot recipients")
	if active.is_empty():
		return
	var fixed: Array[Dictionary] = []
	var flying: Array[Dictionary] = []
	for row: Dictionary in active.records:
		if row.kind in [Gear.MINE,Gear.BARRIER]:
			_check(row.owner == -1 and not row.has("team"), "unsanitized identity")
			_check(team == 0 or row.kind == Gear.BARRIER, "hidden mine")
			fixed.append(row)
		else:
			flying.append(row)
	_check(fixed == visible and flying == shots.snapshot(), "same IDs in distinct channels")
	var view := ally if team == 0 else observer
	_check(view.sync(fixed) and view.sync(fixed) and view.count() == 2-team, "duplicate reconnect")
	for rec in fixed:
		_check(view.apply(rec), "repeat delta")
	_check(view.get_child_count() == 2-team, "duplicate collision")

func _flush() -> void:
	for row in sends:
		for team in [0,1]:
			var record := Devices.for_team(row,team)
			if not record:
				_check(team == 1 and row.kind == Gear.MINE, "suppressed valid update")
				continue
			var active := Packet.unpack(Packet.event(record))
			_check(active.get("op") == Packet.EVENT and active.get("records") == [record], "event round trip")
			var view := ally if team == 0 else observer
			_check(view.apply(active.records[0]), "rejected update")
	sends.clear()

func _initialize() -> void:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(24,.5,20)
	floor_shape.position.y = -.25
	floor_shape.shape = floor_box
	floor_body.add_child(floor_shape)
	root.add_child(floor_body)
	for node in [server,ally,observer]:
		root.add_child(node)
	server.configure(1 | (1 << 16),false,PackedVector3Array(),true)
	ally.configure(1 | (1 << 17),true,PackedVector3Array(),true)
	observer.configure(1 | (1 << 18),true,PackedVector3Array(),true)
	server.event.connect(func(row: Dictionary): sends.append(row))
	await physics_frame
	var f := Vector4(0,.005,0,1.78)
	_check(server.deploy(Gear.BARRIER,0,0,f,Vector3.FORWARD,{0:f}), "barrier")
	_check(server.deploy(Gear.MINE,0,0,f,Vector3.BACK,{0:f}), "mine")
	shots.launch(Gear.SMOKE,0,Vector3(1,1,1),Vector3.FORWARD)
	shots.launch(Gear.FRAG,0,Vector3(1,1,1),Vector3.RIGHT)
	_flush()
	for team in [0,1]:
		_sync(team)
	await physics_frame
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0,.65,0),Vector3(0,.65,-2),1<<16)
	var wall := server.get_world_3d().direct_space_state.intersect_ray(ray)
	_check(server.hit(wall,35), "server contact")
	for _i in Devices.MINE_ARM:
		server.step({0:f},{0:0})
	_flush()
	for team in [0,1]:
		_sync(team)
	_check(ally._live[2].model.armed and ally._live[1].hp == 145 and observer._live[1].hp == 145,
			"reconnect lost timer or health")
	server.forget(0)
	_flush()
	_check(ally.count() == 0 and observer.count() == 0, "client collision survived leave")
	_check(shots.count() == 2, "cleanup crossed channel")
	print("FAIL " if errors else "PASS ", "equipment sync and recipient privacy checks=",checks," errors=",errors)
	quit(1 if errors else 0)
