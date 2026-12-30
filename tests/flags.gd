extends "res://tests/short_modes.gd"
const Flags = preload("res://logic/flag_match.gd")
var mode: Flags
var red: Match.Fighter
var yellow: Match.Fighter
var center: Vector3
var hidden := Vector3(0, 60, 0)
var latest: int

func _start() -> void:
	begin(Rules.preset(Rules.FLAGS))
	mode = room.variant
	red = room.fighters[1]
	yellow = room.fighters[2]
	check(red.team == 0 and yellow.team == 1, "assigned")
	center = Flags.Layout.objectives(room.layout.arena).center
	for f in room.fighters.values():
		f.body.position = hidden
		f.body.velocity = Vector3.ZERO

func _step(count := 1) -> void:
	room.tick += count
	mode.after()

func _packet(team: int) -> Dictionary:
	var s := room.state()
	if team >= 0:
		s.objective = mode.for_side(team)
	var packets := Packet.packets(s)
	check(packets.size() == 1, "one state")
	return Packet.state(packets[0], room.host).objective

func _steal(f: Match.Fighter) -> void:
	f.body.position = mode.home[1 - f.team]
	_step(Flags.HZ + 1)
	check(mode.carried[1 - f.team] == f.slot, "touch opposing flag")

func _visibility() -> void:
	_start()
	_steal(red)
	red.body.position = center
	_step(15)
	var ours := _packet(0)
	var their := _packet(1)
	check(ours.carrier == red.slot and ours.marks[1].is_equal_approx(center), "teammates follow")
	check(their.carrier == -1 and their.marks[1].is_equal_approx(mode.home[1]) and their.stage == 2, "enemy last known")
	check(_packet(-1).carrier == -1, "neutral")
	yellow.body.position = center + Vector3.BACK * 1.8
	yellow.body.yaw = -PI * 0.5
	room.pings.smoke = func(_from, _to): return true
	_step(15)
	check(_packet(1).marks[1].is_equal_approx(mode.home[1]), "opaque smoke")
	room.pings.smoke = Callable()
	yellow.body.pitch = 1.36
	_step(15)
	check(_packet(1).marks[1].is_equal_approx(mode.home[1]), "looking upward")
	yellow.body.pitch = 0
	yellow.body.yaw = PI * 0.5
	_step(15)
	check(_packet(1).marks[1].is_equal_approx(mode.home[1]), "no rear spot")
	yellow.body.yaw = -PI * 0.5
	_step(15)
	check(_packet(1).marks[1].is_equal_approx(center) and _packet(1).carrier == -1, "new confirmed spot, no enemy slot")
	var plan := Flags.Layout.objectives(room.layout.arena)
	var blocked := false
	for p: Vector3 in plan.to_a:
		if p.distance_to(center) < 3:
			continue
		var ray := PhysicsRayQueryParameters3D.create(yellow.body.eye(), p + Vector3.UP * .94, room._shot_ray.collision_mask)
		if room._space.intersect_ray(ray).is_empty():
			continue
		red.body.position = p
		yellow.body.yaw = atan2(p.z - yellow.body.position.z, p.x - yellow.body.position.x)
		_step(15)
		check(_packet(1).marks[1].is_equal_approx(center), "solid cover")
		blocked = true
		break
	check(blocked, "survey contains an occluded spot")

func _expiry() -> void:
	_start()
	_steal(red)
	red.body.position = center
	room._die(red, yellow)
	check(mode.carried[1] == -1 and mode.expires[1] == room.tick + 1050, "fall on death")
	check(room.scores == [0, 0] and _packet(0).stage == 8, "kill counts separately")
	_step(1049)
	check(mode.expires[1] > 0, "dropped until deadline")
	_step()
	check(mode.carried[1] == -1 and mode.expires[1] == 0 and mode.actual[1] == mode.home[1], "automatic return")
	_start()
	_steal(red)
	red.body.position = center
	room._move_connection(1, 11)
	check(mode.expires[1] > 0 and mode.carried[1] == -1, "fast connection migration drops cargo")
	_step()
	check(mode.carried[1] == red.slot, "new connection may reclaim it")
	var reserve := room.suspend(11, 200)
	check(mode.expires[1] > 0 and room.reclaim(reserve, 3, 204), "drop on connection loss")
	_step()
	check(mode.carried[1] == red.slot, "rejoin may pick up again")
	room.depart(3)
	check(mode.carried[1] == -1 and mode.expires[1] > 0, "voluntary leave")
	_start()
	_steal(red)
	red.body.position = Vector3(0, -50, 0)
	room._die(red, null)
	check(mode.actual[1] == mode.home[1] and not mode.expires[1], "fall out of bounds")

func _score() -> void:
	_start()
	_steal(red)
	_steal(yellow)
	check(_packet(0).stage == 3, "two carriers")
	red.body.position = mode.home[0]
	yellow.body.position = center
	_step()
	check(room.scores == [0, 0], "no point without own flag")
	room._die(yellow, red)
	var helper: Match.Fighter
	for f in room.fighters.values():
		if f.bot and f.team == red.team:
			helper = f
			break
	helper.body.position = center
	_step()
	check(room.scores == [1, 0] and mode.status.points[red.slot] == 3 and mode.status.points[helper.slot] == 1, "return plus delivery")
	for _i in 2:
		_steal(red)
		red.body.position = mode.home[0]
		_step()
	check(mode.done and mode.winner == 0 and room.scores == [3, 0], "third delivery")
	room.step(DT)
	check(room.phase == Rules.RESULTS and room.state().winner == 0, "standings")
	_start()
	room.scores[1] = 2
	room.tick = room.start_tick + 8 * 60 * Flags.HZ
	room.step(DT)
	check(room.phase == Rules.RESULTS and room.state().winner == 1 and room.state().reason == Rules.TIME, "eight minutes")

func _battle() -> void:
	begin(Rules.preset(Rules.FLAGS), 1)
	var sightings := 0
	for i in 90 * Flags.HZ:
		room.tick += 1
		room.step(DT)
		if room.variant.status.stage != 0:
			sightings += 1
		if room.phase == Rules.RESULTS:
			break
	check(sightings > 0, "real bots can steal a flag")
	print("FLAGS bot engagement ticks=", sightings, " score=", room.scores)

func _run() -> void:
	_visibility()
	_expiry()
	_score()
	_battle()
	if not failed:
		print("PASS flags checks=", checks, " private markers, smoke, drops, bots, returns, final score")
	quit(int(failed))
