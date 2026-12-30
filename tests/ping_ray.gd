extends "res://tests/short_modes.gd"
const Ping = preload("res://logic/team_ping.gd")
const Kind = Ping.Mark.Kind

func _run() -> void:
	begin(Rules.preset(Rules.PAIRS), 3)
	var a := room.fighters[1]
	var enemy := room.fighters[2]
	var ally := room.fighters[3]
	var point := Vector3(0, 60, 0)
	a.body.position = point
	a.body.yaw = 0.0
	a.body.pitch = -0.07
	enemy.body.position = point + Vector3.RIGHT * 7
	var cmd := Ping.request(a.life, Kind.HERE)
	var data := room.pings.resolve(room, 1, cmd)
	var report := Ping.unpack(data, room.tick)
	check(report.kind == Kind.ENEMY and report.at.distance_to(enemy.body.position) < 1.5, "first line of sight")
	var last: Vector3 = report.at
	enemy.body.position += Vector3.RIGHT * 3
	check(Ping.unpack(data, room.tick).at == last, "no tracking")
	check(room.pings.resolve(room, 1, cmd).is_empty(), "server cooldown")
	room.tick += 25
	ally.body.position = point + Vector3.RIGHT * 3
	check(Ping.unpack(room.pings.resolve(room, 1, cmd), room.tick).kind == Kind.HERE, "ally blocks lock")
	room.tick += 25
	ally.body.position += Vector3.FORWARD * 5
	room.set_smoke_test(func(_a,_b): return true)
	check(room.pings.resolve(room, 1, cmd).is_empty(), "smoke denies ray")
	room.tick += 25
	room.set_smoke_test(Callable())
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.2, 4, 2)
	wall.add_child(shape)
	wall.collision_layer = room._shot_ray.collision_mask
	root.add_child(wall)
	wall.position = point + Vector3.RIGHT * 4
	await physics_frame
	await physics_frame
	report = Ping.unpack(room.pings.resolve(room, 1, cmd), room.tick)
	check(report.kind == Kind.HERE and report.at.x < 4, "wall occlusion")
	room.tick += 25
	for n in data.size():
		check(Ping.unpack(data.slice(0, n), room.tick).is_empty(), "truncated")
	check(Ping.unpack(data, room.tick + 500).is_empty(), "expired")
	cmd[5] = Kind.ENEMY
	check(room.pings.resolve(room, 1, cmd).is_empty(), "cannot declare enemy")
	check(room.pings.resolve(room, 1, Ping.request(a.life + 1, Kind.A)).is_empty(), "wrong life")
	room._die(a, enemy)
	check(room.pings.resolve(room, 1, Ping.request(a.life, Kind.HELP)).is_empty(), "dead sender")
	if not failed:
		print("PASS ping ray checks=", checks, " visibility, lifetime, identity")
	quit(int(failed))
