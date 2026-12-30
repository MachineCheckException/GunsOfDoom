extends Node3D
## Procedural industrial yard. All dimensions follow the collision model.
## The whole playground takes one instanced draw per light pass. Clutter
## beyond the perimeter and optional route paint are separate batches.
const Structure = preload("res://tools/forge/structure.gd")
const Routes = Structure.Routes
const Doc = Structure.Doc
const INK := Color("233642")
const METAL := Color("455968")
const CONCRETE := Color("c2c4bb")
const CYAN := Color("318785")
const BRASS := Color("f5bd5b")
const ENAMEL := Color("efe7cd")
const RED := Color("e45b44")
const YELLOW := Color("ffcb41")
const CRATE := Color("995535")
const LINE := Color("63ead2")
var field := Structure.new()
var view := Camera3D.new()
var blocks := MultiMeshInstance3D.new()
var horizon := MultiMeshInstance3D.new()
var guide := MultiMeshInstance3D.new()
var _pieces: Array[Transform3D] = []
var _colors := PackedColorArray()
var _asset := BoxMesh.new()
var _flat := BoxMesh.new()

func _ready() -> void:
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("6490a0")
	sky.sky_horizon_color = Color("f4e3bf")
	sky.ground_horizon_color = sky.sky_horizon_color
	sky.ground_bottom_color = METAL
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d6e1ec")
	env.ambient_light_energy = .7
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	var background := WorldEnvironment.new()
	background.environment = env
	add_child(background)
	var sunlight := DirectionalLight3D.new()
	sunlight.rotation_degrees = Vector3(-54, 37, 0)
	sunlight.light_color = Color("fff1d2")
	sunlight.light_energy = .55
	sunlight.shadow_enabled = true
	sunlight.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sunlight.directional_shadow_max_distance = 115
	sunlight.shadow_bias = .1
	add_child(sunlight)
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.metallic_specular = .06
	_asset.material = paint
	var direct := paint.duplicate() as StandardMaterial3D
	direct.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flat.material = direct
	guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	horizon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(field)
	add_child(blocks)
	add_child(horizon)
	add_child(guide)
	add_child(view)
	view.projection = Camera3D.PROJECTION_ORTHOGONAL
	view.far = 140
	view.environment = env.duplicate()
	view.environment.background_mode = Environment.BG_COLOR
	view.environment.background_color = Color("192c35")
	_skyline()
	_batch(horizon)
	overview(1.5)

func _piece(position: Vector3, size: Vector3, color: Color, yaw := 0.0) -> void:
	_pieces.append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(size), position))
	_colors.append(color)

func _batch(node: MultiMeshInstance3D, flat := false) -> void:
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = _flat if flat else _asset
	data.instance_count = _pieces.size()
	for i in _pieces.size():
		data.set_instance_transform(i, _pieces[i])
		data.set_instance_color(i, _colors[i])
	node.multimesh = data
	_pieces.clear()
	_colors.clear()

func _skyline() -> void:
	# Sheds and two dock cranes remain outside all reachable space.
	for side in [-1, 1]:
		for i in 8:
			var height: float = 6.0 + posmod(i * 7 + side, 5)
			var p := Vector3(i * 9.0 - 31, height * .5, side * 32)
			_piece(p, Vector3(8.65, height, 8), METAL.lightened(.1 + .03 * (i % 3)))
			_piece(p + Vector3.UP * height * .39, Vector3(8.7, .64, 8.04), INK)
		var pier := Vector3(31 * side, 0, -11 * side)
		for j in [-1, 1]:
			_piece(pier + Vector3(0, 7, j * 1.14), Vector3(.74, 14, .74), CRATE)
		_piece(pier + Vector3(0, 13, 0), Vector3(3.2, 1.45, 3.6), BRASS)
		_piece(pier + Vector3(-side * 2, 14.5, 0), Vector3(15, .55, 1.1), BRASS)
		_piece(pier + Vector3(-side * 8, 11.6, 0), Vector3(.08, 5.3, .08), INK)
		_piece(pier + Vector3(-side * 8, 9.0, 0), Vector3(.5, .48, .5), RED)

func _shell() -> void:
	var width := Structure.WIDTH
	var depth := Structure.DEPTH
	var height := Structure.EDGE
	_piece(Vector3.DOWN * .11, Vector3(width, .22, depth), Color("6b787b"))
	for i in range(1, Doc.WIDTH):
		_piece(Vector3(i * Doc.CELL - width * .5, .002, 0), Vector3(.025,.004,depth), METAL)
	for i in range(1, Doc.HEIGHT):
		_piece(Vector3(0, .002, i * Doc.CELL - depth * .5), Vector3(width,.004,.025), METAL)
	for turn in 4:
		var yaw := turn * PI * .5
		var forward := Vector3.FORWARD.rotated(Vector3.UP, yaw)
		var right := forward.cross(Vector3.UP)
		var length := width if turn % 2 == 0 else depth
		var extent := depth if turn % 2 == 0 else width
		var base := forward * (.5 * extent + .5)
		_piece(base + Vector3.UP * height * .5, Vector3(length + 1, height, 1), METAL, yaw)
		_piece(base + Vector3.UP * 1.3, Vector3(length, 2.6, 1.04), CONCRETE, yaw)
		_piece(base + Vector3.UP * .34, Vector3(length, .68, 1.08), INK, yaw)
		_piece(base + Vector3.UP * 2.82, Vector3(length, .23, 1.08), CYAN, yaw)
		_piece(base + Vector3.UP * (height - .12), Vector3(length + 1, .24, 1.08), INK, yaw)
		for i in int(length / Doc.CELL):
			var p := base + right * ((i + .5) * Doc.CELL - length * .5)
			_piece(p + Vector3.UP * 2.35, Vector3(.11, 4.7, 1.16), METAL.darkened(.2), yaw)
			if i % 4 == 2:
				_piece(p - forward * .58 + Vector3.UP * 3.71, Vector3(1.22, .18, .24), ENAMEL, yaw)
			_piece(p - forward * 1.12 + Vector3.UP * .008, Vector3(1.28, .012, .085), BRASS, yaw)

func _wall(at: Vector3, size: Vector3) -> void:
	_piece(at + Vector3.UP * size.y * .5, size, CONCRETE)
	_piece(at + Vector3.UP * .28, Vector3(2.04, .56, 2.04), INK)
	_piece(at + Vector3.UP * 2.81, Vector3(2.02, .34, 2.02), CYAN)
	_piece(at + Vector3.UP * 3.67, Vector3(2.02, .26, 2.02), METAL)
	_piece(at + Vector3.UP * 3.81, Vector3(1.7, .025, 1.7), INK)
	for x in [-1, 1]:
		for z in [-1, 1]:
			_piece(at + Vector3(.96*x, 1.9, .96*z), Vector3(.12, 3.36, .12), METAL)

func _box(at: Vector3, size: Vector3, low: bool) -> void:
	var h := size.y
	var accent := CYAN if low else CRATE
	_piece(at + Vector3.UP * h * .5, size - Vector3(.06, .06, .06), accent)
	for level in [.095, h - .095]:
		_piece(at + Vector3.UP * level, Vector3(size.x, .19, size.z), METAL if low else INK)
	for x in [-1, 1]:
		for z in [-1, 1]:
			_piece(at + Vector3(.83*x, h*.5, .83*z), Vector3(.27,h,.27), INK)
		_piece(at + Vector3(.48*x, h*.5, 0), Vector3(.09, h + .01, 1.94), BRASS if low else ENAMEL)
		_piece(at + Vector3(0, h*.5, .93*x), Vector3(.38, .20, .04), INK)
		_piece(at + Vector3(0, h*.5, .96*x), Vector3(.20, .09, .04), BRASS)

func _target(at: Vector3) -> void:
	_piece(at + Vector3.UP * .12, Vector3(.84,.24,.84), INK)
	_piece(at + Vector3.UP * .65, Vector3(.36,1.2,.36), METAL)
	_piece(at + Vector3.UP * 1.5, Vector3(.79,1.16,.79), INK)
	_piece(at + Vector3.UP * 2.08, Vector3(.8,.04,.8), RED)
	for turn in 4:
		var yaw := turn * PI * .5
		var side := Vector3.FORWARD.rotated(Vector3.UP, yaw)
		for band in 4:
			var span := .72 - band * .18
			_piece(at + side * (.4 + .006 * band) + Vector3.UP * 1.5,
					Vector3(span,span,.012), ENAMEL if band % 2 == 0 else RED, yaw)

func _start(at: Vector3, red: bool) -> void:
	var team := RED if red else YELLOW
	_piece(at + Vector3.UP * .01, Vector3(1.88,.018,1.88), INK)
	for turn in 4:
		var yaw := turn * PI * .5
		var offset := Vector3.FORWARD.rotated(Vector3.UP, yaw) * .79
		_piece(at + Vector3.UP * .022 + offset, Vector3(1.22,.012,.12), team, yaw)
	var facing := atan2(at.x, at.z)
	for side in [-1, 1]:
		var part := Vector3(side * .18,.024,0).rotated(Vector3.UP, facing)
		_piece(at + part, Vector3(.59,.015,.15), team, facing - side * .72)

func build(doc: Doc) -> void:
	field.build(doc)
	_shell()
	for y in Doc.HEIGHT:
		for x in Doc.WIDTH:
			var cell := Vector2i(x, y)
			var kind := doc.tile(cell)
			var at := Doc.center(cell)
			match kind:
				Doc.WALL: _wall(at, Structure.size_of(kind))
				Doc.CRATE, Doc.COVER: _box(at, Structure.size_of(kind), kind == Doc.COVER)
				Doc.TARGET: _target(at)
				Doc.RED, Doc.YELLOW: _start(at, kind == Doc.RED)
	_batch(blocks)
	guide.multimesh = null

func overview(aspect: float, turn := 0) -> void:
	horizon.hide()
	guide.show()
	view.make_current()
	view.position = Vector3(0, 69, 54).rotated(Vector3.UP, (.15 + turn) * PI * .5)
	view.look_at(Vector3.UP * 1.3)
	var radius := 0.0
	for x in [-1, 1]:
		for y in [0.0, Structure.EDGE]:
			for z in [-1, 1]:
				var edge := Vector3((Structure.WIDTH + 2.0) * x * .5, y, (Structure.DEPTH + 2.0) * z * .5)
				var local := view.to_local(edge)
				radius = maxf(radius, maxf(absf(local.x) / maxf(.2, aspect), absf(local.y)))
	view.size = radius * 2.07

func route(points: Array[Vector2i]) -> void:
	for i in range(1, points.size()):
		var p := Doc.center(points[i - 1])
		var q := Doc.center(points[i])
		var size := (q - p).abs() + Vector3(.23, .02, .23)
		_piece((p + q)*.5 + Vector3.UP * .06, size, LINE)
	_batch(guide, true)
