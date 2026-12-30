extends SceneTree
## Decouple the presentation lifetime from the dead player's network lifetime.
const Rival = preload("res://logic/rival.gd")
const Options = Rival.Options
const DT := 1.0 / 70.0
var checks := 0
var failed := false
var captures := ""

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL bodies: ", label)
		failed = true

func _photo(label: String) -> void:
	if captures.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(captures.path_join(label + ".png")) == OK, "photo")

func _stage() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = args[args.find("--photos") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(1.0, 1.32, 3.2)
	camera.look_at(Vector3(0, 0.81, 0))
	camera.fov = 42.0
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(18, 0.1, 18)
	shape.shape = box
	ground.position.y = -0.05
	ground.add_child(shape)
	root.add_child(ground)
	var surface := MeshInstance3D.new()
	surface.mesh = BoxMesh.new()
	surface.scale = box.size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("ac9f87")
	surface.material_override = material
	ground.add_child(surface)

func _state() -> Dictionary:
	return {"slot": 1, "team": 0, "life": 4, "tick": 310, "hp": 100, "weapon": 1,
			"position": Vector3.ZERO, "velocity": Vector3.ZERO, "yaw": 0.06, "pitch": 0.15,
			"grounded": true, "crouched": false}

func _no_obstacle(actor: Rival) -> void:
	_check(actor.find_children("*", "CollisionObject3D", true, false).is_empty(), "visual bones only")
	var space := actor.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0, 0.16, 2), Vector3(0, 0.16, -2))
	_check(space.intersect_ray(ray).is_empty(), "bullets cross the body")
	var capsule := PhysicsShapeQueryParameters3D.new()
	capsule.shape = CapsuleShape3D.new()
	capsule.transform = Transform3D(Basis.IDENTITY, Vector3.UP * 1.05)
	_check(space.intersect_shape(capsule).is_empty(), "spawn and movement unblocked")

func _gone(actor: Rival) -> void:
	_check(not actor.is_processing() and not actor.alive, "no animation cost")
	_check(not actor._unit.visible and not actor._shadow.visible, "body and contact gone")
	_check(not actor._flash.visible and not actor._marker.visible and (not actor._light or not actor._light.visible),
			"no floating badge, flash or muzzle light")

func _exercise(quality: Options.Quality) -> void:
	var actor := Rival.new()
	actor.quality = quality
	# Drive exact timesteps below, including while taking GPU preview frames.
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(actor)
	var state := _state()
	actor.sync(state, 0)
	actor._process(DT)
	if quality == Options.Quality.MEDIUM:
		await _photo("standing")
	actor.fire()
	actor._process(DT)
	_check(actor.alive and actor._flash.visible and actor._marker.visible, "live effects")
	state.tick += 2
	state.hp = 0
	actor.sync(state, 0)
	_check(not actor._marker.visible, "badge removed at death")
	if quality != Options.Quality.LOW:
		for i in 17:
			actor._process(DT)
		_check(actor.is_processing() and actor._unit.visible and actor._hips.rotation.x > 0.1, "fall starts")
		if quality == Options.Quality.MEDIUM:
			await _photo("falling")
		for i in 24:
			state.tick += 2
			actor.sync(state, 0)
			actor._process(DT)
		_check(actor._fall == 1 and actor._hips.position.y < 0.3 and actor._unit.visible, "body settles")
		if quality == Options.Quality.MEDIUM:
			await _photo("rest")
		_no_obstacle(actor)
		for i in 68:
			actor._process(DT)
	_gone(actor)
	if quality == Options.Quality.LOW:
		await _photo("low")
	_no_obstacle(actor)
	actor.show() # Spectator releases its previous target.
	actor.quality = Options.Quality.HIGH
	state.tick += 80
	state.position = Vector3(0, 1, -32)
	actor.sync(state, 0)
	actor._process(DT)
	_gone(actor)
	_check(actor.life == state.life, "stale dead snapshots do not restart a fall")
	state.hp = 100
	state.life += 1
	state.tick += 2
	state.position = Vector3.ZERO
	actor.sync(state, 0)
	_check(actor.alive and actor.visible and actor._unit.visible and actor.is_processing(), "new life visible")
	_check(actor._fall == 0 and actor._marker.visible and not actor._flash.visible, "new life clean")
	state.hp = 0
	state.tick += 2
	actor.sync(state, 0)
	actor._process(0.1)
	actor.quality = Options.Quality.LOW
	_gone(actor)
	actor.clear()
	actor.quality = Options.Quality.MEDIUM
	actor.sync(state, 0)
	_gone(actor)
	state.hp = 100
	state.tick += 2
	state.life += 1
	actor.sync(state, 0)
	state.hp = 0
	state.tick += 2
	actor.sync(state, 0)
	actor._process(2.0)
	_gone(actor)
	actor.free()

func _run() -> void:
	_stage()
	await physics_frame
	for quality in [Options.Quality.LOW, Options.Quality.MEDIUM, Options.Quality.HIGH]:
		await _exercise(quality)
	if not failed:
		print("PASS bodies: ", checks, " checks, quality tiers, cleanup, respawn, rays, spawn clearance")
	quit(1 if failed else 0)
