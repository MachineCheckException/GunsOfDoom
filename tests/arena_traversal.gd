extends RefCounted
## Reproducible, offline travel-time probes with the production runner.
## Only the steering is scripted. Acceleration, steps and jumps are real.
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
const Sound = preload("res://logic/sound.gd")
const PLAYER = preload("res://scenes/player.tscn")
const DT := 1.0 / 70.0
const MODES := ["walk", "run", "crouch", "jump"]
var sound := Sound.new()
var actor: Runner
var arena: GDScript
var errors := 0
var paths := 0
var timings := {}
var lanes: Array

func setup(root: Node, data: GDScript, layer: int, gray := false) -> void:
	arena = data
	lanes = data.GRAY_LANES if gray else data.LANES
	sound.muted = true
	root.add_child(sound)
	var body := PLAYER.instantiate()
	body.set_script(Runner)
	root.add_child(body)
	actor = body
	actor.world_mask.call_deferred(layer)

func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		printerr("FAIL ", message)

static func target(point: Vector2) -> Vector2:
	return Vector2(point.x, -point.y) / 40.0

func feet(index: int) -> Vector3:
	var p: Vector4 = arena.SPAWNS[index]
	return Vector3(p.x, p.z + 0.2, -p.y) / 40.0

func path(index: int, lane: int) -> Array:
	var segment: Array = lanes[lane].duplicate()
	if index >= arena.SPAWNS.size() / 2:
		segment.reverse()
	return arena.EXITS[index] + segment

func measure() -> void:
	for lane in lanes.size():
		var pair := []
		for mode in MODES.size():
			var both := []
			for side in 2:
				var times := PackedFloat32Array()
				var half: int = arena.SPAWNS.size() / 2
				for i in range(side * half, (side + 1) * half):
					times.append(_walk(i, lane, mode))
				times.sort()
				var average := 0.0
				for value in times:
					average += value / times.size()
				both.append(snappedf(average, 0.001))
			check(absf(both[0] - both[1]) < 0.1, "uneven %d %s %s" % [lane, MODES[mode], both])
			pair.append(both)
		timings[lane] = pair
		print("Lane ", lane, " mean time to centre [west, east] ", MODES, " ", pair)

func _walk(index: int, lane: int, mode: int) -> float:
	var route := path(index, lane)
	var midpoint: Vector2 = lanes[lane][lanes[lane].size() / 2]
	var start := feet(index)
	actor.reset(start)
	actor.yaw = arena.SPAWNS[index].w
	var cmd := Command.new()
	cmd.sprint = mode == 1
	cmd.crouch = mode == 2
	var jumped := false
	var t := 0
	var centre := 0.0
	for point: Vector2 in route:
		var reached := false
		for i in 1150:
			var pos := Vector2(actor.position.x, actor.position.z)
			var delta := target(point) - pos
			if delta.length() < 0.16:
				reached = true
				break
			actor.yaw = delta.angle()
			cmd.move.x = clampf(delta.length() * 1.2, 0.25, 1)
			cmd.jump = mode == 3 and not jumped and i == 8 and delta.length() > 4
			jumped = jumped or cmd.jump
			actor.run_tick(cmd, DT, sound)
			t += 1
			if not arena.BOUNDS.has_point(Vector2(actor.position.x, -actor.position.z) * 40):
				check(false, "escaped at %s" % actor.position)
				return -1
		if not reached:
			check(false, "blocked %d %d %s at %s to %s" % [index, lane, MODES[mode], actor.position, point])
			return -1
		if point == midpoint:
			centre = t * DT
	check(mode != 3 or jumped, "did not jump")
	check(centre > 0.0, "missed route midpoint")
	paths += 1
	return centre
