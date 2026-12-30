extends SceneTree
## Use --headless without --fixed-fps. The capture runs at mixer speed.
const Audio = preload("res://logic/ordnance_audio.gd")
const Gear = Audio.Gear
var sound := Audio.Sound.new()
var monitor := AudioEffectCapture.new()
var failures := 0

func _initialize() -> void:
	root.audio_listener_enable_3d = true
	root.add_child(Camera3D.new())
	root.add_child(sound)
	monitor.buffer_length = .4
	AudioServer.add_bus_effect(0, monitor)
	sound._sound_rng.seed = 3604
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ordnance audio ", message)

func _cue(kind: int, op: int, origin: Vector3) -> void:
	Audio.cue(sound, {"kind":kind, "op":op, "pos":origin, "vel":Vector3.FORWARD * 5})

func _run() -> void:
	await create_timer(.08).timeout
	var recordings := {}
	for spec: Array in [[Gear.FRAG, Gear.SPAWN], [Gear.KNIFE, Gear.SPAWN], [Gear.FRAG, Gear.BOUNCE],
			[Gear.FRAG, Gear.END], [Gear.FLASH, Gear.END], [Gear.SMOKE, Gear.FIELD], [Gear.FIRE, Gear.FIELD]]:
		monitor.clear_buffer()
		_cue(spec[0], spec[1], Vector3(3, 0, -2))
		_check(sound.get_child_count() == 1, "voice count")
		var voice := sound.get_child(0) as AudioStreamPlayer3D
		if not voice:
			continue
		var clip := voice.stream as AudioStreamWAV
		_check(clip and clip.mix_rate == 44100 and not clip.stereo, "wrong sample format")
		recordings[hash(clip.data)] = true
		await create_timer(.16).timeout
		var peak := Vector2.ZERO
		for sample in monitor.get_buffer(monitor.get_frames_available()):
			peak = peak.max(sample.abs())
		_check(peak.y > .003 and peak.y < .99 and peak.y > 1.15 * peak.x, "mute, clipping or pan %s" % [spec])
		sound.stop_all()
		await create_timer(.10).timeout
	_check(recordings.size() == 7, "duplicate samples")
	_cue(Gear.FRAG, Gear.END, Vector3.RIGHT * 91)
	_cue(Gear.BOLT, Gear.SPAWN, Vector3.RIGHT)
	_cue(Gear.FIRE, Gear.CLEAR, Vector3.RIGHT)
	sound.effect_level = 0
	_cue(Gear.FRAG, Gear.END, Vector3.LEFT)
	_check(sound.get_child_count() == 0, "mute, distance or duplicated shot")
	_check(not Audio.flyby(sound, Gear.BOLT, Vector3(2,0,-12), Vector3(2,0,-8), Vector3.ZERO), "too early")
	_check(Audio.flyby(sound, Gear.BOLT, Vector3(2,0,-1), Vector3(2,0,1), Vector3.ZERO), "missed flyby")
	_check(sound.get_child_count() == 1, "missing flight sound")
	sound.muted = true
	await create_timer(.12).timeout
	AudioServer.remove_bus_effect(0, 0)
	print("FAIL " if failures else "PASS ", "ordnance spatial audio, errors=", failures)
	quit(1 if failures else 0)
