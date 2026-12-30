extends SceneTree
## Use --headless without --fixed-fps. Audio capture follows the mixer clock.
const Sound = preload("res://logic/sound.gd")
const Hearing = Sound.Acoustics
const EVENTS := {&"shot": Sound.REPORTS, &"flight": Sound.FLIGHTS, &"impact": Sound.IMPACTS}
var sound := Sound.new()
var monitor := AudioEffectCapture.new()
var failed := false

func _initialize() -> void:
	root.audio_listener_enable_3d = true
	root.add_child(Camera3D.new())
	root.add_child(sound)
	sound._sound_rng.seed = 12891
	monitor.buffer_length = 1.0
	AudioServer.add_bus_effect(0, monitor)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL weapon audio ", why)
		failed = true

func _bank() -> void:
	var recordings := {}
	for event: StringName in EVENTS:
		var cues: Dictionary = EVENTS[event]
		for id in range(7, 16):
			_check(cues.has(id) == (Hearing.kind(id, event) != &""), "missing cue")
			_check(cues.has(id) == (Hearing.radius(id, event) > 0.0), "radius mismatch")
			if not cues.has(id):
				continue
			var row: Array = cues[id]
			_check(row.size() == (3 if event == &"shot" else 2), "mix count")
			for clip: AudioStreamWAV in row.slice(1):
				_check(clip.mix_rate == 44100 and not clip.stereo and clip.get_length() > 0.15,
						"mono recording " + clip.resource_path)
				_check(clip.loop_mode == AudioStreamWAV.LOOP_DISABLED, "unexpected loop")
				recordings[hash(clip.data)] = true
	_check(recordings.size() == 23, "recording count or repeated PCM")
	_check(Hearing.kind(12) == &"suppressed" and Hearing.radius(12) == 18.0, "WHISPER")
	_check(Hearing.kind(15, &"impact") == &"explosion", "HAMMER blast")
	_check(Hearing.kind(16) == &"" and Hearing.radius(0) == 0.0, "invalid weapons")

func _play(id: int, event: StringName, origin: Vector3) -> void:
	match event:
		&"shot": sound.gun(id, origin)
		&"flight": sound.flight(id, origin)
		&"impact": sound.impact(id, origin)

func _capture(id: int, event: StringName, origin: Vector3) -> float:
	var world := origin.is_finite()
	var cue: Array = EVENTS[event][id]
	monitor.clear_buffer()
	_play(id, event, origin)
	_check(sound.get_child_count() == 1, "one voice per event")
	var voice := sound.get_child(0)
	if not voice:
		return 0.0
	_check(voice.stream == (cue[-1] if world else cue[1]), "mix selection")
	_check((voice is AudioStreamPlayer3D) == world, "source location")
	await create_timer(0.165).timeout
	var count := monitor.get_frames_available()
	var peak := Vector2.ZERO
	for frame in monitor.get_buffer(count):
		peak = peak.max(frame.abs())
	var label := "%d %s %s" % [id, event, "world" if world else "local"]
	var high := maxf(peak.x, peak.y)
	_check(count > 1200 and high > 0.003 and high < 1.0, "silent or clipped " + label)
	if world:
		_check((peak.x > 1.15 * peak.y) if origin.x < 0 else (peak.y > 1.15 * peak.x), "pan " + label)
	else:
		# Allow the previous spatial voice to finish its short mixer fade.
		_check(absf(linear_to_db(peak.x) - linear_to_db(peak.y)) < 0.1, "center " + label)
	print(label, " L ", snappedf(linear_to_db(peak.x), 0.1), " R ", snappedf(linear_to_db(peak.y), 0.1))
	sound.stop_all()
	await create_timer(0.10).timeout
	return high

func _limits() -> void:
	for event: StringName in EVENTS:
		for id: int in EVENTS[event]:
			_play(id, event, Vector3.FORWARD * Hearing.radius(id, event))
	_play(0, &"shot", Vector3.INF)
	_play(16, &"shot", Vector3.INF)
	_play(8, &"impact", Vector3.ONE)
	_play(7, &"flight", Vector3.ONE)
	_check(sound.get_child_count() == 0, "no voices out of range or for unknown events")
	sound.gun_level = 0.0
	sound.gun(7)
	sound.flight(14, Vector3.ONE)
	sound.impact(15, Vector3.ONE)
	_check(sound.get_child_count() == 0, "gun volume")
	sound.gun_level = 1.0
	sound.team_mix = true
	for i in 59:
		sound.gun(9, Vector3.LEFT * 42.0)
	_check(sound._shots.size() == Sound.TEAM_SHOTS, "world voice cap")
	sound.impact(15, Vector3.RIGHT)
	_check(sound._shots.any(func(voice): return voice.stream == Sound.IMPACTS[15][1]), "close blast priority")
	sound.gun(12)
	_check(sound.get_child_count() == Sound.TEAM_SHOTS + 1, "local mix reserved")
	sound.muted = true
	await process_frame
	await process_frame
	sound.impact(7)
	sound.gun(12, Vector3.ONE)
	sound.flight(15, Vector3.ONE)
	_check(sound.get_child_count() == 0, "mute")
	await create_timer(0.12).timeout

func _run() -> void:
	_bank()
	await create_timer(0.10).timeout
	var near := {}
	for event: StringName in EVENTS:
		for id: int in EVENTS[event]:
			if event == &"shot":
				await _capture(id, event, Vector3.INF)
			var origin := Vector3(3 if id % 2 else -3, 0, -1.5)
			var peak: float = await _capture(id, event, origin)
			if event == &"shot":
				near[id] = peak
	_check(near[12] < near[9] * 0.65, "suppressed compared with rifle")
	var far: float = await _capture(12, &"shot", Vector3(-15, 0, -1.5))
	_check(far < near[12] * 0.45, "WHISPER fade")
	await _limits()
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	if not failed:
		print("PASS WEAPON AUDIO 23 clips, two mixes, panning, distance, hearing, voice cap and mute")
	quit(1 if failed else 0)
