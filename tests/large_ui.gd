extends SceneTree
## Full 30v30 client presentation without sockets, external input or devices.
const Run = preload("res://logic/dust_run.gd")
const Rival = preload("res://logic/rival.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const Sound = preload("res://logic/sound.gd")
const DT := 1.0 / Wire.HZ
var run: Run
var failed := false

func _initialize() -> void:
	_drive.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL 30v30 UI: ", why)
		failed = true

func _states(local: int) -> Array:
	var states := []
	for slot in Wire.TEAM_SLOTS:
		var pos := Vector3((slot % 5 - 2) * 1.3, 0, -1.5 * (slot + 1))
		var gun := Ballistics.RIVET if slot == 57 else Ballistics.PISTOL
		states.append({"tick": 100, "slot": slot, "team": Wire.side(slot), "bot": slot not in [0, 30, 59],
			"life": 1 + slot, "hp": 100, "weapon": 2 if slot == 59 else gun,
			"crouched": false, "grounded": true,
			"position": Vector3.ZERO if slot == local else pos, "velocity": Vector3.ZERO,
			"yaw": -PI / 2.0, "pitch": 0.0, "kills": 0, "deaths": 0, "respawn": 0.0, "ack": 0})
	return states

func _geometry(actor: Rival) -> Vector2i:
	var counts := Vector2i.ZERO
	for item: MeshInstance3D in actor._unit.find_children("*", "MeshInstance3D", true, false):
		if item.mesh and item.is_visible_in_tree():
			counts.x += item.mesh.get_surface_count()
			counts.y += item.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3
	return counts

func _distant(states: Array) -> void:
	var foe := run.avatars[59]
	var near := run.avatars[1]
	var far_mesh := _geometry(foe)
	var near_mesh := _geometry(near)
	print("Mobile rig surfaces / source triangles  near=", near_mesh, "  far=", far_mesh)
	_check(foe._compact and not near._compact, "initial camera and distance")
	_check(far_mesh.x == 6 and far_mesh.y > 2400 and far_mesh.y < 3000, "distant armour geometry")
	_check(near_mesh.x >= 10 and near_mesh.y > far_mesh.y * 5, "retained original close-up rig")
	_check(near._arm.mesh == run.avatars[3]._arm.mesh and near._guns.count(null) == Ballistics.WEAPON_COUNT - 1,
		"shared pistol stance with only the starter gun mounted")
	var distant_pistol := _geometry(run.avatars[58])
	_check(distant_pistol.x == 6 and distant_pistol.y < 3000, "sidearm rig budget")
	var heavy := run.avatars[57]
	var distant_rivet := _geometry(heavy)
	_check(heavy._compact and heavy._guns[Ballistics.RIVET - 1].visible
		and distant_rivet.x == 6 and distant_rivet.y < 3000, "RIVET rig budget")
	_check(foe._spine.mesh == run.avatars[58]._spine.mesh and foe._paint != run.avatars[58]._paint,
		"shared geometry, independent impact effects")
	_check(foe._marker == null and run.avatars[25]._marker.visible, "distant teams")
	var state: Dictionary = states[59]
	var old: WeakRef = weakref(foe._unit)
	for z in [-18.0, -14.0, -18.0, -23.0]:
		state.tick += 2
		state.position = Vector3(0, 0, z)
		foe.sync(state, 0)
		if z == -14.0:
			_check(not foe._compact and foe._light != null, "enemy approaching")
		elif z == -23.0:
			_check(foe._compact and not foe._light, "enemy receding")
		else:
			_check(foe._compact == (state.tick == 102), "no toggling between thresholds")
		_check(foe.is_visible_in_tree() and foe.alive and foe._guns[1].visible
			and (not foe._guns[0] or not foe._guns[0].visible),
			"weapon and actor retained")
		_check(foe.muzzle_position().distance_to(foe.position) > 1.0, "muzzle")
	foe.fire()
	foe._process(DT)
	_check(foe._flash.visible, "distant fire flash")
	var x := foe.position.x
	for i in 12:
		if i % 2 == 0:
			state.tick += 2
			state.position.x += DT * 12.0
			state.velocity = Vector3.RIGHT * 6.0
			foe.sync(state, 0)
		foe._process(DT)
		if i > 3:
			_check(foe.position.x > x, "per-frame movement between poses")
		x = foe.position.x
	_check(not foe._flash.visible, "expired fire flash")
	state.hp = 0
	state.tick += 2
	foe.sync(state, 0)
	for i in 45:
		foe._process(DT)
	_check(not foe.alive and foe._fall == 1, "distant death")
	state.hp = 100
	state.life += 1
	state.tick += 2
	state.weapon = 1
	state.position = Vector3(0, 0, -5)
	foe.sync(state, 0)
	_check(foe.alive and not foe._compact and foe._guns[0].visible and foe._fall == 0, "near respawn")
	await process_frame
	await process_frame
	_check(old.get_ref() == null, "old rig freed after crossing thresholds")

func _effects() -> void:
	run.sound.muted = false
	run.sound._sound_rng.seed = 148
	var eye := run.runner.camera.global_position
	for i in 59:
		run.sound.gun(1, eye + Vector3.RIGHT * 64.0, -7.0)
		run.sound.footfall(7.6, false, false, eye + Vector3.LEFT * 22.0, -8.0)
	_check(run.sound._shots.size() == Sound.TEAM_SHOTS and run.sound._steps.size() == Sound.TEAM_STEPS,
		"bounded separate voice pools")
	var close := eye + Vector3.FORWARD * 2.5
	run.sound.gun(2, close)
	run.sound.footfall(7.6, false, false, close)
	for pool in [run.sound._shots, run.sound._steps]:
		var heard := false
		for voice: AudioStreamPlayer3D in pool:
			if voice.global_position == close:
				heard = true
		_check(heard, "nearby opponent prioritised")
	_check(run.sound.get_child_count() == Sound.TEAM_SHOTS + Sound.TEAM_STEPS, "voice limit")
	run.sound.gun(1)
	_check(run.sound.get_child_count() == Sound.TEAM_SHOTS + Sound.TEAM_STEPS + 1, "local shot retained")
	run.sound.muted = true
	var far := eye + Vector3.FORWARD * 52.0
	var ends := PackedVector3Array()
	for pellet in 9:
		ends.append(far + Vector3.FORWARD * 15.0)
	run.trails.launch(far, far, ends, 2, false, eye)
	_check(run.trails.rounds.size() == 3, "distant scattergun")
	run.trails.reset()
	run.trails.launch(eye, eye, PackedVector3Array([eye + Vector3.FORWARD * 180]), 1, true, eye)
	var own := run.trails.rounds[0]
	for i in 59:
		run.trails.launch(far, far, ends, 2, false, eye)
	_check(run.trails.rounds.size() == run.trails.MAX_ROUNDS and own in run.trails.rounds, "local tracer retained")

func _drive() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.change_mode(Run.Mode.PLAY)
	Rival.prepare_teams()
	await process_frame
	var baseline := get_node_count()
	for local in [0, 59, 0, 59]:
		var states := _states(local)
		run.local_slot = local
		run.local_team = Wire.side(local)
		run.connecting = true
		run._snapshot(states)
		_check(run.avatars.size() == 59 and run._steps.size() == 59 and run.sound.team_mix, "full roster")
		_check(run.hud.roster_summary() == "ИГРОКОВ 3   БОТОВ 57" and run.hud._ally_points().size() == 29,
			"both teams and map")
		for actor: Rival in run.avatars.values():
			_check(actor.visible and actor._unit.visible and actor.is_processing(), "active actor")
		if local == 0:
			await _distant(states)
		_effects()
		var old: WeakRef = weakref(run.avatars[1])
		run.leave_match()
		await process_frame
		await process_frame
		_check(old.get_ref() == null and get_node_count() == baseline, "scene nodes restored on leave")
		_check(run.avatars.is_empty() and run._steps.is_empty() and run.trails.rounds.is_empty()
			and not run.sound.team_mix and run.sound.get_child_count() == 0, "no effects survive reconnect")
	# Mixer callbacks still run on real audio time under --fixed-fps. Leave
	# enough buffers for queued stops to release their playback references.
	var drain := AudioEffectCapture.new()
	drain.buffer_length = 0.25
	AudioServer.add_bus_effect(0, drain)
	var timeout := Time.get_ticks_msec() + 1500
	while drain.get_frames_available() < AudioServer.get_mix_rate() * 0.125 and Time.get_ticks_msec() < timeout:
		await process_frame
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	if not failed:
		print("PASS: 59 actors, LOD, weapon continuity, flash, audio priority, tracer saturation and 4 reconnects")
	quit(1 if failed else 0)
