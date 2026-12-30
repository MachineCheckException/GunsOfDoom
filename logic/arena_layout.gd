extends Node3D
## Static barriers live in the same World3D as the unmodified map. Only a
## compact-room runner and its traces include that layout’s barrier layer.
const Runner = preload("res://logic/runner.gd")
const Wood = preload("res://logic/wood_panel.gd")
const Plan = preload("res://logic/arena_plan.gd")
const Detail = preload("res://logic/arena_detail.gd")
const Zones = preload("res://logic/compact_zones.gd")
const FULL := 0
const LONG := 1
const MID := 2
const TUNNELS := 3
const SITE_B := 4
const TERMINAL := 5
const FACTORY := 6
const ROOFS := 7
const MALL := 8
const LAB := 9
const SPILLWAY := 10
const Intake = preload("res://logic/arena_spillway.gd")
const BARRIER := 8
const DATA := {
	LONG: preload("res://logic/arena_long.gd"),
	MID: preload("res://logic/arena_mid.gd"),
	TUNNELS: preload("res://logic/arena_tunnels.gd"),
	SITE_B: preload("res://logic/arena_site_b.gd"),
	TERMINAL: preload("res://logic/arena_terminal.gd"),
	FACTORY: preload("res://logic/arena_factory.gd"),
	ROOFS: preload("res://logic/arena_roofs.gd"),
	MALL: preload("res://logic/arena_mall.gd"),
	LAB: preload("res://logic/arena_lab.gd"),
	SPILLWAY: Intake,
}
const Goals = preload("res://logic/arena_objectives.gd")
const OBJECTIVES := {
	FULL: Goals.FULL,
	LONG: Goals.LONG,
	MID: Goals.MID,
	TUNNELS: Goals.TUNNELS,
	SITE_B: Goals.SITE_B,
	TERMINAL: Goals.TERMINAL,
	FACTORY: Goals.FACTORY,
	ROOFS: Goals.ROOFS,
	MALL: Goals.MALL,
	LAB: Goals.LAB,
	SPILLWAY: Intake.OBJECTIVES,
}
const UNITS := 40.0
const RECENT := 12 * 70
var arena := FULL
var _recent_deaths: Array[Vector4] = []
var _last_death: Dictionary[int, int] = {}
var _used := PackedInt64Array()
var _clearance := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _panels: Array[Transform3D] = []
var _rails: Array[Transform3D] = []
var _body: StaticBody3D
var last_fallback := ""

var wood: Wood
var overview: Texture2D
var _world: World3D
var _previous_environment: Environment
var _map_environment: Environment
var _model: Detail
var spillway: Intake
var _quality := 1

func set_quality(level: int) -> void:
	_quality = level
	if _model:
		_model.set_quality(level)

static func objectives(id: int) -> Dictionary:
	return Goals.read(OBJECTIVES.get(id, {}))

static func original(id: int) -> bool:
	return id >= TERMINAL

static func mask(id: int) -> int:
	if id == FULL:
		return 1
	if id == SPILLWAY:
		# The range uses bit 12, the next sequential arena layer.
		return 1 << 15
	var layer := BARRIER << (id - 1)
	return layer if original(id) else 1 | layer

func _exit_tree() -> void:
	_restore_environment()

func _restore_environment() -> void:
	if _world and _world.environment == _map_environment:
		_world.environment = _previous_environment
	_previous_environment = null
	_map_environment = null
	_world = null

func configure(id: int, draw: bool) -> void:
	_restore_environment()
	overview = null
	_model = null
	spillway = null
	wood = null
	if _body:
		remove_child(_body)
		_body.queue_free()
		_body = null
	_recent_deaths.clear()
	_last_death.clear()
	last_fallback = ""
	arena = id
	_used.resize(0)
	if id == FULL:
		return
	var data: GDScript = DATA[id]
	_used.resize(data.SPAWNS.size())
	_used.fill(-RECENT)
	var hull := CylinderShape3D.new()
	hull.radius = Runner.RADIUS
	hull.height = Runner.STANDING
	_clearance.shape = hull
	_clearance.collision_mask = mask(id)
	_ray.collision_mask = mask(id)
	if id == SPILLWAY:
		_body = StaticBody3D.new()
		_body.collision_layer = mask(id)
		_body.collision_mask = 0
		spillway = Intake.new()
		spillway.draw = draw
		_body.add_child(spillway)
		add_child(_body)
		if draw:
			overview = spillway.overview()
			_world = get_world_3d()
			_previous_environment = _world.environment
			_map_environment = load("res://scenes/dusk.tres")
			_world.environment = _map_environment
		return
	if original(id):
		# The server only loads a scene of primitive physics shapes. Keep
		# render resources out of startup and release them on return to Full.
		var folder: String = data.FOLDER
		var physics: PackedScene = load("res://art/%s/structure.tscn" % folder)
		_body = physics.instantiate()
		_body.collision_layer = mask(id)
		if id == FACTORY:
			wood = Wood.mount(_body, Wood.FACTORY, PI * .5, mask(id), draw)
		if draw:
			var visual: PackedScene = load("res://scenes/%s.tscn" % folder)
			_model = visual.instantiate()
			_model.set_quality(_quality)
			_body.add_child(_model)
			overview = load("res://art/%s/overview.res" % folder)
			_world = get_world_3d()
			_previous_environment = _world.environment
			_map_environment = _model.get_meta("environment")
			_world.environment = _map_environment
		add_child(_body)
		return
	_body = StaticBody3D.new()
	_body.name = "Barriers"
	_body.collision_layer = mask(id) & ~1
	_body.collision_mask = 0
	var b: Rect2 = data.BOUNDS
	# Overlap the corners. The edge of the playable area is the inside face.
	for x in [b.position.x - 12, b.end.x]:
		_box(Rect2(x, b.position.y - 12, 12, b.size.y + 24), -300, 480, draw, true)
	for y in [b.position.y - 12, b.end.y]:
		_box(Rect2(b.position.x, y, b.size.x, 12), -300, 480, draw, true)
	for item: Array in data.COVER:
		_box(item[0], item[1] - 2, item[2], draw, false)
	if draw:
		overview = load(Plan.COMPACT % Plan.TAGS[id])
		_batch(_panels, "res://art/dust_ii/textures/de_dust2_material_17.png", Color.WHITE)
		_batch(_rails, "res://art/dust_ii/textures/de_dust2_material_21.png", Color(0.55, 0.52, 0.5))
	add_child(_body)

func _box(r: Rect2, bottom: float, top: float, draw: bool, border: bool) -> void:
	var c := r.get_center()
	var origin := Vector3(c.x, (bottom + top) * 0.5, -c.y) / UNITS
	var box := BoxShape3D.new()
	box.size = Vector3(r.size.x, top - bottom, r.size.y) / UNITS
	var shape := CollisionShape3D.new()
	shape.position = origin
	shape.shape = box
	_body.add_child(shape)
	if not draw:
		return
	# Solid, double-sided barricades. Keep their visual tops below the
	# skyline while the outer collision continues above any reachable ledge.
	var high := 160.0 if border else top
	var size := Vector3(box.size.x, (high - bottom) / UNITS, box.size.z)
	origin.y = (bottom + high) * 0.5 / UNITS
	_panels.append(Transform3D(Basis.from_scale(size), origin))
	var strip := Vector3(size.x + 0.035, 0.14, size.z + 0.035)
	for h in [high - 3, high - 38, high - 82]:
		if h - 3 < bottom:
			continue
		origin.y = h / UNITS
		_rails.append(Transform3D(Basis.from_scale(strip), origin))

func _batch(instances: Array[Transform3D], texture: String, tint: Color) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = load(texture)
	material.albedo_color = tint
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * 0.55
	var mesh := BoxMesh.new()
	mesh.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = instances.size()
	for i in instances.size():
		batch.set_instance_transform(i, instances[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	_body.add_child(node)
	instances.clear()

func title() -> String:
	return DATA[arena].TITLE if original(arena) else Plan.TITLES[arena]

func zone(point: Vector3) -> String:
	match arena:
		LONG: return Zones.long_a(point)
		MID: return Zones.mid(point)
		TUNNELS: return Zones.tunnels(point)
		SITE_B: return Zones.site_b(point)
	return DATA[arena].zone(point) if original(arena) else ""

func sites() -> Dictionary[String, Vector3]:
	var points: Dictionary[String, Vector3] = {}
	if original(arena):
		points.assign(DATA[arena].SITES)
	elif arena == SITE_B:
		points["B"] = DATA[arena].SITE
	return points

func map_uv(point: Vector3) -> Vector2:
	if arena == FULL:
		return (Vector2(128, 169) + Vector2(point.x, point.z) * 1.8) / Vector2(224, 220)
	return Plan.project(DATA[arena].BOUNDS,point)/Plan.SIZE

# Match the authoritative fall threshold. Interior shafts stay inside
# the horizontal bounds until the player's body drops into the kill zone.
func fell(point: Vector3) -> bool:
	return point.y < -8.0 or not contains(point)

func contains(point: Vector3) -> bool:
	return arena == FULL or DATA[arena].BOUNDS.has_point(Vector2(point.x, -point.z) * UNITS)

func feet(index: int) -> Vector3:
	var p: Vector4 = DATA[arena].SPAWNS[index]
	return Vector3(p.x, p.z + 0.2, -p.y) / UNITS

func yaw(index: int) -> float:
	return DATA[arena].SPAWNS[index].w

func team_spawn_count() -> int:
	return DATA[arena].TEAM_SPAWNS if arena == SITE_B else _used.size()

# East/north waypoints follow walkable ground, with the original slope and
# staircase heights supplied by movement. A bot can follow either lane.
func route(index: int, lane: int) -> Array:
	var data: GDScript = DATA[arena]
	var path: Array = data.LANES[lane].duplicate()
	if index >= team_spawn_count():
		return data.rear_route(index, lane)
	if index >= team_spawn_count() / 2:
		path.reverse()
	if arena == MID:
		path = data.crossing(index, lane) + path
	return data.EXITS[index] + path

func exposed(space: PhysicsDirectSpaceState3D, eye: Vector3, pos: Vector3) -> bool:
	_ray.from = eye
	var shoulder := (pos - eye).cross(Vector3.UP).normalized() * 0.26
	for offset: Vector3 in [Vector3.UP * Runner.EYE, Vector3.UP, Vector3.UP * 0.4,
			Vector3.UP * 1.28 + shoulder, Vector3.UP * 1.28 - shoulder]:
		_ray.to = pos + offset
		if space.intersect_ray(_ray).is_empty():
			return true
	return false

func pick(space: PhysicsDirectSpaceState3D, fighter, fighters: Dictionary,
		rng: RandomNumberGenerator, tick: int, roaming := false) -> int:
	# Teams use opposite bases. Free-for-all and asymmetric modes can use
	# either side and extra alcoves without mistaking allies for enemies.
	var half := team_spawn_count() >> 1
	var any_base: bool = roaming or fighter.team < 0
	var start := half if not any_base and fighter.team == 1 else 0
	var end := _used.size() if any_base else start + half
	# Blocked spawns retry. Count the death only once per life.
	var key: int = fighter.body.get_instance_id()
	if fighter.last_spawn >= 0 and _last_death.get(key, -1) != fighter.life:
		_last_death[key] = fighter.life
		var death: Vector3 = fighter.body.position
		_recent_deaths.append(Vector4(death.x, death.y, death.z, tick))
	while not _recent_deaths.is_empty() and _recent_deaths.front().w < tick - RECENT:
		_recent_deaths.pop_front()
	var best := -1
	var best_exposure := 2147483647
	var best_score := -INF
	for i in range(start, end):
		var pos := feet(i)
		_clearance.transform.origin = pos + Vector3.UP * (Runner.STANDING * 0.5)
		if not space.intersect_shape(_clearance, 1).is_empty():
			continue
		var distance := 32.0
		var visible := 0
		var occupied := false
		for other in fighters.values():
			if other == fighter or other.life == 0 or other.body.hp <= 0:
				continue
			var delta: Vector3 = pos - other.body.position
			# Test cylinder overlap even when the camper is in mid-jump.
			if absf(delta.y) < Runner.STANDING and Vector2(delta.x, delta.z).length() < Runner.RADIUS * 2.0 + 0.1:
				occupied = true
				break
			if fighter.team >= 0 and fighter.team == other.team:
				continue
			distance = minf(distance, delta.length())
			if exposed(space, other.body.eye(), pos):
				visible += 1
		if occupied or visible > best_exposure:
			continue
		var score := distance + rng.randf_range(0, 3.0)
		if i == fighter.last_spawn:
			score -= 4.0
		score -= 5.0 * maxf(0, 1.0 - float(tick - _used[i]) / RECENT)
		for p in _recent_deaths:
			score -= maxf(0, 6.0 - pos.distance_to(Vector3(p.x, p.y, p.z))) * (1.0 - (tick - p.w) / RECENT)
		if visible < best_exposure or score > best_score:
			best = i
			best_exposure = visible
			best_score = score
	# Let the caller retry if a future rule overfills this area.
	if best < 0:
		last_fallback = "no free spawn"
		return -1
	_used[best] = tick
	last_fallback = "" if best_exposure == 0 else "exposed to %d" % best_exposure
	return best
