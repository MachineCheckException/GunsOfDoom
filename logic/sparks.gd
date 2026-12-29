extends MultiMeshInstance3D
## A bounded batch of pixel sparks. Updating from game ticks freezes them on the map.
const LIMIT := 512
var _rng := RandomNumberGenerator.new()
var _points := PackedVector3Array()
var _motion := PackedVector3Array()
var _life := PackedFloat32Array()
var _colors := PackedColorArray()
var _sizes := PackedFloat32Array()
# Absolute counters bound the portion of the ring that can still be alive.
var _oldest := 0
var _head := 0

func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	var cube := BoxMesh.new()
	cube.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = cube
	multimesh.instance_count = LIMIT
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_points.resize(LIMIT)
	_motion.resize(LIMIT)
	_life.resize(LIMIT)
	_colors.resize(LIMIT)
	_sizes.resize(LIMIT)
	reset()

func reset() -> void:
	_rng.seed = 197
	_oldest = 0
	_head = 0
	_life.fill(0)
	multimesh.visible_instance_count = 0

func spray(at: Vector3, count: int, color: Color, strength := 1.0) -> void:
	var lifetime := minf(1, strength + 0.35)
	var scale_factor := minf(1.3, strength + 0.3)
	for i in count:
		var slot := _head % LIMIT
		_points[slot] = at
		_motion[slot] = Vector3(_rng.randf_range(-2.2, 2.2), _rng.randf_range(0.25, 2.8), _rng.randf_range(-2.2, 2.2)) * strength
		_life[slot] = _rng.randf_range(0.09, 0.42) * lifetime
		_colors[slot] = color.lerp(Color("ffefac"), _rng.randf() * 0.88)
		_sizes[slot] = _rng.randf_range(0.012, 0.052) * scale_factor
		_head += 1
	_oldest = maxi(_oldest, _head - LIMIT)

func tick(delta: float) -> void:
	if _oldest == _head:
		return
	while _oldest < _head and _life[_oldest % LIMIT] <= 0.0:
		_oldest += 1
	# Draw low slots first on wrap to preserve the original instance order.
	var first := _oldest % LIMIT
	var end := first + _head - _oldest
	var n := 0
	if end > LIMIT:
		n = _draw_range(0, end - LIMIT, delta, 0)
	multimesh.visible_instance_count = _draw_range(first, mini(end, LIMIT), delta, n)

func _draw_range(first: int, end: int, delta: float, n: int) -> int:
	var batch := multimesh
	for i in range(first, end):
		if _life[i] <= 0.0:
			continue
		_life[i] -= delta
		var velocity := _motion[i]
		var point := _points[i] + velocity * delta
		_points[i] = point
		velocity.y -= 10.1 * delta
		_motion[i] = velocity
		var size := _sizes[i] * clampf(_life[i] * 8.0, 0.05, 1.0)
		batch.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * size), point))
		batch.set_instance_color(n, _colors[i])
		n += 1
	return n
