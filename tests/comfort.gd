extends "res://tests/graphics.gd"
## Effects can be reduced mid-burst, before a player joins or before a new
## training scene is created. Keep shooting, warning times and the feed intact.
const Gear = preload("res://logic/ordnance.gd")
const Rules = Run.PartyRules
const Zones = preload("res://logic/hit_zones.gd")
var checks := 0
var photos := ""

func _check(ok: bool, why: String) -> void:
	checks += 1
	super._check(ok, why)

func _capture(label: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	_check(root.get_texture().get_image().save_png(photos.path_join(label + ".png")) == OK, "photo")

func _view() -> void:
	var p := run.runner
	p.equip_fixed(1)
	p.swap = 0.0
	p.gait = 1.0
	p.bob = PI / 4
	p.ballistics.kick(false)
	p.update_camera()
	var y := p.camera.position.y
	var fov := p.camera.fov
	var origin := p.shot_origin()
	var ray := p.shot_directions()
	var aim := p.ballistics.aim()
	for toggle in [0, 1, 0, 1]:
		run.options.change(run, "shake", toggle)
		p.update_camera()
		_check(p.shot_origin() == origin and p.shot_directions() == ray, "motion setting affects bullets")
		_check(p.camera.fov == fov and p.ballistics.aim() == aim, "motion setting affects aim")
		_check(is_equal_approx(p.camera.position.y, y if toggle else y - .032), "camera bob")
		if not toggle:
			_check(is_zero_approx(p.camera.rotation.z), "camera roll")

func _muzzles() -> void:
	run.local_team = 0
	run.local_slot = 0
	_spawn(Wire.TEAM_SIZE, 5)
	var near := run.avatars[Wire.TEAM_SIZE]
	near.set_process(false)
	var p := run.runner
	var fx: Node3D = run.hands._bursts[0]
	for level in 3:
		run.options.change(run,"quality",level)
		run.options.change(run,"flash",1)
		p.muzzle = 1.0
		run._refresh_camera()
		near.fire()
		near._process(DT)
		_check(near._flash.visible and near._light.visible == (level > 0), "remote muzzle and light")
		_check(fx.visible and p.light.visible, "first person muzzle and light")
		if level == 2:
			await _capture("full")
		var recoil := near._shot
		run.options.change(run,"flash",0)
		run._refresh_camera()
		_check(not near._flash.visible and not near._light.visible and near._shot == recoil, "reduce during shot")
		_check(not fx.visible and not p.light.visible and p.muzzle == 1.0, "local animation remains active")
		_check(near._last_flash == 0.0 and run.hands._light == 0.0, "both materials stop glowing")
		if level == 2:
			await _capture("soft")
		_spawn(1+level, 55)
		var far := run.avatars[1+level]
		for actor in [near, far]:
			actor.fire()
			actor._process(DT)
			_check(actor._shot > .8 and actor.soft_flash and not actor._flash.visible, "next shot")
		_check(far._compact and far._marker.visible, "new teammate keeps marker in compact rig")
	p.equip_fixed(2)
	p.swap = 0.0
	p.muzzle = 1.0
	run.hands.pose(p,1,0)
	var eject: float = run.hands._eject_at
	run.hands.pose(p,1.04,0)
	_check(eject > 1 and run.hands._eject_at == eject, "redraw did not restart casing timer")
	p.muzzle = 0
	run._refresh_camera()

func _equipment() -> void:
	var view := run.equipment.view
	var point := run.runner.camera.to_global(Vector3(0,0,-2.5))
	for kind in [Gear.FRAG, Gear.FLASH, Gear.HAMMER, Gear.KNIFE]:
		var expected := 0
		for toggle in [1,0]:
			run.options.change(run,"flash",toggle)
			view.clear()
			view.trails.impact(kind,point,28,2)
			view.tick(DT)
			var burst := view.trails.bursts[0]
			var vertices: int = view.trails.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
			_check(vertices >= burst.rays.size()*6 and is_equal_approx(burst.age,DT), "impact markers preserved")
			if toggle:
				expected = vertices
			elif kind == Gear.KNIFE:
				_check(vertices == expected, "small impact unchanged")
			else:
				_check(vertices < expected and vertices == burst.rays.size()*6, "remove bright explosion cores")
			if kind == Gear.FRAG:
				await _capture("blast" if toggle else "sparks")
	view.clear()
	var original := PackedFloat32Array()
	for toggle in [1,0]:
		run.options.change(run,"flash",toggle)
		view.flash(Gear.FLASH_LIMIT)
		var samples := PackedFloat32Array()
		for i in Gear.FLASH_LIMIT + 1:
			view.tick(DT)
			samples.append(view.overlay.shade)
		_check(samples[0] > .9 and samples[-1] == 0, "flashbang blinds and then clears")
		if toggle:
			original = samples
		else:
			_check(samples == original, "flashbang length and veil independent of visual effects")

func _awards() -> void:
	run.online = true
	run.friends = true
	var feed := run.highlights
	var state := {"phase": Rules.LIVE, "round_id": 1, "start_tick": 1, "rules": Rules.preset(Rules.WEEKEND)}
	run.arena.room_state = state
	feed.record_replay(state)
	var snapshot := [{"slot":0, "tick":100, "life":1, "hp":100, "position":Vector3.ZERO, "yaw":0.0}]
	feed._replay.sample(snapshot)
	feed._replay.shot(100,0,Vector3.ZERO,PackedVector3Array([Vector3.RIGHT]),1)
	for i in 2:
		run.arena.elimination.emit(101+i,Wire.TEAM_SIZE+i,0,1,Zones.BODY)
	_check(feed._rows.size() == 2 and not feed._awards.is_empty(), "normal streak")
	_check(feed._replay._frames.size() == 1 and feed._replay._volleys.size() == 1, "replay running")
	run.options.change(run,"awards",0)
	run.options.change(run,"replay",0)
	_check(feed._awards.is_empty(), "remove active badge")
	run.arena.elimination.emit(103,Wire.TEAM_SIZE+2,0,1,Zones.HEAD)
	_check(feed._rows.size() == 3 and feed.visible and feed._awards.is_empty(), "keep kill feed without badges")
	feed.record_replay(state)
	feed._replay.sample(snapshot)
	feed._replay.shot(100,0,Vector3.ZERO,PackedVector3Array([Vector3.RIGHT]),1)
	_check(feed._replay._frames.is_empty() and feed._replay._volleys.is_empty() and feed._replay._clip.is_empty(),
			"room refresh cannot reactivate replay recording")
	run.options.change(run,"replay",1)
	feed._replay.sample(snapshot)
	_check(feed._replay._frames.size() == 1 and feed._replay._volleys.is_empty(), "new recording starts empty")
	run.online = false
	run.friends = false
	run.arena.room_state = {}
	feed.reset()

func _drive() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--photos")
	if at >= 0:
		photos = args[at+1]
		DirAccess.make_dir_recursive_absolute(photos)
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	await physics_frame
	_view()
	await _muzzles()
	await _equipment()
	_awards()
	run.begin_range()
	var range_view := run.range_session.flight_view()
	_check(range_view.soft_flash, "new range inherits flash setting")
	run.options.reset_page(run,Options.COMFORT_TAB)
	_check(not range_view.soft_flash and not run.equipment.view.soft_flash, "reset both views")
	for actor in run.avatars.values():
		_check(not actor.soft_flash, "reset actor")
	run.free()
	if not failed:
		print("PASS comfort ", checks, " checks")
	quit(1 if failed else 0)
