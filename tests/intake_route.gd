extends "res://tests/route.gd"
## Walk to each locked door once before earning access, then come back via
## the filters and cross the discharge channel after starting the pump.

const COURSE := [
	Vector2(9.3, 24.5), Vector2(16.5, 24.5), Vector2(16.5, 18.55), Vector2(11.45, 18.55),
	Vector2(7.4, 18.55), Vector2(16.5, 18.55), Vector2(16.5, 15.2), Vector2(16.5, 12.5),
	Vector2(16.5, 6.5), Vector2(22.45, 6.5), Vector2(16.5, 6.5), Vector2(16.5, 12.5),
	Vector2(9.5, 12.5), Vector2(5.5, 12.5), Vector2(5.5, 8.5), Vector2(5.5, 6.5),
	Vector2(10.5, 6.5), Vector2(16.5, 6.5), Vector2(22.45, 6.5), Vector2(26.5, 6.5),
	Vector2(31, 7.5), Vector2(31, 12.3), Vector2(31, 7.5), Vector2(33, 7.5),
	Vector2(31, 8.5), Vector2(31, 12.25), Vector2(31, 15.75), Vector2(31, 20.5),
	Vector2(34.15, 20.5), Vector2(37.4, 21.5), Vector2(39.8, 21.5), Vector2(43.5, 21.5),
	Vector2(43.5, 24.2), Vector2(43.5, 26.5),
]
const IMAGES := {
	0: "threshold", 1: "bridge", 3: "grille", 4: "armor", 6: "filter", 9: "closed",
	12: "scatter", 14: "fuse", 18: "lock", 19: "gallery", 20: "pump", 21: "gate",
	23: "on", 26: "chute", 27: "bend", 29: "runoff", 32: "airlock", 33: "exit",
}

func chapter() -> int:
	return 1

func _reachable(open_doors: Array) -> Dictionary:
	# Every tile should allow a return trip by steps of ten 64ths or less.
	var tiles := game.station.rooms
	var pending := [Vector2i(3, 24)]
	var seen := {pending[0]: true}
	while not pending.is_empty():
		var cell: Vector2i = pending.pop_back()
		for offset: Vector2i in Game.Station.SIDES:
			var other := cell + offset
			if seen.has(other) or not tiles.has(other):
				continue
			var zone := tiles[other]
			if zone.gate and zone.gate not in open_doors:
				continue
			if absf(tiles[cell].position.y - zone.position.y) <= .15625:
				seen[other] = true
				pending.append(other)
	return seen

func _connected() -> bool:
	var archive := Vector2i(7, 18)
	var fuse := Vector2i(5, 6)
	var pump := Vector2i(33, 7)
	var lift := Vector2i(43, 26)
	var service := _reachable([1])
	var charged := _reachable([1, 2])
	var online := _reachable([1, 2, 3])
	return not _reachable([]).has(fuse) and service.has(fuse) and not service.has(pump) \
			and charged.has(pump) and not charged.has(lift) and online.has(lift) and not online.has(archive) \
			and _reachable([1, 2, 3, 4]).size() == game.station.rooms.size()

func _locked(which: int) -> bool:
	for gate in game.station.gates:
		if gate.tag == which:
			return not gate.raised
	return false

func _physics_process(delta: float) -> bool:
	if waiting or stopped:
		return false
	if phase < 3:
		phase += 1
		match phase:
			0:
				if game.mode != Game.Mode.PLAY or game.enemies != 18 or game.station.gates.size() != 4:
					fail("scene setup")
				elif not _connected():
					fail("unreachable floor or ineffective gate")
			1: snap("arrival")
			2:
				key(KEY_TAB)
				snap("map")
			3: key(KEY_ESCAPE)
		return false
	if target == COURSE.size():
		if game.mode != Game.Mode.WON or game.combat.kills != game.enemies or not game.mission.secret \
				or not game.mission.online or game.station.gates.any(func(g): return not g.raised):
			fail("incomplete extraction")
			return false
		print("PASS INTAKE ticks=", game.ticks, " hp=", game.player.hp, " kills=", game.combat.kills,
				"/", game.enemies, " secret=1/1 hits=", game.combat.hits, "/", game.combat.shots)
		stopped = true
		quit()
		return false
	var p := game.player.position
	var goal: Vector2 = COURSE[target]
	if Vector2(p.x, p.z).distance_to(goal) < .20 or game.mode == Game.Mode.WON:
		if target == 4 and (not game.mission.secret or game.player.armor <= 0):
			fail("vault not reached")
		elif target == 9 and (game.mission.fuse or not _locked(2) or game.mission.prompt.is_empty()):
			fail("pressure bypass " + game.mission.prompt)
		elif target == 12 and not game.player.shotgun:
			fail("missed scattergun")
		elif target == 15 and not game.mission.fuse:
			fail("missed fuse")
		elif target == 21 and (game.mission.online or not _locked(3) or game.mission.prompt.is_empty()):
			fail("pump bypass " + game.mission.prompt)
		elif target == 23 and not game.mission.online:
			var cmd := Command.new()
			cmd.interact = true
			cmd.look.x = -game.player.yaw
			game.step(cmd, delta)
			if not game.mission.online:
				fail("pump did not start")
			return false
		if IMAGES.has(target):
			snap(IMAGES[target])
		target += 1
		budget = 0
		return false
	budget += 1
	if budget > 520 or game.mode != Game.Mode.PLAY:
		fail("route blocked on intake leg %d toward %s" % [target, goal])
		return false
	game.step(pilot(goal), delta)
	return false
