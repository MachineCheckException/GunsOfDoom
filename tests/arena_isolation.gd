extends SceneTree
## No ENet listeners. Two live matches share a world (layer), own separate
## worlds (world), or run in two processes (full and long in the profiler).
const Match = preload("res://logic/arena_match.gd")
const Layout = preload("res://logic/arena_layout.gd")
const Runner = Match.Runner
const DT := 1.0 / Match.Wire.HZ
const STEPS := 40
# Four openings that the Long walls close. Full has to stay open in each.
const START := [
	Vector3(8.9, -3.195, -53.25), Vector3(28, .005, -21.4),
	Vector3(27.25, .005, -55.8), Vector3(37, .005, -22.6),
]
const TO_EDGE := [1.4, 1.4, 1.4, 1.5]
const OUT := [Vector3.LEFT, Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT]

class Course:
	var room := Match.new()
	var layout := Layout.new()
	var actor: Match.Fighter
	var victim: Match.Fighter
	var compact: bool

	func enter(parent: Node, is_long: bool, add_floor: bool) -> void:
		if add_floor:
			var map := StaticBody3D.new()
			var hull := CollisionShape3D.new()
			hull.shape = Match.MAP_SHAPE
			map.add_child(hull)
			parent.add_child(map)
		parent.add_child(room)
		room.add_child(layout)
		compact = is_long
		layout.configure(Layout.LONG if compact else Layout.FULL, false)

	func players() -> void:
		room._shot_ray.collision_mask = Layout.mask(layout.arena)
		room._rng.seed = 13
		actor = room._create_fighter(1)
		victim = room._create_fighter(2)
		for f in [actor, victim]:
			f.body.world_mask(room._shot_ray.collision_mask)
		actor.body.equip_fixed(1, false)

	func move(index: int) -> float:
		var cmd := Runner.Command.new()
		cmd.move.x = 1
		var b := actor.body
		b.reset(START[index])
		b.yaw = Vector2(OUT[index].x, OUT[index].z).angle()
		for t in STEPS:
			b.run_tick(cmd, DT, room._sound)
		return (b.position - START[index]).dot(OUT[index])

	func shot(index: int, distance: float) -> int:
		room.tick += 100
		actor.view_tick = room.tick
		var b := actor.body
		b.reset(START[index])
		b.yaw = Vector2(OUT[index].x, OUT[index].z).angle()
		b.pitch = atan2(-.45, distance)
		victim.body.hp = 100
		victim.body.position = START[index] + OUT[index] * distance
		victim.history.record(room.tick, victim.body.position, false)
		room._fire(actor, [actor, victim])
		return 100 - victim.body.hp

var courses: Array[Course] = []
var topology := "layer"
var rounds := 1
var release := ""
var wait_until := 0
var failures := 0
var sampled := false
var finalized := false

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("FAIL isolation ", topology, " ", label)

func _option(key: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback

func _initialize() -> void:
	topology = _option("--topology", topology)
	rounds = clampi(int(_option("--rounds", "1")), 1, 200)
	release = _option("--release", "")
	if topology not in ["layer", "world", "full", "long"]:
		printerr("FAIL isolation topology")
		quit(2)
		return
	if topology != "long":
		var full := Course.new()
		full.enter(root, false, true)
		courses.append(full)
	if topology != "full":
		var parent: Node = root
		if topology == "world":
			var child := SubViewport.new()
			child.own_world_3d = true
			child.render_target_update_mode = SubViewport.UPDATE_DISABLED
			root.add_child(child)
			parent = child
		var compact := Course.new()
		compact.enter(parent, true, topology != "layer")
		courses.append(compact)

func _stopped(i: int, travel: float, compact: bool) -> bool:
	# Full may encounter another wall just beyond the opening. Long
	# has to stop one cylinder radius before its wall in all four cases.
	return absf(travel + Runner.RADIUS - TO_EDGE[i]) < .02 if compact else travel > TO_EDGE[i]

func _sample() -> void:
	if courses.size() == 2:
		_check((courses[0].room.get_world_3d() == courses[1].room.get_world_3d()) == (topology == "layer"), "world sharing")
	var moves := 0
	var shots := 0
	var movement_us := 0
	var firing_us := 0
	for c in courses:
		c.players()
		for i in START.size():
			# A deliberately wrong ray is the negative control. An unfiltered
			# probe in Full can see its neighbour only in the layer variant.
			var at: Vector3 = START[i] + Vector3.UP
			var ray := PhysicsRayQueryParameters3D.create(at, at + OUT[i] * 1.8, Layout.BARRIER)
			_check(c.room._space.intersect_ray(ray).is_empty() == (not c.compact and topology != "layer"), "negative ray")
			var travel := c.move(i)
			_check(_stopped(i, travel, c.compact), "travel %d %.3f" % [i, travel])
			_check(c.shot(i, .82) > 0, "open target")
			_check((c.shot(i, 2.1) == 0) == c.compact, "outside target")
		# Time only repeated movement/shot resolution, excluding setup.
		var start := Time.get_ticks_usec()
		for n in rounds:
			for i in START.size():
				var travel := c.move(i)
				_check(_stopped(i, travel, c.compact), "repeated movement")
				moves += STEPS
		movement_us += Time.get_ticks_usec() - start
		start = Time.get_ticks_usec()
		for n in rounds:
			for i in START.size():
				_check(c.shot(i, .82) > 0 and (c.shot(i, 2.1) == 0) == c.compact, "repeated damage")
				shots += 2
		firing_us += Time.get_ticks_usec() - start
	var result := {"topology": topology, "moves": moves, "shots": shots, "movement_us": movement_us,
			"firing_us": firing_us, "static_bytes": OS.get_static_memory_usage(), "errors": failures}
	print("ISOLATION_RESULT ", JSON.stringify(result))
	wait_until = Time.get_ticks_msec() + 30000

func _physics_process(_dt: float) -> bool:
	if not sampled:
		if courses.is_empty() or courses.front().room.get_physics_process_delta_time() <= 0:
			return false
		_sample()
		sampled = true
		return false
	if not release.is_empty() and not FileAccess.file_exists(release):
		if Time.get_ticks_msec() < wait_until:
			return false
		_check(false, "memory sampler timed out")
		release = ""
	if not finalized:
		for c in courses:
			c.layout.configure(Layout.FULL, false)
			c.room._shot_ray.collision_mask = 1
			c.actor.body.world_mask(1)
		finalized = true
		return false
	for c in courses:
		for i in START.size():
			_check(_stopped(i, c.move(i), false) and c.shot(i, 2.1) > 0, "Full after teardown")
			var at: Vector3 = START[i] + Vector3.UP
			var ray := PhysicsRayQueryParameters3D.create(at, at + OUT[i] * 1.8, Layout.BARRIER)
			_check(c.room._space.intersect_ray(ray).is_empty(), "ghost barrier")
	print("FAIL " if failures else "PASS ", "isolation ", topology, " rooms=", courses.size(), " errors=", failures)
	quit(1 if failures else 0)
	return true
