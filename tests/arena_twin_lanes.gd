extends "res://tests/team_lanes.gd"
## Reuse the production pilot and the route completion checks. The room
## under test shares its map id with another room that places a temporary
## barrier on a lane. A neighbour must neither see nor collide with it.
const Field = preload("res://logic/field_devices.gd")
var owner := Course.new()
var devices := Field.new()
var separate := "--worlds" in OS.get_cmdline_user_args()
var stage := 0
var panels := 0
var mask := 0
var base := Vector3.INF
var position := Vector3.INF
var forward := Vector3.ZERO

func _initialize() -> void:
	super._initialize()
	if separate:
		var window := SubViewport.new()
		window.own_world_3d = true
		window.render_target_update_mode = SubViewport.UPDATE_DISABLED
		root.add_child(window)
		var map := StaticBody3D.new()
		var hull := CollisionShape3D.new()
		hull.shape = Match.MAP_SHAPE
		map.add_child(hull)
		window.add_child(map)
		window.add_child(owner)
	else:
		root.add_child(owner)
	owner.add_child(devices)

func _place() -> bool:
	var spawns := PackedVector3Array()
	for i in owner.board.team_spawn_count():
		spawns.append(owner.board.feet(i))
	devices.configure(owner._shot_ray.collision_mask, false, spawns)
	owner._create_fighter(-1, 0).body.world_mask(owner._shot_ray.collision_mask)
	for lanes: Array in owner._routes.approaches:
		for lane: PackedVector3Array in lanes:
			for i in range(1, lane.size()):
				var v := lane[i] - lane[i - 1]
				v.y = 0
				if v.length() < Field.OFFSET + .1:
					continue
				for f: float in [.55, .75, .95]:
					forward = v.normalized()
					var mark := lane[i - 1].lerp(lane[i], f)
					var feet := mark - forward * Field.OFFSET
					var box := Vector4(feet.x, feet.y + .005, feet.z, Runner.STANDING)
					position = devices.candidate(Field.BARRIER, box, forward, {0: box})
					if position.is_finite() and devices.deploy(Field.BARRIER, 0, 0, box, forward, {0: box}):
						base = feet + Vector3.UP * .005
						panels += 1
						return true
	return false

func _blocked(course: Course) -> bool:
	var origin := position + Vector3.UP * .5
	var ray := PhysicsRayQueryParameters3D.create(origin - forward * .7, origin + forward * .7,
			course._shot_ray.collision_mask)
	return not course._space.intersect_ray(ray).is_empty()

func _cross(course: Course) -> float:
	var actor := course.fighters[-1].body
	actor.reset(base)
	actor.yaw = Vector2(forward.x, forward.z).angle()
	var cmd := Runner.Command.new()
	cmd.move.x = 1.0
	for tick in 46:
		actor.run_tick(cmd, DT, course._sound)
	return (actor.position - position).dot(forward)

func _exercise() -> void:
	_check((owner.get_world_3d() != room.get_world_3d()) == separate, "worlds")
	_check((owner._shot_ray.collision_mask == room._shot_ray.collision_mask) == separate, "masks")
	_check(_blocked(owner) and not _blocked(room), "ray crossed a room boundary")
	var actor := room._create_fighter(-1, 0)
	actor.body.world_mask(mask)
	_check(_cross(owner) < -Runner.RADIUS and _cross(room) > .05, "player crossed a room boundary")
	_check(room._routes != owner._routes and room._routes.graph != owner._routes.graph, "owned graph")
	_check(owner._brains[0]._pilot._ray.collision_mask == owner._shot_ray.collision_mask, "owner pilot layer")
	_check(room._brains[0]._pilot._ray.collision_mask == mask, "pilot layer")
	_check(room._routes.approaches == owner._routes.approaches, "route contaminated by barrier")
	var options := room._routes.approaches
	for start in options.size():
		if not all and start != 0 and start != room.board.team_spawn_count() >> 1:
			continue
		for role in options[start].size():
			_one(actor.body, room._brains[0], start, role)
	print("TWIN_LANES arena=", arena, " panels=", panels, " runs=", checks, " errors=", failures)

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	if stage == 0:
		arena += 1
		if arena > Board.LAB:
			_check(panels == Board.LAB, "missing barriers")
			print("FAIL " if failures else "PASS ", "twin lanes worlds=", separate, " runs=", checks,
					" panels=", panels, " longest pause ticks=", longest, " errors=", failures)
			quit(1 if failures else 0)
			return false
		room.load_map(arena)
		owner.load_map(arena)
		mask = Board.mask(arena)
		owner._shot_ray.collision_mask = mask | Field.PRIVATE_LAYER
		if separate:
			mask |= Field.PRIVATE_LAYER
		room._shot_ray.collision_mask = mask
		stage = 1
	elif stage == 1:
		if _place():
			stage = 2
		else:
			_check(false, "placement")
			stage = 0
	else:
		_exercise()
		devices.reset()
		stage = 0
	return false
