extends SceneTree
## Exercise resolved server marks, dropped items, stolen flags and occlusion
## without connecting to a host. A GPU run also renders the actual assets.
const Models = preload("res://logic/objective_models.gd")
const Rules = Models.Rules
const Layout = Models.Layout
const Gear = preload("res://logic/ordnance.gd")
const Packet = preload("res://logic/objective_wire.gd")
const RED := Vector3(0, 0, 1.65)
const GOLD := Vector3(0, 0, -1.65)

class Fog:
	var center := Vector3.INF
	func obscured(a: Vector3, b: Vector3) -> bool:
		return center.is_finite() and Gear.crosses_smoke(a, b, center)

var models := Models.new()
var camera := Camera3D.new()
var spectator := Camera3D.new()
var smoke := Fog.new()
var screen := StaticBody3D.new()
var run := {}
var gpu := false
var captures := ""
var checks := 0
var failures := 0
var pictures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL objective models ", why)

func _setup() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = args[args.find("--photos") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
	gpu = DisplayServer.get_name() != "headless"
	_check(gpu or captures.is_empty(), "captures require a rendering driver")
	root.add_child(models)
	root.add_child(camera)
	root.add_child(spectator)
	camera.current = true
	camera.near = 0.02
	camera.fov = 34.0
	camera.position = Vector3(5, 2.45, 0)
	camera.look_at(Vector3(0, 1.1, 0))
	spectator.position = Vector3(-5, 1.67, 0)
	spectator.look_at(Vector3(0, 1.1, 0))
	run = {"online": true, "friends": true, "local_team": 0, "ticks": 0,
			"arena": {"room_state": {}}, "runner": {"camera": camera},
			"spectator": {"camera": spectator, "active": false}, "equipment": smoke}
	var wall := CollisionShape3D.new()
	wall.shape = BoxShape3D.new()
	wall.shape.size = Vector3(0.35, 3.8, 1.4)
	screen.add_child(wall)
	screen.collision_layer = Layout.mask(Rules.arena(Rules.preset(Rules.FLAGS)))
	screen.position = Vector3(2, 1.7, 9.0)
	root.add_child(screen)
	if not gpu:
		return
	root.content_scale_size = Vector2i.ZERO
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("23323d")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("d4e4ef")
	environment.ambient_light_energy = 0.62
	world.environment = environment
	root.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58, 53, -15)
	sun.light_energy = 1.07
	root.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	floor_mesh.mesh.size = Vector2(30, 30)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color("51616b")
	floor_mesh.material_override = paint
	root.add_child(floor_mesh)

func _show(scenario: int, stage: int, marks: Array, carrier := -1, swapped := false) -> void:
	var state := {"phase": Rules.LIVE, "rules": Rules.preset(scenario), "red": 2 if swapped else 0,
			"yellow": 1 if swapped else 0, "objective": {"stage": stage, "marks": marks, "carrier": carrier}}
	state.merge(Packet.unpack(Packet.pack(state)), true)
	run.arena.room_state = state
	models.sync(run)

func _assets(scene: PackedScene, count: int, height: float, budget: int) -> void:
	var rig := scene.instantiate() as Node3D
	var parts := rig.find_children("*", "MeshInstance3D", true, false)
	_check(parts.size() == count, "draw count")
	_check(rig.find_children("*", "CollisionObject3D", true, false).is_empty(), "client collision")
	var bounds := AABB()
	var triangles := 0
	for part: MeshInstance3D in parts:
		_check(part.mesh.get_surface_count() == 1, "unbatched mesh")
		_check(bool(part.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR), "missing vertex paint")
		triangles += part.mesh.get_faces().size() / 3
		bounds = bounds.merge(part.transform * part.get_aabb())
	_check(bounds.position.y >= -0.003 and absf(bounds.end.y - height) < 0.02, "metre scale or ground")
	_check(triangles > 80 and triangles <= budget, "triangle budget")
	rig.free()

func _shoot(label: String) -> void:
	if not gpu:
		return
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var picture := root.get_texture().get_image()
	var colors := {}
	for y in range(0, picture.get_height(), 7):
		for x in range(0, picture.get_width(), 7):
			colors[picture.get_pixel(x, y).to_rgba32()] = true
	_check(colors.size() > 25, "missing geometry " + label)
	if not captures.is_empty():
		_check(picture.save_png(captures.path_join(label + ".png")) == OK, "capture " + label)
	pictures += 1

func _flag_test() -> void:
	for scene: PackedScene in Models.FLAGS:
		_assets(scene, 3, 2.34, 2400)
	_show(Rules.FLAGS, 0, [RED, GOLD, RED, GOLD])
	var identity := models._flags[0].get_instance_id()
	for i in 2:
		_check(models._docks[i].is_visible_in_tree() and models._poles[i].is_visible_in_tree()
				and models._flags[i].is_visible_in_tree(), "home flag")
		_check(not models._paint.no_depth_test and models._flags[i].cast_shadow == 0, "depth test or shadow")
	await _shoot("flags")
	for i in 2:
		var stolen := [RED, GOLD, RED, GOLD]
		stolen[i] = Vector3(12, 0, 10)
		_show(Rules.FLAGS, 1 << i, stolen)
		_check(models._docks[i].visible and not models._poles[i].visible and not models._flags[i].visible,
				"revealed stolen flag")
		_check(models._poles[i].global_position == stolen[i + 2], "tracked a carrier")
		_check(models._poles[1 - i].visible, "lost other team")
	var dropped := Vector3(1.0, 0.0, 0.4)
	_show(Rules.FLAGS, 4 | 2, [dropped, Vector3.ZERO, RED, GOLD])
	_check(models._docks[0].global_position == RED and models._poles[0].global_position.is_equal_approx(
			dropped - Vector3.UP * 0.17) and models._flags[0].visible, "dropped pole")
	_check(models._docks[1].visible and not models._flags[1].visible, "empty socket")
	await _shoot("drop")
	_show(Rules.FLAGS, 0, [RED, GOLD, RED, GOLD])
	screen.position.z = 1.0
	await physics_frame
	await physics_frame
	models.sync(run)
	_check(not models._docks[0].visible and not models._flags[0].visible and models._flags[1].visible, "wall")
	run.spectator.active = true
	models.sync(run)
	_check(models._docks[0].visible and models._flags[0].visible, "spectator eye")
	spectator.current = true
	await _shoot("flags_back")
	run.spectator.active = false
	camera.current = true
	screen.position.z = 9.0
	await physics_frame
	await physics_frame
	smoke.center = Vector3(2, 1, 0)
	models.sync(run)
	_check(not models._flags[0].visible and not models._docks[1].visible, "smoke")
	smoke.center = Vector3.INF
	for i in 70:
		models.sync(run)
	_check(identity == models._flags[0].get_instance_id() and models.get_child_count() == 2, "repeated allocation")
	_show(Rules.FLAGS, 0, [RED, GOLD])
	_check(not models.visible, "partial marks")
	run.arena.room_state.objective.marks = [RED, Vector3.INF, GOLD, RED]
	models.sync(run)
	_check(not models.visible, "nonfinite coordinate")
	_show(Rules.FLAGS, 0, [RED, GOLD, RED, GOLD])
	_check(models._flags[0].is_visible_in_tree(), "return")
	run.arena.room_state.phase = Rules.RESULTS
	models.sync(run)
	await process_frame
	_check(not models.visible and not models.get_child_count(), "results cleanup")

func _cargo_test() -> void:
	_assets(Models.CARGO, 4, 1.138, 5200)
	var arena := Rules.arena(Rules.preset(Rules.PAYLOAD))
	var path: Array[Vector3] = Layout.objectives(arena).route
	for phase in [1, 2]:
		if phase == 2:
			path.reverse()
		_show(Rules.PAYLOAD, phase, [path[0], path[1]])
		var cart := models._cargo
		var heading := (path[1] - path[0]).normalized()
		_check(cart.global_position == path[0] and heading.dot(-cart.basis.z) > 0.999, "cart start or reverse")
		_check(models._axles[0].position.distance_to(Vector3(0, 0.22, -0.457)) < 0.003, "wheel pivot")
		if phase == 1:
			camera.position = path[0] + Vector3(3.2, 1.84, -1.35)
			camera.look_at(path[0] + Vector3.UP * 0.63)
			camera.fov = 31.0
			models.sync(run)
			await _shoot("cargo")
			screen.collision_layer = Layout.mask(arena)
			screen.position = camera.position.lerp(path[0], 0.5)
			await physics_frame
			await physics_frame
			models.sync(run)
			_check(not cart.visible, "wall revealed the load")
			screen.position.z = 9.0
			await physics_frame
			await physics_frame
		var spin := models._axles[0].basis
		var first := path[0].move_toward(path[1], 0.36)
		_show(Rules.PAYLOAD, phase, [first])
		_check(absf(cart.global_position.distance_to(path[0]) - Models.DRIVE) < 0.0001, "stutter at low update rate")
		for i in 14:
			models.sync(run)
		_check(cart.global_position.distance_to(first) < 0.0001 and not models._axles[0].basis.is_equal_approx(spin),
				"wheel travel")
		spin = models._axles[0].basis
		for i in 35:
			models.sync(run)
		_check(models._axles[0].basis.is_equal_approx(spin), "moving wheels at rest")
		# One 5 Hz update straddles the bend. The cart must follow both
		# segments and pass the corner at tick seven, not cut through it.
		var before := path[1].move_toward(path[0], 0.18)
		var after := path[1].move_toward(path[2], 0.18)
		_show(Rules.PAYLOAD, phase, [before])
		_check(cart.global_position == before, "large correction")
		_show(Rules.PAYLOAD, phase, [after])
		for i in 6:
			models.sync(run)
		_check(cart.global_position.distance_to(path[1]) < 0.0001, "cut corner")
		for i in 7:
			models.sync(run)
		_check(cart.global_position.distance_to(after) < 0.0001, "corner speed")
		# Follow the same ascending and descending path in both directions.
		_show(Rules.PAYLOAD, phase, [first])
		var a := first
		for i in range(1, path.size()):
			while a != path[i]:
				a = a.move_toward(path[i], 0.36)
				_show(Rules.PAYLOAD, phase, [a])
				for t in 14:
					models.sync(run)
				_check(a.distance_to(cart.global_position) < 0.0001, "drift on cargo path")
		_check(models._cargo == cart, "cart reallocated")
		smoke.center = cart.global_position + Vector3.UP
		models.sync(run)
		_check(not cart.visible, "smoke revealed the load")
		smoke.center = Vector3.INF
	_show(Rules.PAYLOAD, 0, [path[0], path[1]])
	_check(not models.visible, "invalid leg")
	run.online = false
	models.sync(run)
	run.online = true
	await process_frame
	_check(not models.get_child_count(), "cleanup on disconnect")

func _capsule_test() -> void:
	_assets(Models.CAPSULE, 2, 0.439, 1800)
	camera.fov = 32.0
	for scenario in [Rules.CHARGE_ONE, Rules.CHARGE, Rules.CHARGE_FIVE]:
		var arena := Rules.arena(Rules.preset(scenario))
		var goals := Layout.objectives(arena)
		var a: Vector3 = goals.a
		var b: Vector3 = a if scenario == Rules.CHARGE_ONE else goals.b
		var dropped := Vector3.ZERO
		var marks := [a, b, dropped]
		screen.collision_layer = Layout.mask(arena)
		camera.position = Vector3(0.82, 0.75, 0.58)
		camera.look_at(Vector3.UP * 0.21)
		run.local_team = 0
		_show(scenario, 1, marks)
		var capsule := models._capsule
		_check(capsule.is_visible_in_tree() and capsule.global_position == dropped and
				models._lamps.albedo_color == Models.DROPPED, "dropped pickup")
		if scenario == Rules.CHARGE_ONE:
			await _shoot("pickup")
		for half in 2:
			for team in [-1, 0, 1]:
				run.local_team = team
				var swapped := half == 1
				_show(scenario, 1, [a, b], -1, swapped)
				_check(not capsule.is_visible_in_tree(), "no public third mark")
				_show(scenario, 1, marks, -1, swapped)
				_check(capsule.is_visible_in_tree() == (half == team), "revealed drop to wrong team")
				_show(scenario, 1, marks, 2, swapped)
				_check(not capsule.is_visible_in_tree(), "revealed carrier")
				_show(scenario, 2, marks, -1, swapped)
				_check(not capsule.is_visible_in_tree(), "revealed site before activation")
		for site: Vector3 in [a, b]:
			marks = [a, b, site]
			camera.position = site + Vector3(0.65, 0.53, 0.84)
			camera.look_at(site + Vector3.UP * 0.21)
			run.ticks = 0
			run.local_team = 1
			_show(scenario, 3, marks)
			_check(capsule.is_visible_in_tree() and capsule.global_position == site and
					models._lamps.albedo_color == Models.ACTIVE, "defence sees active site")
			if scenario == Rules.CHARGE and site == a:
				await _shoot("armed")
			run.ticks = 35
			models.sync(run)
			_check(models._lamps.albedo_color != Models.ACTIVE, "armed pulse")
			run.ticks = 70
			_show(scenario, 4, marks)
			_check(capsule.visible and models._lamps.albedo_color == Models.REMOVING, "defuse lamp")
			if scenario == Rules.CHARGE_FIVE and site == b:
				camera.position = site + Vector3(0, 1.18, 0.48)
				camera.look_at(site + Vector3.UP * 0.21)
				models.sync(run)
				await _shoot("defuse")
			camera.position = site + Vector3(3, 1.65, 0)
			camera.look_at(site + Vector3.UP * 0.21)
			screen.position = camera.position.lerp(site, 0.5)
			await physics_frame
			await physics_frame
			models.sync(run)
			_check(not capsule.visible, "wall revealed capsule")
			screen.position = camera.position
			await physics_frame
			await physics_frame
			models.sync(run)
			_check(not capsule.visible, "embedded camera revealed capsule")
			screen.position = Vector3(2, 1.7, 9.0)
			await physics_frame
			await physics_frame
			smoke.center = site + Vector3.UP * 0.25
			models.sync(run)
			_check(not capsule.visible, "smoke revealed capsule")
			smoke.center = Vector3.INF
			models.sync(run)
			_check(capsule.is_visible_in_tree() and models._capsule == capsule, "lost active capsule")
		_show(scenario, 5, marks)
		_check(not capsule.is_visible_in_tree(), "round result left active capsule")
		_show(scenario, 3, [a, b])
		_check(not capsule.is_visible_in_tree(), "partial active mark")
	run.friends = false
	models.sync(run)
	await process_frame
	_check(not models.get_child_count(), "cleanup on leaving friends")

func _arena_test() -> void:
	# Check the actual collision layers too. The full map uses the original
	# triangle mesh, while Terminal and Factory have their own physics scenes.
	run.friends = true
	screen.collision_layer = 0
	var layout := Layout.new()
	root.add_child(layout)
	var full := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	full.add_child(shape)
	root.add_child(full)
	for scenario in [Rules.CHARGE_ONE, Rules.CHARGE, Rules.CHARGE_FIVE]:
		var arena := Rules.arena(Rules.preset(scenario))
		layout.configure(arena, false)
		await physics_frame
		await physics_frame
		var goals := Layout.objectives(arena)
		var sites := [goals.a] if scenario == Rules.CHARGE_ONE else [goals.a, goals.b]
		for p: Vector3 in sites:
			for i in 8:
				var step := Vector2.from_angle(i * TAU / 8.0) * 0.8
				camera.position = p + Vector3(step.x, 1.59, step.y)
				_show(scenario, 3, [sites.front(), sites.back(), p])
				_check(models._capsule.is_visible_in_tree() and models._capsule.global_position == p,
						"hidden from a nearby player at site %s on map %d" % [p, arena])
	full.queue_free()
	layout.queue_free()
	await process_frame

func _run() -> void:
	_setup()
	await physics_frame
	await physics_frame
	await _flag_test()
	await _cargo_test()
	await _capsule_test()
	await _arena_test()
	models.clear()
	models.clear()
	if not failures:
		print("PASS OBJECTIVE MODELS checks=", checks, " gpu=", gpu, " pictures=", pictures)
	quit(1 if failures else 0)
