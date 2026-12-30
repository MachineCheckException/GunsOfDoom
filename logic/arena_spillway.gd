extends "res://logic/station.gd"
## A second relay in The Spillway. The campaign's tile builder supplies
## identical walls, floors and ceilings for the server and the local runner.
## Nothing here instantiates the single-player actor tree or its inventory.
const MapPlan = preload("res://logic/arena_plan.gd")
const TITLE := "The Spillway"
const FOLDER := "spillway"
const BOUNDS := Rect2(-880, -360, 1760, 800)
const SITES := {}
const FUSE := Vector3(-9.5, 0, -9.5)
const SWITCHES := [Vector3(3, 0, -7.25), Vector3(3, 0, 7.25)]
const PAD := Vector3(20, 0, 3.5)
const START := [Vector3(-20, 0, -1), Vector3(-20, 0, 1)]
const CHECKPOINT := [Vector3(5.5, 0, -2.35), Vector3(5.5, 0, 2.35)]
const POSTS := [Vector3(-8.5, 0, -4.5), Vector3(2, 0, 4), Vector3(12, 0, 2), Vector3(16.5, 0, -3)]
const LOOK := [Vector3(-12, 0, -1), Vector3(-2, 0, 3), Vector3(9, 0, -2), Vector3(14, 0, 1)]
const SPAWNS := [
	Vector4(-800, 40, 0, 0), Vector4(-800, -40, 0, 0),
	Vector4(800, -95, 0, PI), Vector4(800, -185, 0, PI),
]
const EXITS := [
	[Vector2(-640, 0)], [Vector2(-640, 0)],
	[Vector2(702, -138)], [Vector2(702, -138)],
]
const LANES := [
	[Vector2(-480, 0), Vector2(-480, -123), Vector2(-220, -123), Vector2(30, -123),
		Vector2(56, -30), Vector2(56, 90), Vector2(448, 90), Vector2(448, -80), Vector2(660, -80)],
	[Vector2(-480, 0), Vector2(-480, 178), Vector2(-340, 178), Vector2(-340, -123),
		Vector2(30, -123), Vector2(264, -123), Vector2(264, 90), Vector2(448, 90),
		Vector2(448, -80), Vector2(660, -80)],
]
const OBJECTIVES := {
	"center": Vector3(1.4, 0, 0),
	"route": [
		Vector3(-20, 0, 0), Vector3(-12, 0, 0), Vector3(-12, 0, -4.5),
		Vector3(-9.5, 0, -4.5), FUSE, Vector3(-8.5, 0, -4.5), Vector3(-8.5, 0, 3), Vector3(1.4, 0, 3),
		Vector3(1.4, 0, 0), Vector3(1.4, 0, -2.25), Vector3(11.2, 0, -2.25),
		Vector3(11.2, 0, 2), Vector3(16.5, 0, 2), PAD,
	],
	"to_a": [Vector3(1.4, 0, 0), Vector3(1.4, 0, -4), SWITCHES[0]],
	"to_b": [Vector3(1.4, 0, 0), Vector3(1.4, 0, 4), SWITCHES[1]],
}

var draw := false
var _cell: Node3D
var _socket: StandardMaterial3D
var _power: StandardMaterial3D
var _exit: StandardMaterial3D
var _clock := 0.0
var _stage := -1

static func zone(point: Vector3) -> String:
	if point.x < -13:
		return "Впуск"
	if point.x < -2:
		return "Затвор" if point.z > -7 else "Предохранитель"
	if point.x < 8:
		return "Релейная"
	return "Выход" if point.x > 18 else "Водосброс"

func _area(x: int, z: int, width: int, depth: int, floor_key: String, edge: String,
		roof := "roof", value := 180, height := 4.0) -> void:
	var brush := Zone.new()
	brush.position = Vector3(x, 0, z)
	brush.footprint = Vector2i(width, depth)
	brush.deck = floor_key
	brush.side = edge
	brush.ceiling = roof
	brush.clearance = height
	brush.brightness = value
	$Plan.add_child(brush)

func _ready() -> void:
	var plan := Node3D.new()
	plan.name = "Plan"
	add_child(plan)
	# The intake, sluice and fuse alcove.
	_area(-22, -4, 7, 8, "steel", "nine", "roof", 175)
	_area(-20, -1, 5, 2, "grate", "teal", "lamps", 205)
	_area(-15, -2, 2, 4, "stripe", "rib", "lamps", 190, 3.0)
	_area(-13, -7, 9, 13, "stone", "pipe", "sky", 210, 6.0)
	_area(-13, -6, 9, 2, "water", "pipe", "sky", 211, 6.0)
	_area(-10, -7, 1, 10, "grate", "rib", "sky", 214, 6.0)
	_area(-11, -2, 2, 4, "solid", "box")
	_area(-7, -3, 1, 2, "solid", "teal")
	_area(-12, -11, 5, 4, "steel", "teal", "roof", 172)
	_area(-11, -11, 3, 2, "stripe", "vent", "lamps", 194)
	# Each side of the control hall has an independent breaker.
	_area(-4, 1, 2, 4, "stripe", "rib", "lamps", 182, 3.0)
	_area(-2, -9, 10, 18, "steel", "rib", "roof", 168, 5.0)
	_area(2, -9, 2, 18, "grate", "core", "lamps", 184, 5.0)
	_area(2, -9, 2, 1, "solid", "core")
	_area(2, 8, 2, 1, "solid", "core")
	_area(4, -1, 2, 2, "solid", "box")
	_area(-2, -9, 1, 6, "solid", "pipe")
	_area(7, 3, 1, 6, "solid", "pipe")
	# The spillway turns south to a sheltered extraction pad.
	_area(8, -4, 2, 4, "stripe", "rib", "lamps", 178, 3.0)
	_area(10, -8, 8, 14, "stone", "teal", "sky", 205, 6.0)
	_area(10, 0, 8, 2, "water", "pipe", "sky", 194, 6.0)
	_area(11, -4, 1, 8, "grate", "teal", "sky", 194, 6.0)
	_area(13, -5, 2, 4, "solid", "pipe")
	_area(18, 1, 4, 5, "stripe", "exit", "lamps", 205)
	super()
	_body.collision_layer = get_parent().collision_layer
	_body.collision_mask = 0
	set_process(draw)
	if draw:
		_props()
		present(0)

func _quad(key: String, vertices: Array, normal: Vector3, light: Color) -> void:
	if draw:
		super._quad(key, vertices, normal, light)
	else:
		# Dedicated rooms need the same vertices, with no textures or meshes.
		for index in ORDER:
			_shape.append(vertices[index])

func overview() -> Texture2D:
	var map := Image.create_empty(int(MapPlan.SIZE.x), int(MapPlan.SIZE.y), false, Image.FORMAT_RGBA8)
	map.fill(Color("132027"))
	for cell: Vector2i in rooms:
		var tile: Zone = rooms[cell]
		var area := MapPlan.rect(BOUNDS, Rect2(cell.x * 40, (-cell.y - 1) * 40, 40, 40))
		var ink := Color("637b7c")
		if tile.deck == "water":
			ink = Color("356581")
		elif tile.deck == "stripe":
			ink = Color("95876c")
		map.fill_rect(area, ink)
	return ImageTexture.create_from_image(map)

func _paint(rgb: String) -> StandardMaterial3D:
	var value := StandardMaterial3D.new()
	value.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	value.albedo_color = Color(rgb)
	return value

func _box(parent: Node3D, at: Vector3, size: Vector3, paint: Material) -> void:
	var node := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = size
	cube.material = paint
	node.mesh = cube
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)

func _frame(center: Vector3, half: Vector2, paint: Material) -> void:
	for sign_x in [-1, 1]:
		_box(self, center + Vector3(half.x * sign_x, .013, 0), Vector3(.075, .018, 2 * half.y), paint)
		_box(self, center + Vector3(0, .013, half.y * sign_x), Vector3(2 * half.x, .018, .075), paint)

func _props() -> void:
	_cell = Node3D.new()
	_cell.position = FUSE + Vector3.UP
	add_child(_cell)
	_socket = _paint("63ffe9")
	var dark := _paint("243949")
	var brass := _paint("ffbb56")
	_box(_cell, Vector3.ZERO, Vector3(.22, .43, .22), _socket)
	for i in [-1, 1]:
		_box(_cell, Vector3.UP * .23 * i, Vector3(.32, .09, .32), dark)
		_box(_cell, Vector3.UP * .3 * i, Vector3(.19, .05, .19), brass)
		_box(_cell, Vector3.RIGHT * .13 * i, Vector3(.048, .43, .095), dark)
	_frame(FUSE, Vector2(.64, .64), _socket)
	_power = _paint("ffb649")
	_exit = _paint("584e48")
	for i in 2:
		var at: Vector3 = SWITCHES[i]
		var face := at + Vector3(0, 1.18, -.73 if i == 0 else .73)
		_box(self, face, Vector3(1.45, .35, .038), dark)
		for j in i + 1:
			_box(self, face + Vector3(j * .31 - i * .155, 0, 0), Vector3(.16, .21, .075), _power)
		_frame(at, Vector2(1.1, .6), _power)
	_frame(PAD, Vector2(1.53, 1.53), _exit)
	for i in 3:
		_box(self, PAD + Vector3(0, .016, i * .26 - .26), Vector3(1.1, .015, .105), _exit)

func present(stage: int) -> void:
	if not draw or _stage == stage:
		return
	_stage = stage
	_cell.visible = stage == 0
	_socket.albedo_color = Color("63ffe9") if stage == 0 else Color("374751")
	paints["core"].set_shader_parameter("online", stage == 2)
	_power.albedo_color = Color("7cffbc") if stage == 2 else Color("ffb649" if stage == 1 else "947057")
	_exit.albedo_color = Color("91ff7e") if stage == 2 else Color("584e48")

func _process(delta: float) -> void:
	_clock += delta
	animate(_clock, delta)
	if _cell.visible:
		_cell.rotation.y = _clock * 1.65
		_cell.position.y = .95 + sin(_clock * 2.7) * .085
