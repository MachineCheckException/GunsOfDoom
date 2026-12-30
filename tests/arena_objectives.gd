extends SceneTree
const Layout = preload("res://logic/arena_layout.gd")
const Runner = preload("res://logic/runner.gd")
const Sound = preload("res://logic/sound.gd")
const Command = preload("res://logic/controls.gd")
const PLAYER = preload("res://scenes/player.tscn")
const DT := 1.0 / 70.0
var layout := Layout.new()
var sound := Sound.new()
var actor: Runner
var space: PhysicsDirectSpaceState3D
var ray := PhysicsRayQueryParameters3D.new()
var body := PhysicsShapeQueryParameters3D.new()
var arena := -1
var failures := 0
var runs := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	root.add_child(layout)
	sound.muted = true
	root.add_child(sound)
	var node := PLAYER.instantiate()
	node.set_script(Runner)
	root.add_child(node)
	actor = node
	var hull := CylinderShape3D.new()
	hull.radius = Runner.RADIUS
	hull.height = Runner.STANDING
	body.shape = hull

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", arena, " ", message)

func _height(p: Vector3) -> float:
	ray.from = p + Vector3.UP * 1.33
	ray.to = p - Vector3.UP * 1.33
	var ground := space.intersect_ray(ray)
	return ground.position.y if not ground.is_empty() else INF

func _vacant(p: Vector3) -> bool:
	body.transform.origin = p + Vector3.UP * (Runner.STANDING * .5 + .01)
	return space.intersect_shape(body, 1).is_empty()

func _area(p: Vector3, key: String) -> void:
	# Leave room for a standing player around the whole target. The raised
	# lane of Mid is narrower than the other control points.
	var radius := 1.5 if key == "center" else .8
	for i in 25:
		var offset := radius * Vector2.from_angle(TAU * i / 24.0) if i < 24 else Vector2.ZERO
		var point := p + Vector3(offset.x, 0, offset.y)
		_check(point.is_finite() and layout.contains(point), "%s out of bounds" % key)
		_check(absf(_height(point) - p.y) < .02, "%s %s above ground" % [key, point])
		_check(_vacant(point), "%s %s no clearance" % [key, point])

func _profile(points: Array, title: String) -> void:
	# A payload interpolates between vertices, unlike a runner that can
	# climb steps. Make sure a segment never cuts across an open shaft.
	for i in range(1, points.size()):
		var p: Vector3 = points[i]
		var pre: Vector3 = points[i - 1]
		var n := ceili(p.distance_to(pre) / .15)
		_check(n > 0, "duplicate waypoint %s" % p)
		for j in range(n + 1):
			var at := pre.lerp(p, float(j) / n)
			_check(absf(_height(at) - at.y) < .36, "%s off floor %s" % [title, at])

func _walk(points: Array, mode: int, title: String) -> void:
	var cmd := Command.new()
	cmd.sprint = mode == 1
	cmd.crouch = mode == 2
	actor.reset(points[0] + Vector3.UP * .005)
	var ticks := 0
	for i in range(1, points.size()):
		var p: Vector3 = points[i]
		var pre: Vector3 = points[i - 1]
		var reached := false
		for j in 760:
			var delta := Vector2(p.x - actor.position.x, p.z - actor.position.z)
			if delta.length() < .15:
				reached = true
				break
			actor.yaw = delta.angle()
			cmd.move.x = clampf(delta.length() * 1.2, .25, 1)
			actor.run_tick(cmd, DT, sound)
			ticks += 1
			if not layout.contains(actor.position) or actor.position.y < -7.0:
				break
		if not reached:
			_check(false, "%s mode %d blocked %s to %s at %s" % [title, mode, pre, p, actor.position])
			return
	runs += 1
	if mode == 1 and title == "route":
		print("Map %d base to base %.2f s" % [arena, ticks * DT])

func _plan() -> void:
	var plan := Layout.objectives(arena)
	var markers := []
	for key in ["center", "a", "b", "red", "yellow"]:
		var p: Vector3 = plan[key]
		_area(p, key)
		for other: Vector3 in markers:
			_check(other.distance_to(p) >= 3.8, "%s %s too close to %s" % [key, p, other])
		markers.append(p)
	_check(plan.route.front() == plan.red and plan.route.back() == plan.yellow, "reversed bases")
	_check(plan.route.has(plan.center), "missed control point")
	_check(plan.to_a.back() == plan.a and plan.to_b.back() == plan.b, "branch endpoint mismatch")
	if arena == Layout.SITE_B:
		_check(plan.center == Layout.DATA[arena].SITE, "wrong raised platform")
	if Layout.original(arena):
		for code: String in layout.sites():
			var key := "center" if code == "C" else code.to_lower()
			_check(layout.sites()[code] == plan[key], "objective differs from the HUD")
	for key in ["route", "to_a", "to_b"]:
		var points: Array = plan[key]
		_check(plan.route.has(points[0]), "invalid branch start")
		_profile(points, key)
		for direction in 2:
			for mode in 3:
				_walk(points, mode, key if direction == 0 else key + " reverse")
			points.reverse()
		Layout.objectives(arena)[key].clear()
		_check(not Layout.objectives(arena)[key].is_empty(), "shared mutable route " + key)

func _physics_process(_dt: float) -> bool:
	if layout.get_physics_process_delta_time() <= 0:
		return false
	space = layout.get_world_3d().direct_space_state
	if arena >= 0:
		_plan()
	else:
		_check(Layout.objectives(-1).is_empty(), "invalid arena has goals")
	arena += 1
	if arena > Layout.LAB:
		print("FAIL " if failures else "PASS ", "objective paths=", runs, " errors=", failures)
		quit(1 if failures else 0)
		return true
	layout.configure(arena, false)
	actor.world_mask(Layout.mask(arena))
	body.collision_mask = Layout.mask(arena)
	ray.collision_mask = Layout.mask(arena)
	return false
