extends MeshInstance3D
## Hits are resolved instantly by the simulation. A short-lived moving round
## carries the result from the rendered muzzle to that exact contact point.
const STREAK := preload("res://shaders/tracer.gdshader")
const Ballistics = preload("res://logic/ballistics.gd")
const Options = preload("res://logic/arena_options.gd")
const MARK := preload("res://shaders/impact.gdshader")
const MARK_COUNT := 96
const VISIBLE_MARKS := [24, 56, MARK_COUNT]
const BULLET_SPARKS := [2, 5, 8]
const PELLET_SPARKS := [1, 2, 3]
const MAX_ROUNDS := 64
const TRAIL := 0.068
const MAX_WIDTH_DISTANCE := 24.0
const IMPACT_SCALE := 1.8
const NORMAL_OFFSET := 0.011

class Round:
	var start: Vector3
	var stop: Vector3
	var normal := Vector3.ZERO
	var color: Color
	var width: float
	var travel: float
	var age := 0.0
	var impact := false
	var heavy := false
	var primary := false
	var local := false

var rounds: Array[Round] = []
var impacts := 0
var _pool: Array[Round] = []
var _strips := ImmediateMesh.new()
var _marks := MultiMesh.new()
var _next_mark := 0
var quality := Options.Quality.HIGH:
	set(value):
		if value != quality:
			quality = value
			if _marks.instance_count > 0:
				# Keep live rounds. On raising the cap, fill new slots before
				# displaying them so old scorch marks cannot reappear.
				_marks.visible_instance_count = mini(_marks.visible_instance_count, VISIBLE_MARKS[quality])
				_next_mark = _marks.visible_instance_count % VISIBLE_MARKS[quality]
var _random := RandomNumberGenerator.new()
@onready var game = get_parent()

func _ready() -> void:
	mesh = _strips
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := ShaderMaterial.new()
	paint.shader = STREAK
	material_override = paint
	var surface := QuadMesh.new()
	var scorch := ShaderMaterial.new()
	scorch.shader = MARK
	surface.material = scorch
	_marks.transform_format = MultiMesh.TRANSFORM_3D
	_marks.mesh = surface
	_marks.instance_count = MARK_COUNT
	var marks := MultiMeshInstance3D.new()
	marks.name = "BulletMarks"
	marks.multimesh = _marks
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marks)
	reset()

func reset() -> void:
	rounds.clear()
	impacts = 0
	_next_mark = 0
	_marks.visible_instance_count = 0
	_strips.clear_surfaces()

func launch(muzzle: Vector3, origin: Vector3, ends: PackedVector3Array, weapon: int, local: bool,
		listener := Vector3.INF) -> void:
	var heavy := weapon == 2
	var speed := 184.0 if heavy else 225.0
	var min_duration := 0.070 if local else 0.044
	var limit := Ballistics.shot_range(weapon) - 0.001
	var color := Color("ff8416") if local else Color("ff3914")
	var distant := not local and listener.is_finite() and origin.distance_squared_to(listener) > 24.0 * 24.0
	for i in ends.size():
		# A scattergun can only reach 15 m. Keep three representative streaks
		# at range and all nine for nearby shots or the local weapon.
		if distant and heavy and i % 3 != 0:
			continue
		var stop := ends[i]
		var ray := stop - origin
		if ray.length_squared() < 0.001:
			continue
		if rounds.size() >= MAX_ROUNDS:
			var oldest_remote := 0
			while oldest_remote < rounds.size() and rounds[oldest_remote].local:
				oldest_remote += 1
			if oldest_remote == rounds.size():
				if not local:
					return
				oldest_remote = 0
			rounds.remove_at(oldest_remote)
		var point: Round
		if _pool.is_empty():
			point = Round.new()
		else:
			point = _pool.pop_back()
			point.normal = Vector3.ZERO
			point.age = 0.0
			point.impact = false
		point.heavy = heavy
		point.primary = i == 0
		point.local = local
		# The viewmodel is drawn in front of nearby walls. Keep that trick
		# from putting short, point-blank tracers on the other side of a wall.
		point.start = muzzle if ray.dot(stop - muzzle) > 0 else origin.lerp(stop, 0.20)
		point.stop = stop
		point.travel = clampf(point.start.distance_to(stop) / speed, min_duration, 0.255)
		point.width = (0.010 if point.primary else 0.0056) if local else (0.009 if point.primary else 0.0054)
		point.color = color
		if not point.primary:
			point.color.a = 0.79
		if ray.length() < limit and (not distant or stop.distance_squared_to(listener) < 28.0 * 28.0):
			var hit: Dictionary = game.trace(origin, stop + ray.normalized() * 0.06)
			if not hit.is_empty() and stop.distance_squared_to(hit.position) < 0.01:
				point.normal = hit.normal
				point.stop = hit.position
		rounds.append(point)

func _impact(point: Round) -> void:
	point.impact = true
	if point.normal.is_zero_approx():
		return
	var dir := point.normal
	var spot := point.stop + dir * 0.006
	var size_px := _random.randf_range(0.082, 0.112) * (0.83 if point.heavy else 1.0)
	var spin := Basis(Vector3.BACK, _random.randf_range(-PI, PI))
	var align := Basis(Quaternion(Vector3.BACK, dir))
	var placement := Transform3D((align * spin).scaled(Vector3.ONE * size_px), spot)
	_marks.set_instance_transform(_next_mark, placement)
	_next_mark = (_next_mark + 1) % VISIBLE_MARKS[quality]
	impacts += 1
	_marks.visible_instance_count = mini(VISIBLE_MARKS[quality], _marks.visible_instance_count + 1)
	var count: int = PELLET_SPARKS[quality] if point.heavy else BULLET_SPARKS[quality]
	game.combat.sparks.spray(spot + dir*0.025, count, Color("ffc366"), 0.88)

func tick(dt: float, camera: Camera3D) -> void:
	if rounds.is_empty():
		return
	_strips.clear_surfaces()
	var pose := camera.global_transform
	var eye := pose.origin
	var forward := -pose.basis.z
	var frustum: Array[Plane]
	var begun := false
	for i in range(rounds.size() - 1, -1, -1):
		var bullet := rounds[i]
		bullet.age += dt
		if bullet.age >= bullet.travel and not bullet.impact:
			_impact(bullet)
		if bullet.age >= bullet.travel + TRAIL:
			rounds.remove_at(i)
			# A caller may still be inspecting the public Round after it expires.
			if bullet.get_reference_count() == 1:
				_pool.append(bullet)
			continue
		var progress := minf(1, bullet.age / bullet.travel)
		var behind := clampf((bullet.age - TRAIL) / bullet.travel, 0, 1)
		if bullet.local:
			# Spend a few frames escaping the muzzle in perspective, even
			# when looking straight down the shot at a distant wall.
			progress *= progress
			behind *= behind
		var head := bullet.start.lerp(bullet.stop, progress)
		var tail := bullet.start.lerp(bullet.stop, behind)
		var head_depth := (head - eye).dot(forward)
		var tail_depth := (tail - eye).dot(forward)
		if head_depth < 0 and tail_depth < 0:
			continue
		# Only consider clipping off-axis remote rounds. A central streak
		# can be drawn directly, without constructing the camera planes.
		if not bullet.local and eye.distance_squared_to(head) > 1.25 * head_depth * head_depth \
				and eye.distance_squared_to(tail) > 1.25 * tail_depth * tail_depth:
			if frustum.is_empty():
				frustum = camera.get_frustum()
			if _outside(frustum, head, tail, bullet.width):
				continue
		if not begun:
			_strips.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			begun = true
		var side := (head-tail).cross(eye-tail).normalized()
		if side.is_zero_approx():
			side = pose.basis.x
		var alpha := bullet.color
		alpha.a *= 1.0 - smoothstep(bullet.travel, bullet.travel + TRAIL, bullet.age)
		var a := side * clampf(eye.distance_to(tail), 1.1, MAX_WIDTH_DISTANCE) * bullet.width
		var b := side * clampf(eye.distance_to(head), 1.1, MAX_WIDTH_DISTANCE) * bullet.width
		_quad(tail-a, tail+a, head+b, head-b, alpha, 0.0)
		if not bullet.impact or (bullet.age - bullet.travel < 0.025 and not bullet.normal.is_zero_approx()):
			var r := b.length() * (IMPACT_SCALE if bullet.impact else 1.25)
			var dx := pose.basis.x * r
			var dy := pose.basis.y * r
			head += bullet.normal * NORMAL_OFFSET
			_quad(head-dx-dy, head-dx+dy, head+dx+dy, head+dx-dy, alpha, 2.0)
	if begun:
		_strips.surface_end()

func _outside(frustum: Array[Plane], head: Vector3, tail: Vector3, width: float) -> bool:
	# Leave room for both the strip and the diagonal of an impact billboard.
	var margin := width * MAX_WIDTH_DISTANCE * IMPACT_SCALE * 1.415 + NORMAL_OFFSET
	for plane in frustum:
		if plane.distance_to(head) > margin and plane.distance_to(tail) > margin:
			return true
	return false

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, u: float) -> void:
	_strips.surface_set_color(color)
	_strips.surface_set_uv(Vector2(u, 0))
	_strips.surface_add_vertex(a)
	_strips.surface_set_uv(Vector2(u, 1))
	_strips.surface_add_vertex(b)
	_strips.surface_set_uv(Vector2(u + 1, 1))
	_strips.surface_add_vertex(c)
	_strips.surface_set_uv(Vector2(u, 0))
	_strips.surface_add_vertex(a)
	_strips.surface_set_uv(Vector2(u + 1, 1))
	_strips.surface_add_vertex(c)
	_strips.surface_set_uv(Vector2(u + 1, 0))
	_strips.surface_add_vertex(d)
