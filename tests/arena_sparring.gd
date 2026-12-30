extends RefCounted
## Scripted one-kill rounds. Matched pairs keep the same spawn offsets and
## reverse the bases. The server still handles every trace, hit and death.
const Match = preload("res://logic/arena_match.gd")
const Command = preload("res://logic/controls.gd")
const Probe = preload("res://tests/arena_traversal.gd")
const DT := 1.0 / 70.0
var room := Match.new()
var probe: Probe
var wins := [0, 0]
var contacts := PackedFloat32Array()

func setup(root: Node, traversal: Probe) -> void:
	probe = traversal
	root.add_child(room)
	room._shot_ray.collision_mask = probe.actor.collision_mask
	for i in 2:
		var f := room._create_fighter(i + 1)
		f.body.world_mask(probe.actor.collision_mask)

func series() -> void:
	var half: int = probe.arena.SPAWNS.size() / 2
	for lane in probe.lanes.size():
		for i in half:
			var j := (i + 2) % half
			_round([i, j + half], lane, 0)
			_round([i + half, j], lane, 1)
	contacts.sort()
	probe.check(contacts.size() == half * 2 * probe.lanes.size(), "incomplete series")
	probe.check(wins.min() > 0, "one-sided series")
	if not contacts.is_empty():
		print("Sparring n=", contacts.size(), " wins west/east=", wins, " first sight min/median/max %.3f/%.3f/%.3f" % [
			contacts[0], contacts[contacts.size() / 2], contacts[-1]])

func _round(starts: Array, lane: int, first_side: int) -> void:
	var active := room.fighters.values()
	var paths := []
	var seen := false
	for i in 2:
		var index: int = starts[i]
		var f: Match.Fighter = active[i]
		room._start_life(f, index, probe.feet(index), probe.arena.SPAWNS[index].w)
		f.body.equip_fixed(1)
		paths.append(probe.path(index, lane))
	for t in 1400:
		room.tick += 1
		var shots := []
		for i in 2:
			var f: Match.Fighter = active[i]
			var other: Match.Fighter = active[1 - i]
			var cmd := _steer(f, other, paths[i])
			if cmd.shoot:
				if not seen:
					probe.check(t > 0, "visible at spawn")
					contacts.append(t * DT)
					seen = true
				shots.append(f)
			f.body.run_tick(cmd, DT, room._sound)
			f.history.record(room.tick, f.body.position, false)
			f.view_tick = room.tick
		for f: Match.Fighter in shots:
			room._fire(f, active)
			if room._other(f).body.hp <= 0:
				wins[first_side if f == active[0] else 1 - first_side] += 1
				return
	probe.check(false, "round timeout at %s lane %d" % [starts, lane])

func _steer(f: Match.Fighter, target: Match.Fighter, path: Array) -> Command:
	var cmd := Command.new()
	var body := f.body
	var eye := body.eye()
	var torso := target.body.position + Vector3.UP * 1.19
	var ray := PhysicsRayQueryParameters3D.create(eye, torso, body.collision_mask)
	if room._space.intersect_ray(ray).is_empty():
		var delta := (torso - eye).normalized()
		body.yaw = atan2(delta.z, delta.x)
		body.pitch = asin(delta.y)
		cmd.shoot = true
		return cmd
	while not path.is_empty():
		var wish := Probe.target(path[0]) - Vector2(body.position.x, body.position.z)
		if wish.length() <= 0.16:
			path.pop_front()
			continue
		body.yaw = wish.angle()
		cmd.move.x = clampf(wish.length() * 1.2, 0.25, 1.0)
		break
	return cmd
