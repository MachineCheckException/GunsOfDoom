extends SceneTree
## Resource checks work headlessly. A rendering driver additionally verifies
## the actual weapon, gloves, sights, remote rig and its reduced mesh.
const Models = preload("res://logic/extra_models.gd")
const Distant = preload("res://logic/operator_lod.gd")
const View = preload("res://logic/view_weapon.gd")
const Suit = preload("res://art/units/tide.glb")
const SecondSuit = preload("res://art/units/ember.glb")
const OperatorPaint = preload("res://shaders/operator.gdshader")
const HANDGUNS := [7, 8]
const NO_SIGHTS := [7, 13]
var camera := Camera3D.new()
var failed := false
var captures := ""
var id := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("EXTRA MODELS FAIL ", id, " ", label)
		failed = true

func _skin(node: Node3D, shader: Shader, gloves := false) -> void:
	var material := ShaderMaterial.new()
	material.shader = shader
	if gloves:
		material.set_shader_parameter("gloves", true)
	for part: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		part.material_override = material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _assets(gun: Node3D, index: int) -> void:
	var icon: Texture2D = Models.ICONS[index]
	_check(icon.get_width() > 84 and icon.get_height() > 60 and icon.get_width() <= 512 and icon.get_height() <= 256, "icon dimensions")
	var parts := gun.find_children("*", "MeshInstance3D", true, false)
	_check(gun.find_child("*Frame", true, false) != null, "frame")
	if id != 7:
		_check(gun.find_child("*Magazine", true, false) != null, "magazine")
		_check(gun.find_child("*Bolt", true, false) != null, "action")
	if id == 13:
		for side in ["Left", "Right"]:
			for label in ["Frame", "Magazine", "Bolt"]:
				_check(gun.find_child("Twin" + side + label, true, false) != null, "independent TWIN parts")
		for suit: PackedScene in [Suit, SecondSuit]:
			var source: Node3D = suit.instantiate()
			var original: Mesh = source.find_child("*_Aim", true, false).mesh
			var paired := Models.twin_arms(original)
			_check(Models.twin_arms(original) == paired, "per-suit cache")
			_check(paired.get_aabb().size.x > 0.60, "two full arms")
			source.free()
	var triangles := 0
	var distance := 1.0
	for part: MeshInstance3D in parts:
		_check(part.mesh.get_surface_count() == 1, "one surface per moving assembly")
		var data := part.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var paint: PackedColorArray = data[Mesh.ARRAY_COLOR]
		_check(paint.size() == points.size() and paint.size() > 16, "vertex paint")
		triangles += part.mesh.get_faces().size() / 3
		for point in points:
			_check(point.is_finite() and point.length() < 1.25, "model units")
			distance = minf(distance, point.distance_to(Models.MUZZLES[index]))
	_check(distance < 0.050, "muzzle at model tip")
	_check(triangles > 300 and triangles < 20000, "triangle budget")
	print("MODEL ", id, " surfaces=", parts.size(), " triangles=", triangles)

func _capture(label: String) -> void:
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var picture := root.get_texture().get_image()
	var w := picture.get_width()
	var h := picture.get_height()
	var bg := picture.get_pixel(0, 0)
	var points := 0
	for y in range(0, h, 3):
		for x in range(0, w, 3):
			if picture.get_pixel(x, y) != bg:
				points += 1
	_check(points > w * h / 1800, "visible " + label)
	if label != "remote":
		_check(picture.get_pixel(w / 2, h / 2) == bg, "unobstructed centre " + label)
	if not captures.is_empty():
		_check(picture.save_png(captures.path_join("%02d-%s.png" % [id, label])) == OK, "saved capture")

func _view(gun: Node3D, index: int) -> void:
	var rig := Node3D.new()
	root.add_child(rig)
	rig.add_child(gun)
	var gloves: Node3D = View.GRIP.instantiate()
	rig.add_child(gloves)
	_skin(gloves, View.PAINT, true)
	_skin(gun, View.PAINT)
	var support := gloves.find_child("SupportHand", true, false) as Node3D
	if id == 13:
		var trigger := gloves.find_child("TriggerHand", true, false) as MeshInstance3D
		trigger.position.x = Models.TWIN_SPREAD
		support.transform = Transform3D(Basis.FLIP_X, Vector3.LEFT * Models.TWIN_SPREAD)
		(support as MeshInstance3D).mesh = trigger.mesh
	elif id in NO_SIGHTS:
		support.hide()
	elif id in HANDGUNS:
		support.transform = View._pivot(View.HAND_STOP, View.PISTOL_GRIP, View.PISTOL_WRIST)
	rig.position = Vector3(0.211, -0.197, -0.444) + Models.HIP_OFFSETS[index]
	rig.rotation = Vector3(0.055, 0.070, -0.047) + Models.HIP_ANGLES[index]
	camera.transform = Transform3D.IDENTITY
	camera.fov = 65.0
	await _capture("hip")
	if id not in NO_SIGHTS:
		rig.position = Models.SIGHT_RESTS[index]
		rig.rotation = Vector3(Models.SIGHT_PITCH[index], 0, 0)
		camera.fov = 49.0
		var pin := camera.unproject_position(rig.transform * Models.PINS[index])
		var centre := root.get_visible_rect().size * 0.5
		_check(absf(pin.x - centre.x) < 0.25 and pin.y > centre.y and pin.y < centre.y * 1.1, "sight line")
		await _capture("aim")
	rig.remove_child(gun)
	rig.free()

func _remote(gun: Node3D) -> void:
	var unit: Node3D = Suit.instantiate()
	root.add_child(unit)
	var rack := unit.find_child("*_Rack", true, false) as Node3D
	var arm := unit.find_child("*_Aim", true, false) as MeshInstance3D
	if id in HANDGUNS:
		rack.position += Distant.PISTOL_OFFSET
		arm.mesh = Distant.pistol_arms(arm.mesh)
	elif id == 13:
		rack.position += Models.TWIN_RACK
		arm.mesh = Models.twin_arms(arm.mesh)
		_check(is_zero_approx(rack.position.x), "centred twin rack")
		_check(absf(arm.mesh.get_aabb().get_center().x) < 0.001, "mirrored arms")
	rack.add_child(gun)
	_skin(unit, OperatorPaint)
	var surfaces := gun.find_children("*", "MeshInstance3D", true, false)
	surfaces.append(arm)
	_check(Distant._merge(rack, surfaces, id) != null, "compact remote mesh")
	camera.fov = 46.0
	camera.position = Vector3(1.13, 1.59, -1.32)
	camera.look_at(Vector3(0.10, 1.27, -0.34))
	await _capture("remote")
	unit.free()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = args[args.find("--photos") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
	var gpu := DisplayServer.get_name() != "headless"
	_check(gpu or captures.is_empty(), "captures require a rendering driver")
	root.add_child(camera)
	camera.near = 0.015
	for row in [Models.ICONS, Models.MUZZLES, Models.SIGHT_RESTS, Models.SIGHT_PITCH, Models.MAG_GRIPS,
			Models.BOLT_GRIPS, Models.BOLT_TRAVEL, Models.PINS, Models.HIP_OFFSETS, Models.HIP_ANGLES]:
		_check(row.size() == Models.GUNS.size(), "table lengths")
	for i in Models.GUNS.size():
		id = Models.FIRST + i
		var gun: Node3D = Models.GUNS[i].instantiate()
		_assets(gun, i)
		if gpu:
			await _view(gun, i)
			await _remote(gun)
		else:
			gun.free()
	if not failed:
		print("PASS EXTRA MODELS count=", Models.GUNS.size(), " gpu=", gpu)
	quit(1 if failed else 0)
