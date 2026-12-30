extends MeshInstance3D
## Low, depth-tested edge. Static geometry changes only when the zone moves.
const Point = preload("res://logic/point_match.gd")
const Rules = Point.Rules
const COLORS := [Color("64dcfa"), Color("ff5858"), Color("ffce37"), Color("ff9640")]
const N := 48
var surface := StandardMaterial3D.new()
var _at := Vector3.INF
var _radius := 0.0
var _status := -1

func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	surface.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = surface
	hide()

func sync(state: Dictionary) -> void:
	var objective: Dictionary = state.get("objective", {})
	if state.get("phase") != Rules.LIVE or objective.get("marks", []).is_empty() \
			or Rules.scenario(state.rules) not in [Rules.POINT, Rules.MOVING]:
		hide()
		return
	present(objective.marks[0], Point.RADIUS, objective.get("stage", 0), Point.Layout.mask(Rules.arena(state.rules)))

func present(at: Vector3, radius: float, stage: int, layers: int) -> void:
	if _status != stage:
		surface.albedo_color = COLORS[clampi(stage, 0, COLORS.size() - 1)]
		_status = stage
	if at != _at or radius != _radius:
		_at = at
		_radius = radius
		global_position = at
		_bake(layers)
	show()

func _bake(layers: int) -> void:
	var result := ImmediateMesh.new()
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = layers
	var edge := PackedVector3Array()
	for i in N:
		var p := Vector3.RIGHT.rotated(Vector3.UP, TAU * float(i) / N) * _radius
		ray.from = _at + p + Vector3.UP * 1.4
		ray.to = _at + p - Vector3.UP * 1.7
		var floor_hit := space.intersect_ray(ray)
		if floor_hit:
			p.y = floor_hit.position.y - _at.y
		edge.append(p + Vector3.UP * 0.045)
	result.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in N:
		var start := edge[i]
		var finish := edge[(i + 1) % N]
		if absf(finish.y - start.y) > 0.4:
			continue
		var end := start.lerp(finish, 0.88)
		var rise := Vector3.UP * (0.18 if i % 4 == 0 else 0.065)
		for p in [start, end, start + rise, start + rise, end, end + rise]:
			result.surface_add_vertex(p)
	result.surface_end()
	mesh = result
