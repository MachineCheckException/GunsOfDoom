extends SceneTree
## Deterministic traversal timings, separate from a playtest by two people.
const Party = preload("res://logic/party_match.gd")
const Long = preload("res://logic/arena_long.gd")
const Cmd = preload("res://logic/controls.gd")
const DT := 1.0 / Party.Wire.HZ
var room := Party.new()
var failures := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Party.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	room._rng.seed = 15034
	room.admit(1, "Юг")
	room.admit(2, "Север")
	room.act(1, "config", Party.Rules.preset(Party.Rules.LONG_DUEL))
	room.act(2, "ready", {"ready": true})
	room.act(1, "start", {})
	_check.call_deferred()

func _path(actor, points: Array) -> void:
	var cmd := Cmd.new()
	cmd.sprint = "--sprint" in OS.get_cmdline_user_args()
	while not points.is_empty():
		var p := Vector2(points[0].x, -points[0].y) / 40.0
		var d := p - Vector2(actor.position.x, actor.position.z)
		if d.length() <= 0.18:
			points.pop_front()
			continue
		actor.yaw = d.angle()
		cmd.move.x = clampf(d.length() * 1.2, 0.27, 1)
		break
	actor.run_tick(cmd, DT, room._sound)

func _check() -> void:
	await physics_frame
	room.tick = room.start_tick
	room.step(DT)
	await physics_frame
	var a: Party.Fighter = room.fighters[1]
	var b: Party.Fighter = room.fighters[2]
	var starts := 0
	var times := PackedFloat32Array()
	for i in 4:
		for j in range(4, 8):
			for lane: Array in Long.LANES:
				room._start_life(a, i, room.layout.feet(i), room.layout.yaw(i))
				room._start_life(b, j, room.layout.feet(j), room.layout.yaw(j))
				var pa: Array = Long.EXITS[i].duplicate()
				var pb: Array = Long.EXITS[j].duplicate()
				pa.append(lane[0])
				pa.append(lane[1])
				pb.append(lane[1])
				pb.append(lane[0])
				var found := false
				for t in 700:
					if room.layout.exposed(room._space, a.body.eye(), b.body.position) or room.layout.exposed(room._space, b.body.eye(), a.body.position):
						if t == 0:
							starts += 1
						times.append(t * DT)
						found = true
						break
					_path(a.body, pa)
					_path(b.body, pb)
				if not found:
					failures += 1
					printerr("FAIL missing encounter ", i, " / ", j)
	times.sort()
	if starts or times.size() != 32:
		printerr("FAIL exposed=", starts, " encounters=", times.size())
		failures += 1
	if not failures and (times[0] < 3.0 or times[-1] > 8.0):
		printerr("FAIL first sightline outside 3–8s window ", times)
		failures += 1
	if not failures:
		print("PASS Long n=32 exposed=0 first contact min/median/max %.2f/%.2f/%.2f s" % [times[0], (times[15] + times[16]) * 0.5, times[-1]])
	quit(int(failures > 0))
