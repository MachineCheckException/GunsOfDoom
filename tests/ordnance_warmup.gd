extends SceneTree
## No real room or peers. Check the private draw, its lifetime and that actual
## smoke retains its graphics, radius and field state on every quality preset.
const View = preload("res://logic/ordnance_view.gd")
const Gear = View.Gear
var errors := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		errors += 1
		printerr("FAIL ordnance warmup ", why)

func _run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	var view := View.new()
	root.add_child(view)
	var headless := DisplayServer.get_name() == "headless"
	view.bind(null, camera, null)
	if headless:
		_check(not View._smoke_primed and not view._cloud, "server allocated a render target")
		# Exercise the same stage even when this test has no display.
		view._warm_smoke()
	var stage := view.get_node_or_null(^"SmokeWarmup") as SubViewport
	_check(stage != null and View._smoke_primed, "no private draw")
	if stage:
		_check(stage.world_3d != root.world_3d and stage.get_camera_3d() != camera
				and stage.get_camera_3d() != null and root.get_camera_3d() == camera, "shared world or camera")
		_check(stage.size == Vector2i(4, 4) and stage.render_target_update_mode == SubViewport.UPDATE_ONCE
				and stage.get_child_count() == 3, "stage size or lifetime")
		_check(stage.get_child(1).mesh == view._cloud and stage.get_child(2).mesh == view._fringe,
				"did not draw the actual materials")
	_check(view.count() == 0 and not view.active() and view.trails.bursts.is_empty(), "simulated an event")
	var original := view._cloud
	var fringe := view._fringe
	var start := Time.get_ticks_usec()
	RenderingServer.force_draw(false)
	var prime_us := Time.get_ticks_usec() - start
	await process_frame
	await process_frame
	_check(not is_instance_valid(stage) and not view.has_node(^"SmokeWarmup"), "stage survived drawing")
	var second := View.new()
	root.add_child(second)
	second.bind(null, camera, null)
	_check(not second.has_node(^"SmokeWarmup") and not second._cloud, "duplicate warmup")
	second.free()
	var costs := []
	for tier in 3:
		view.quality = tier
		view.sync([{"op": Gear.FIELD, "id": tier + 1, "kind": Gear.SMOKE,
			"pos": Vector3(0,0,-10), "ticks": Gear.SMOKE_TICKS}])
		_check(view.count() == 1 and view._cloud == original and view._fringe == fringe, "lost cached meshes")
		_check(is_equal_approx(view._cloud.radius, Gear.SMOKE_RADIUS) and view.obscured(Vector3.ZERO, Vector3(0,0,-20))
				and not view.obscured(Vector3(3.51,0,0), Vector3(3.51,0,-20)), "changed gameplay")
		start = Time.get_ticks_usec()
		RenderingServer.force_draw(false)
		costs.append(Time.get_ticks_usec() - start)
		view.clear()
		await process_frame
	_check(not view.active() and view.count() == 0 and root.get_camera_3d() == camera, "effects after clear")
	view.free()
	camera.free()
	if not headless:
		print("Smoke warmup GPU submission (us) first=", prime_us, " fields=", costs)
	print("FAIL " if errors else "PASS ", "smoke warmup, isolated camera, reuse, 3 quality levels")
	quit(int(errors != 0))
