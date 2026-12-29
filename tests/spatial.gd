extends SceneTree
## Use the real stereo mixer with a dummy output device. No microphone or
## system sound. Tests the game volume, panning, distance and cover filter.
const Sound = preload("res://logic/sound.gd")
const Steps = preload("res://logic/footsteps.gd")
var sound := Sound.new()
var monitor := AudioEffectCapture.new()
var samples := PackedVector2Array()
var failed := false
var camera := Camera3D.new()

func _initialize() -> void:
	root.audio_listener_enable_3d = true
	root.add_child(camera)
	camera.make_current()
	root.add_child(sound)
	sound._sound_rng.seed = 19785
	monitor.buffer_length = 2.0
	AudioServer.add_bus_effect(0, monitor)
	_run.call_deferred()

func _check(value: bool, message: String) -> void:
	if not value:
		printerr("FAIL sound ", message)
		failed = true

func _read(label: String, wait: float) -> Vector2:
	await create_timer(wait).timeout
	var count := monitor.get_frames_available()
	var recorded := monitor.get_buffer(count)
	samples.append_array(recorded)
	var peak := Vector2.ZERO
	for frame in recorded:
		peak = peak.max(frame.abs())
	print(label, " L ", snappedf(linear_to_db(peak.x), 0.1), " R ", snappedf(linear_to_db(peak.y), 0.1))
	_check(count > 1000 and peak.length() > 0.001, "missing " + label)
	_check(peak.max_axis_index() >= 0 and maxf(peak.x, peak.y) < 1.0, "clipped " + label)
	return peak

func _run() -> void:
	await create_timer(0.12).timeout
	monitor.clear_buffer()
	sound.footfall(7.6, false, false)
	var own: Vector2 = await _read("local", 0.37)
	sound.footfall(7.6, false, false, Vector3(-5, -1.4, -2))
	var left: Vector2 = await _read("foe left", 0.37)
	sound.footfall(7.6, false, false, Vector3(5, -1.4, -2))
	var right: Vector2 = await _read("foe right", 0.37)
	_check(left.x > left.y * 1.2 and right.y > right.x * 1.2, "step direction")
	_check(maxf(left.x, right.y) > own.x, "nearby rival must stand out")
	sound.gun(1, Vector3(-13, 0, -6))
	var near: Vector2 = await _read("rifle left", 0.93)
	sound.gun(1, Vector3(60, 0, -35))
	var far: Vector2 = await _read("rifle far right", 0.93)
	_check(near.x > near.y and far.y > far.x, "gun direction")
	_check(near.x > far.y and far.y > 0.01, "audible at long range")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.2, 4, 20)
	wall.add_child(shape)
	wall.position.x = -3
	root.add_child(wall)
	await physics_frame
	sound.gun(1, Vector3(-13, 0, -6))
	var voice := sound.get_child(-1) as AudioStreamPlayer3D
	_check(voice != null and voice.bus == Sound.MUFFLED_BUS, "wall low-pass routing")
	var behind: Vector2 = await _read("behind cover", 0.94)
	_check(behind.x < near.x and behind.x > 0.01, "covered shot level")
	sound.gun(2, Vector3(6, 0, -7))
	var scatter: Vector2 = await _read("scatter right", 1.30)
	_check(scatter.y > scatter.x, "scatter direction")
	sound.gun(3, Vector3(8, 0, -7))
	var viper: Vector2 = await _read("viper right", 0.60)
	sound.gun(4, Vector3(-2, 0, -4))
	var pike: Vector2 = await _read("pike left", 1.18)
	_check(viper.y > viper.x and pike.x > pike.y, "panning of new weapons")
	sound.gun(5, Vector3(3, 0, -2))
	var dart: Vector2 = await _read("dart right", 0.72)
	_check(dart.y > dart.x and dart.y > 0.01, "pistol report and pan")
	sound.gun(6, Vector3(-4, 0, -3))
	var rivet: Vector2 = await _read("rivet left", 0.48)
	_check(rivet.x > rivet.y and rivet.x > 0.01, "RIVET report and pan")
	for i in 12:
		sound.gun(6)
		await create_timer(5.0 / 70.0).timeout
	var burst: Vector2 = await _read("rivet sustained", 0.52)
	_check(burst.x > 0.05 and burst.y > 0.05, "RIVET burst audible")
	for key in ["head", "release", "insert", "rack", "latch"]:
		sound.play(key)
		await _read(key, 0.26)
	_check(sound.get_child_count() == 0, "finished voices")
	sound.gun_level = 0.0
	sound.effect_level = 0.0
	sound.step_level = 0.0
	sound.gun(5, Vector3.ONE)
	sound.footfall(6, false, false, Vector3.ONE)
	sound.play("head")
	_check(sound.get_child_count() == 0, "muted volume groups")
	sound.gun_level = 1.0
	sound.step_level = 1.0
	sound.muted = true
	sound.gun(1, Vector3.ONE)
	sound.footfall(6, false, false, Vector3.ONE)
	_check(sound.get_child_count() == 0, "mute")
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	if "--audition" in OS.get_cmdline_user_args():
		_save()
	if not failed:
		print("PASS: stereo steps, six weapons, sustained RIVET, reload, headshot, long range, cover and mute")
	quit(1 if failed else 0)

func _save() -> void:
	var buffer := PackedByteArray()
	buffer.resize(samples.size() * 4)
	for i in samples.size():
		buffer.encode_s16(i*4, clampi(roundi(samples[i].x * 32767), -32768, 32767))
		buffer.encode_s16(i*4+2, clampi(roundi(samples[i].y * 32767), -32768, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = true
	wav.mix_rate = roundi(AudioServer.get_mix_rate())
	wav.data = buffer
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	wav.save_to_wav(ProjectSettings.globalize_path("res://build/mixer-check.wav"))
