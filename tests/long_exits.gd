extends "res://tests/long_sides.gd"
## Pressure test, separate from the fair pairs. One player holds the corner
## using normal bot perception and shooting, the other tries to sprint past.
class PressureRoom extends MeasuredRoom:
	var run_side := 0
	var hold := false
	var route := []
	var approach := []
	var life_id := 0
	var gate := Vector2.ZERO
	var progress := {}
	var stalled := {}

	func _next_command(f: Fighter, delta: float) -> Command:
		var cmd := super._next_command(f, delta)
		if not f.bot:
			return cmd
		if f.team != run_side:
			if not hold:
				var travel := Command.new()
				hold = _drive(f, travel, approach)
				return travel
			cmd.move = Vector2.ZERO
			cmd.jump = false
			cmd.crouch = false
			if not _brains[f.slot]._focus:
				var diff := gate - Vector2(f.body.position.x, f.body.position.z)
				cmd.look = Vector2(clampf(wrapf(diff.angle() - f.body.yaw, -PI, PI), -0.1, 0.1), -f.body.pitch)
			return cmd
		var run := Command.new()
		if hold:
			if life_id != f.life:
				life_id = f.life
				route = _path(f.last_spawn, maxi(0, f.deaths - 1) % 3)
			if _drive(f, run, route):
				# Re-enter the covered corner from the far end through the inner lane.
				var lane: Array = Long.LANES[0]
				route = [lane[1 - run_side], lane[run_side], gate * Vector2(40, -40), lane[run_side], lane[1 - run_side]]
		return run

	func _drive(f: Fighter, cmd: Command, points: Array) -> bool:
		while not points.is_empty():
			var target := Vector2(points[0].x, -points[0].y) / Layout.UNITS
			var here := Vector2(f.body.position.x, f.body.position.z)
			var d := target - here
			if d.length() < 0.2:
				points.pop_front()
				continue
			if here.distance_to(progress.get(f.team, Vector2.INF)) > 0.4:
				progress[f.team] = here
				stalled[f.team] = 0
			stalled[f.team] += 1
			cmd.sprint = d.length() > 1.0
			cmd.look.x = clampf(wrapf(d.angle() - f.body.yaw, -PI, PI), -0.13, 0.13)
			cmd.move = d.rotated(-f.body.yaw - cmd.look.x).limit_length()
			# Step sideways off a blocked corner, including when jump is hidden.
			if stalled[f.team] >= 26:
				cmd.sprint = false
				cmd.move = Vector2(-0.35, 0.9 if f.team else -0.9)
				if stalled[f.team] >= 37:
					stalled[f.team] = 0
			break
		return points.is_empty()

	func _path(spot: int, attempt: int) -> Array:
		var path := []
		if run_side == 0:
			if spot == 3:
				path.append(Vector2(718, 1040))
			match attempt:
				0: path += [Vector2(708, 868), Vector2(1280, 860), Vector2(1290, 1120)]
				1: path += [Vector2(708, 1040), Vector2(940, 1040), Vector2(1040, 1112), Vector2(1290, 1120)]
				2: path += [Vector2(708, 868), Vector2(940, 860), Vector2(940, 1040), Vector2(1040, 1112), Vector2(1290, 1120)]
		else:
			match attempt:
				0: path += [Vector2(700, 2244), Vector2(1280, 2248), Vector2(1300, 2115)]
				1: path += [Vector2(700, 2100), Vector2(1280, 2104)]
				2: path += [Vector2(700, 2244), Vector2(940, 2248), Vector2(940, 2104), Vector2(1280, 2104)]
		var lane: Array = Long.LANES[attempt % 2].duplicate()
		if run_side:
			lane.reverse()
		return path + lane

var probe := PressureRoom.new()

func _room() -> MeasuredRoom:
	return probe

func _observe() -> void:
	super._observe()
	var f := actors[probe.run_side]
	var life: Dictionary = lives[probe.run_side]
	if f.deaths > 0 and not life.died:
		life.route = (f.deaths - 1) % 3
		if f.body.position.x > 30:
			life.clear = true
		var gap := f.body.position.z - actors[1 - probe.run_side].body.position.z
		if (gap if probe.run_side else -gap) > 1:
			life.through = true

func _run() -> void:
	await physics_frame
	for side in 2:
		await _start(150107)
		if failed:
			break
		probe.run_side = side
		probe.hold = false
		probe.approach = room.layout.route(actors[1 - side].last_spawn, 0)
		probe.approach[-1] = Vector2(1348, 1330 if side == 0 else 1900)
		probe.gate = Vector2(32, -28 if side == 0 else -53)
		_play()
		if failed:
			break
		var attempts := [0, 0, 0]
		var clear := [0, 0, 0]
		var through := [0, 0, 0]
		var fastest := 300 * HZ
		for life: Dictionary in current.lives:
			if not life.has("route"):
				continue
			fastest = mini(fastest, life.ticks)
			attempts[life.route] += 1
			if life.get("clear", false):
				clear[life.route] += 1
			if life.get("through", false):
				through[life.route] += 1
			_check(not life.exposed and (not life.died or life.ticks > 2 * HZ), "unsafe exit")
		print("PRESSURE side=", side, " attempts=", attempts, " clear=", clear, " past=", through,
				" fastest=%.2fs" % (fastest * DT))
		_check(probe.hold and attempts.min() >= 3 and clear.min() >= 1, "three live routes")
		_check(current.shots[side] == 0 and current.frags[1 - side] == 10, "one-way fire")
		await physics_frame
	if not failed:
		print("PASS Long pressure, both corners and three routes on real respawns")
	quit(int(failed))
