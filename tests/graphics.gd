extends SceneTree
## Real actors, active tracer rounds and a viewport, without a network peer.
const Run = preload("res://logic/dust_run.gd")
const Options = preload("res://logic/arena_options.gd")
const Wire = preload("res://logic/net_wire.gd")
const DT := 1.0 / Wire.HZ
var run: Run
var failed := false

func _initialize() -> void:
	_drive.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL graphics: ", why)
		failed = true

func _spawn(slot: int, distance: float) -> Dictionary:
	var position := run.runner.camera.to_global(Vector3(0, -0.9, -distance))
	var state := {"slot": slot, "team": Wire.side(slot), "bot": false, "life": 1, "tick": 100,
		"hp": 100, "weapon": 1, "crouched": false, "grounded": true, "position": position,
		"velocity": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0, "kills": 0}
	run._sync_remote(state)
	return state

func _operators() -> void:
	run.local_team = 0
	run.options.change(run, "quality", Options.Quality.LOW)
	_spawn(1, 5)
	_spawn(2, 13)
	var state := _spawn(3, 20)
	_spawn(Wire.TEAM_SIZE, 55)
	var ally := run.avatars[3]
	var mark := ally._marker
	var base := mark.scale
	var position := ally.position
	var near := run.avatars[1]
	for quality in [0, 1, 2, 0, 2]:
		_check(run.options.change(run, "quality", quality), "change preset")
		near.fire()
		for actor in run.avatars.values():
			actor._process(DT)
			_check(actor.quality == quality and actor.alive and actor.visible, "actor removed")
		_check(not near._compact and near._flash.visible and near._light.visible == (quality > 0),
			"muzzle flash retained with optional point light")
		_check(run.avatars[2]._compact == (quality == 0) and ally._compact == (quality != 2), "model thresholds")
		_check(ally._marker == mark and mark.visible and mark.scale.is_equal_approx(base)
			and not mark.no_depth_test and ally.position == position, "teammate marker and transform")
		var foe := run.avatars[Wire.TEAM_SIZE]
		_check(foe._compact and not foe._marker and foe._guns[0].visible, "distant enemy remains visible")
	state.tick = 106
	state.crouched = true
	run._sync_remote(state)
	run.options.change(run, "quality", Options.Quality.LOW)
	var standing := mark.position.y
	for tick in 16:
		ally._process(DT)
		_check(is_equal_approx(mark.position.y, standing - 0.63 * ally._duck), "marker lag during crouch")
	_check(ally.is_crouched(), "crouch completed")

func _effects() -> void:
	var camera := run.runner.camera
	var eye := camera.global_position
	var hit := run.trace(eye, eye + Vector3.DOWN * 5.0)
	_check(not hit.is_empty(), "spawn floor")
	if hit.is_empty():
		return
	var trails := run.trails
	var sparks := run.combat.sparks
	for tier in 3:
		trails.reset()
		sparks.reset()
		trails.launch(eye, eye, PackedVector3Array([hit.position]), 1, true)
		var shot := trails.rounds[0]
		run.options.change(run, "quality", tier)
		_check(is_equal_approx(root.scaling_3d_scale, [0.6, 0.8, 1.0][tier]), "render resolution")
		_check(root.msaa_3d == (Viewport.MSAA_2X if tier == 2 else Viewport.MSAA_DISABLED), "3D antialiasing")
		_check(trails.rounds.size() == 1 and trails.rounds[0] == shot and shot.stop.distance_to(hit.position) < 0.001,
			"active shot survived quality switch")
		trails.tick(shot.travel, camera)
		sparks.tick(DT)
		_check(shot.impact and trails.impacts == 1 and sparks.multimesh.visible_instance_count == [2, 5, 8][tier],
			"wall spark budget")
		for i in 100:
			trails._impact(shot)
		_check(trails.impacts == 101 and trails._marks.visible_instance_count == [24, 56, 96][tier], "decal budget")
	run.options.change(run, "quality", 0)
	run.options.change(run, "quality", 2)
	_check(trails._marks.visible_instance_count == 24, "no resurrected marks")
	run.options.change(run, "scale", 1)
	_check(is_equal_approx(root.scaling_3d_scale, 0.7) and trails.quality == 2, "independent scale")

func _drive() -> void:
	var scale_before := root.scaling_3d_scale
	var aa_before := root.msaa_3d
	var ticks_before := Engine.physics_ticks_per_second
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	await physics_frame
	var pose := run.runner.camera.global_transform
	var fov := run.runner.camera.fov
	var shots := run.runner.shot_directions()
	_operators()
	_effects()
	_check(run.runner.camera.global_transform == pose and run.runner.camera.fov == fov
		and Engine.physics_ticks_per_second == ticks_before and run.runner.shot_directions() == shots,
		"presentation changed camera, tick rate or aim")
	run.free()
	_check(is_equal_approx(root.scaling_3d_scale, scale_before) and root.msaa_3d == aa_before, "restore viewport")
	if not failed:
		print("PASS graphics: 3 presets, 3D scale, MSAA, model LOD, markers, tracer continuity and impact budgets")
	quit(1 if failed else 0)
