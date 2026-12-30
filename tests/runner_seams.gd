extends SceneTree
## Straight movement through the seams of the Long ramp. Exercise the same
## retry against real ledges, ceilings and the original stair limit.
const Layout = preload("res://logic/arena_layout.gd")
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
const Sound = preload("res://logic/sound.gd")
const RATES := [50, 60, 70, 90, 120, 144]
const STAIRS := 1 << 20
const STOP := 1 << 21
const CREST_WALL := 1 << 22
const HIGH := [0.35, Runner.STEP_HEIGHT + 0.005, 0.8, 2.0, 0.35]
var actor: Runner
var sound := Sound.new()
var checks := 0
var failed := 0

func _box(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = size
	collider.position = at
	body.add_child(collider)

func _initialize() -> void:
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	var layout := Layout.new()
	root.add_child(layout)
	layout.configure(Layout.LONG, false)
	var stairs := StaticBody3D.new()
	stairs.collision_layer = STAIRS
	_box(stairs, Vector3(6, -0.5, 8), Vector3(30, 1, 24))
	for i in HIGH.size():
		_box(stairs, Vector3(10, HIGH[i] * 0.5, i * 4.0), Vector3(12, HIGH[i], 3))
	_box(stairs, Vector3(10, 2.15, 16), Vector3(12, 0.3, 3))
	root.add_child(stairs)
	# Put an actual high ledge at the very seam that used to catch a shoe.
	var barrier := StaticBody3D.new()
	barrier.collision_layer = STOP
	_box(barrier, Vector3(24.4, -1, -56.2), Vector3(4, 2, 2.6))
	root.add_child(barrier)
	var wall := StaticBody3D.new()
	wall.collision_layer = CREST_WALL
	_box(wall, Vector3(26.6, 0.6, -56.2), Vector3(2, 1.2, 2.6))
	root.add_child(wall)
	var player := preload("res://scenes/player.tscn").instantiate()
	player.set_script(Runner)
	actor = player
	root.add_child(actor)
	sound.muted = true
	root.add_child(sound)
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ramp ", label, " at ", actor.position)

func _cross(p: Vector3, sprint: bool, crest := false, target := Vector2.INF) -> float:
	var hz := Engine.physics_ticks_per_second
	var dt := 1.0 / hz
	actor.reset(p)
	actor.yaw = 0.0
	var cmd := Command.new()
	cmd.move.x = 1.0
	cmd.sprint = sprint
	var highest := 0.0
	var longest := 0.0
	for tick in ceili(145.0 * hz / 70.0):
		var before := actor.position
		if target.is_finite():
			cmd.look.x = wrapf((target - Vector2(before.x, before.z)).angle() - actor.yaw, -PI, PI)
		actor.run_tick(cmd, dt, sound)
		# The rate sweep measures the crest. The full-slope test below
		# retains its original per-tick limits over the whole approach.
		if not crest or before.x >= 24.75:
			highest = maxf(highest, actor.position.y - before.y)
			longest = maxf(longest, actor.position.x - before.x)
		if crest and actor.position.x >= 27.6:
			break
	# Allow the physics margin at either end of a sweep.
	var max_step := (Runner.RUN if sprint else Runner.WALK) * dt + 2.0 * actor.safe_margin
	_check(longest <= max_step, "extra horizontal motion %s" % p)
	return highest

func _crest() -> void:
	# The front of the cylinder reaches the flat section at x=25.6 while
	# its centre can still be stuck at x=25.23. Finish two metres beyond it.
	var hz := Engine.physics_ticks_per_second
	# The source ramp rises by 1 metre per 4 horizontal metres.
	var max_rise := Runner.RUN * 0.25 / hz + 0.008
	var starts := [Vector3(19.21, -1.34, -56.2), Vector3(19.35, -1.34, -56.20048),
			Vector3(19.36, -1.34, -52.7), Vector3(19.29, -1.34, -56.17), Vector3(19.21, -1.34, -55.9)]
	if "--survey" in OS.get_cmdline_user_args():
		starts.clear()
		for z: float in [-56.7, -56.4, -56.20048, -56.2, -56.17, -55.9, -52.7, -52.5]:
			for i in 20:
				starts.append(Vector3(19.2 + i * 0.01, -1.34, z))
	for p: Vector3 in starts:
		for sprint in [false, true]:
			var rise := _cross(p, sprint, true)
			_check(actor.position.x >= 27.6 and rise < max_rise, "crest %d Hz %s sprint=%s" % [hz, p, sprint])
	var turn := Vector2(32, -56.2)
	var exit := Vector3(25.23092, -0.000051, -56.20048)
	var lift := _cross(exit, true, true, turn)
	_check(actor.position.x >= 27.6 and lift <= 0.003, "north exit %d Hz" % hz)
	if "--survey" in OS.get_cmdline_user_args():
		for i in 30:
			var rise := _cross(Vector3(17.3 + i * 0.01, -1.8, -56.1), true, true, turn)
			_check(actor.position.x >= 27.6 and rise < max_rise, "diagonal %d Hz" % hz)

func _run() -> void:
	await physics_frame
	await physics_frame
	actor.world_mask(Layout.mask(Layout.LONG))
	# Starting offset changes the exact tick at which the cylinder meets
	# the edge. At 19.32 the uncorrected contact repeats with zero velocity.
	for z in [-56.7, -56.2, -55.9]:
		for sprint in [true, false]:
			for i in 10:
				var p := Vector3(19.2 + i * 0.02, -1.34, z)
				var rise := _cross(p, sprint)
				_check(actor.position.x >= 27.6 and rise < 0.035, "Long %s" % p)
	actor.world_mask(Layout.mask(Layout.LONG) | STOP)
	for z in [-56.7, -56.2, -55.9]:
		var rise := _cross(Vector3(19.32, -1.34, z), true)
		_check(actor.position.x < 22.05 and actor.position.y < -0.75 and rise < 0.035, "ledge on incline")
	actor.world_mask(Layout.mask(Layout.LONG) | CREST_WALL)
	for sprint in [false, true]:
		var rise := _cross(Vector3(19.35, -1.34, -56.20048), sprint)
		_check(actor.position.x <= 25.61 - Runner.RADIUS and rise < 0.035, "wall at crest")
	actor.world_mask(STAIRS)
	for i in HIGH.size():
		for sprint in [false, true]:
			var rise := _cross(Vector3(0, 0.005, i * 4), sprint)
			if i == 0:
				_check(actor.position.x > 6 and absf(actor.position.y - HIGH[i]) < 0.01, "legal stair")
			else:
				_check(actor.position.x <= 4.01 - Runner.RADIUS and rise < 0.01, "high step or ceiling")
	actor.world_mask(Layout.mask(Layout.LONG))
	var previous := Engine.physics_ticks_per_second
	for hz: int in RATES:
		Engine.physics_ticks_per_second = hz
		await physics_frame
		await physics_frame
		_crest()
	Engine.physics_ticks_per_second = previous
	if not failed:
		print("PASS slope seams checks=", checks, " barriers=15 rates=", RATES)
	quit(1 if failed else 0)
