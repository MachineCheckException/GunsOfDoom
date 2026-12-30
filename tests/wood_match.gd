extends "res://tests/short_modes.gd"
const Wood = preload("res://logic/wood_panel.gd")

func _power(x: float, z: float, distance := 2.28) -> int:
	var a := room.fighters[1]
	var b := room.fighters[2]
	room.tick += 100
	a.view_tick = room.tick
	a.body.equip_fixed(1)
	a.body.position = Wood.FACTORY + Vector3(x, 0.01, z)
	a.body.yaw = 0.0
	a.body.pitch = -0.17
	a.body.cooldown = 0
	a.body.ballistics.reset()
	b.body.hp = 100
	b.body.position = a.body.position + Vector3.RIGHT * distance
	b.history.record(room.tick, b.body.position, false)
	room._fire(a, [a, b])
	return 100 - b.body.hp

func _run() -> void:
	begin(Rules.preset(Rules.SHIFT), 2)
	await physics_frame
	await physics_frame
	var full := _power(-2.2, 0, 1.65)
	var half := _power(-1.14, 0)
	check(full > 0 and half == ceili(full / 2.0), "wood through actual shot resolver %d/%d" % [full, half])
	check(_power(-1.14, 1.0) == 0, "metal post stops shot")
	var before := room.fighters[1].damage
	Wood.mount(room, Wood.FACTORY + Vector3.RIGHT * 0.33, PI * 0.5, room._shot_ray.collision_mask, false)
	await physics_frame
	await physics_frame
	check(_power(-1.14, 0) == 0 and before == room.fighters[1].damage, "not two panels")
	if not failed:
		print("PASS wood match, single panel ",full," -> ",half,", steel and double block")
	quit(int(failed))
