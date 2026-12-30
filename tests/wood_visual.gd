extends SceneTree
## No physical audio output is required. Run headless without --fixed-fps.
const Wood = preload("res://logic/wood_panel.gd")
const Wire = preload("res://logic/net_wire.gd")
const Sound = preload("res://logic/sound.gd")
var sound := Sound.new()
var monitor := AudioEffectCapture.new()
var errors := 0
var world := Node3D.new()
var panel: Wood

func _check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)

func _initialize() -> void:
	root.audio_listener_enable_3d = true
	var camera := Camera3D.new()
	camera.position = Vector3(-2,1.1,0)
	root.add_child(camera)
	root.add_child(world)
	root.add_child(sound)
	monitor.buffer_length = .4
	AudioServer.add_bus_effect(0, monitor)
	panel = Wood.mount(world, Wood.RANGE, 0, 4096, true)
	panel.sound = sound
	sound._sound_rng.seed = 3804
	_run.call_deferred()

func _run() -> void:
	await create_timer(.08).timeout
	var fx = panel.visual
	var a := Vector3(0,1.1,0)
	var b := Vector3(0,1.1,-3)
	var entry := Vector3(0,1.1,Wood.RANGE.z + Wood.HALF.z)
	_check(panel.volley(a,PackedVector3Array([b]),Wood.Rules.BLADE) == 0, "knife chips")
	_check(panel.volley(a,PackedVector3Array([a,a.lerp(b,.6)]),1) == 0, "hit before panel")
	_check(panel.volley(a+Vector3.RIGHT,PackedVector3Array([b+Vector3.RIGHT]),1) == 0, "steel chips")
	_check(fx.marks.visible_instance_count == 0 and not fx.is_processing(), "idle cost")
	var recordings := {}
	for p: Vector3 in [entry,b]:
		monitor.clear_buffer()
		fx.clear()
		var ends := PackedVector3Array()
		for i in Wood.Rules.SCATTER_PELLETS:
			ends.append(p + Vector3.RIGHT * .025 * i)
		var message := Wire.shot(1,a,ends,2)
		var pellets := panel.volley(Wire.vector(message,3), Wire.endpoints(message), message[2])
		_check(pellets == ends.size(), "lost remote pellet")
		_check(fx.marks.visible_instance_count == pellets * (2 if p == b else 1), "entry/exit marks")
		_check(fx.chips.visible_instance_count > 0 and fx.is_processing(), "no chips")
		_check(sound.get_child_count() == 1, "expected one spatial sound for a volley")
		if sound.get_child_count() == 1:
			var voice := sound.get_child(0) as AudioStreamPlayer3D
			recordings[hash(voice.stream.data)] = true
			_check(voice.global_position.distance_to(entry) < .001, "wrong emission point")
		await create_timer(.16).timeout
		var peak := Vector2.ZERO
		for sample in monitor.get_buffer(monitor.get_frames_available()):
			peak = peak.max(sample.abs())
		_check(peak.y > .003 and peak.y < .99 and peak.y > 1.15 * peak.x, "mute, clipping or pan %s" % peak)
		sound.stop_all()
		await create_timer(.1).timeout
	_check(recordings.size() == 2, "duplicated sounds")
	sound.muted = true
	fx.clear()
	for i in 200:
		panel.volley(b,PackedVector3Array([a]),1)
	_check(fx.marks.visible_instance_count == fx.MARK_LIMIT and fx.chips.visible_instance_count == fx.CHIP_LIMIT, "pool bounds")
	fx._process(.55)
	_check(not fx.is_processing() and fx.chips.visible_instance_count == 0, "particles stuck")
	sound.muted = false
	sound.effect_level = 0
	panel.volley(a,PackedVector3Array([b]),1)
	_check(sound.get_child_count() == 0, "ignored effect slider")
	AudioServer.remove_bus_effect(0, 0)
	print("FAIL " if errors else "PASS ", "wood marks, chips and positional audio errors=",errors)
	quit(1 if errors else 0)
