extends "res://tests/arena_layout.gd"
## Re-run every spawn/lane pair with a sprint slide, then a climb. Most
## authored routes are open on purpose. The second pass places a test
## crate in a flat stretch of the real route, on a private physics layer.
const LEDGE := 1 << 19
const HEIGHT := .8
const Mantle = preload("res://logic/mantle.gd")
var crate := StaticBody3D.new()
var slides := 0
var climbs := 0
var walls := 0
var longest := 0.0
var arena_id := Layout.LONG
var mask := 1

func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("FAIL ", reason)

func _initialize() -> void:
	super._initialize()
	var hull := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.12, HEIGHT, 1)
	hull.shape = box
	crate.add_child(hull)
	crate.collision_layer = LEDGE
	crate.collision_mask = 0
	crate.position.y = -60
	root.add_child(crate)

func _clear(direction: Vector3) -> bool:
	# Leave room for both the standing cylinder above the obstacle
	# and the landing beside it. Reject thin ledges and inclines.
	for distance in [-.6, .05, .65, 1.18, 1.7, 2.45]:
		var here: Vector3 = actor.position + direction * distance
		var ray := PhysicsRayQueryParameters3D.create(here + Vector3.UP * 3.0, here - Vector3.UP * .12, mask)
		var floor_hit := space.intersect_ray(ray)
		if floor_hit.is_empty() or absf(floor_hit.position.y - here.y) > .015:
			return false
	return true

func _place() -> void:
	var basis := Basis(Vector3.UP, -actor.yaw)
	crate.transform = Transform3D(basis, actor.position + basis.x * 1.18 + Vector3.UP * HEIGHT * .5)
	crate.force_update_transform()
	actor.world_mask(mask | LEDGE)

func _traverse(index: int, lane: int, climb: bool) -> void:
	var label := "%d:%d/%d %s" % [arena_id, index, lane, "climb" if climb else "slide"]
	actor.world_mask(mask)
	actor.reset(layout.feet(index))
	var cmd := Command.new()
	cmd.sprint = not climb
	var started := false
	var active := 0
	var travel := 0.0
	for point: Vector2 in layout.route(index, lane):
		var goal := _at(point)
		var reached := false
		for i in 1150:
			var delta := Vector2(goal.x - actor.position.x, goal.z - actor.position.z)
			if delta.length() < .16:
				reached = true
				break
			actor.yaw = delta.angle()
			cmd.move.x = clampf(delta.length() * 1.2, .25, 1)
			cmd.jump = false
			cmd.crouch = false
			var before := actor.position
			if not started and i >= 8 and actor.is_on_floor():
				if climb and delta.length() > 2.8 and _clear(actor.facing()):
					_place()
					cmd.jump = true
				elif not climb and delta.length() > 2.7 and actor.velocity.dot(actor.facing()) > Runner.RUN * .90:
					cmd.crouch = true
			actor.run_tick(cmd, DT, sound)
			if cmd.jump or cmd.crouch:
				started = true
				active = Mantle.DURATION if climb else Runner.SLIDE_TICKS
			if active:
				active -= 1
				var step := actor.position - before
				if climb:
					_check(actor.mantle.remaining == active and not actor.can_fire(), label + " mantle lost")
					_check(step.length() < .125, label + " teleported")
					if not active:
						_check(absf(actor.position.y - (crate.position.y + HEIGHT * .5)) < .01, label + " no support")
						climbs += 1
				else:
					var speed := Vector2(step.x, step.z).length()
					_check(speed < Runner.RUN * DT + .003, label + " free speed")
					travel += speed
					if actor.slide_ticks != active:
						_check(actor.slide_ticks == 0 and not actor.is_on_floor(), label + " slide lost")
						active = 0
					if not active:
						slides += 1
						longest = maxf(longest, travel)
			if layout.fell(actor.position):
				_check(false, label + " escaped at " + str(actor.position))
				return
		if not reached:
			_check(false, label + " blocked at " + str(actor.position) + " to " + str(goal))
			return
	_check(started and not active, label + " action missing")
	routes += 1


func _wall_contact(edge: Vector3, direction: Vector3) -> bool:
	# Find a genuinely open approach from inside. Avoid counting a
	# neighbouring roof, a spawn screen or a crate as the perimeter.
	var start := edge - direction * 2.4
	var ray := PhysicsRayQueryParameters3D.create(start + Vector3.UP * 3.35, start - Vector3.UP * 6, mask)
	var floor_hit := space.intersect_ray(ray)
	if floor_hit.is_empty() or floor_hit.normal.y < .99:
		return false
	start.y = floor_hit.position.y + .005
	if start.y > 3.1:
		return false
	ray.from = start + Vector3.UP * .72
	ray.to = ray.from + direction * 2.9
	var face := space.intersect_ray(ray)
	if face.is_empty() or absf(ray.from.distance_to(face.position) - 2.4) > .015:
		return false
	var volume := PhysicsShapeQueryParameters3D.new()
	var probe := BoxShape3D.new()
	probe.size = Vector3(2.28, Runner.STANDING, 1)
	volume.shape = probe
	volume.collision_mask = mask
	volume.transform = Transform3D(Basis(Vector3.UP, -Vector2(direction.x, direction.z).angle()),
			start + direction * .84 + Vector3.UP * (Runner.STANDING * .5 + .01))
	if not space.intersect_shape(volume, 1).is_empty():
		return false
	ray.from = start + direction * 2 + Vector3.UP * .3
	ray.to = ray.from - Vector3.UP * .6
	var foot := space.intersect_ray(ray)
	if foot.is_empty() or absf(foot.position.y - start.y) > .02:
		return false
	var cmd := Command.new()
	cmd.sprint = true
	cmd.move.x = 1
	actor.world_mask(mask)
	actor.reset(start)
	actor.yaw = Vector2(direction.x, direction.z).angle()
	for i in 96:
		cmd.crouch = i == 14
		cmd.jump = i == 54
		actor.run_tick(cmd, DT, sound)
		if i == 54:
			_check(actor.velocity.y > 0, "jump did not start at %s" % edge)
		if i == 14:
			_check(actor.slide_ticks == Runner.SLIDE_TICKS - 1, "no slide on approach to %s" % edge)
		_check(not actor.mantle.remaining and not layout.fell(actor.position), "climbed perimeter at %s" % edge)
	_check(absf((edge - actor.position).dot(direction) - Runner.RADIUS) < .02, "no wall contact %s" % edge)
	return true

func _walls(data: GDScript) -> void:
	var b: Rect2 = data.BOUNDS
	var center := _at(b.get_center())
	var size := Vector3(b.size.x, 0, b.size.y) / Layout.UNITS
	for direction: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var touched := false
		for i in 61:
			var offset := direction.cross(Vector3.UP) * ((i + .5) / 61 - .5)
			if _wall_contact(center + (direction * .5 + offset) * size, direction):
				touched = true
				walls += 1
				break
		_check(touched, "no wall approach %s %s" % [layout.title(), direction])

func _physics_process(_dt: float) -> bool:
	if layout.get_physics_process_delta_time() <= 0:
		return false
	space = layout.get_world_3d().direct_space_state
	mask = Layout.mask(arena_id)
	var data: GDScript = Layout.DATA[arena_id]
	_walls(data)
	var prior := routes
	for spawn in data.SPAWNS.size():
		for lane in data.LANES.size():
			_traverse(spawn, lane, false)
			_traverse(spawn, lane, true)
	print(layout.title(), " paths=", routes - prior)
	if arena_id < Layout.LAB:
		arena_id += 1
		layout.configure(arena_id, false)
		return false
	_check(slides == climbs and slides * 2 == routes and routes > 0, "uneven coverage")
	print("FAIL " if failures else "PASS ", "routes=", routes, " slides=", slides, " climbs=", climbs,
			" walls=", walls, " max slide=%.3f m failures=%d" % [longest, failures])
	quit(1 if failures else 0)
	return true
