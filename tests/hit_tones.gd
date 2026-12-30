extends SceneTree
## Optional --mix exercises the real audio mixer (Dummy driver, no --fixed-fps).
const Run = preload("res://logic/dust_run.gd")
const Sound = preload("res://logic/sound.gd")
const Zones = Run.HitZones
const Wire = Run.ArenaLink.Wire
const KEYS := ["hit", "head", "shield_break", "elimination"]
var game: Run = preload("res://scenes/dust_run.tscn").instantiate()
var sound: Sound
var failed := false
var checks := 0

func _initialize() -> void:
	game.automated = true
	root.add_child(game)
	_drive.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL hit signals: ", why)

func _bank() -> void:
	var distinct := {}
	for key: String in KEYS:
		var clip := sound.clips[key]
		_check(clip.get_length() > 0.06 and clip.get_length() < 0.20, key + " length")
		_check(clip.loop_mode == AudioStreamWAV.LOOP_DISABLED and not clip.stereo, key + " single local voice")
		var pcm := clip.data
		distinct[hash(pcm)] = true
		var highest := 0
		for i in pcm.size() / 2:
			highest = maxi(highest, absi(pcm.decode_s16(i * 2)))
		_check(highest > 4000 and highest < 32000, key + " dynamic range")
		_check(absi(pcm.decode_s16(0)) < 100 and absi(pcm.decode_s16(pcm.size() - 2)) < 100, key + " quiet endpoints")
	_check(distinct.size() == KEYS.size(), "four distinct samples")

func _voice(from: int, key: String) -> void:
	_check(sound.get_child_count() == from + 1, key + " only one voice")
	if sound.get_child_count() != from + 1:
		return
	var child := sound.get_child(from)
	_check(child is AudioStreamPlayer and child.stream == sound.clips[key], key + " priority")
	var db: float = sound.VOICES[key][7] + linear_to_db(sound.effect_level)
	_check(absf(child.volume_db - db) < 0.01, key + " follows effect level")

func _routes() -> void:
	game.options.change(game, "sound", 1)
	game.options.change(game, "gun", 0)
	game.options.change(game, "step", 0)
	game.options.change(game, "effects", 2)
	_check(sound.effect_level > 0 and sound.effect_level < 1 and not sound.muted, "local effects enabled")
	game.online = true
	game.local_slot = 0
	for lethal in [false, true]:
		for zone: int in [Zones.BODY, Zones.HEAD, Zones.LEGS]:
			for shield: int in [0, Wire.SHIELD_HIT, Wire.SHIELD_BROKEN]:
				var key := "head" if zone == Zones.HEAD else "hit"
				if shield == Wire.SHIELD_BROKEN:
					key = "shield_break"
				if lethal:
					key = "elimination"
				var before := sound.get_child_count()
				game.range_session.impact.emit(42, zone, shield, lethal)
				_voice(before, key)
				before = sound.get_child_count()
				game._hurt(30, 0, 42, Vector3.ZERO, zone, lethal, shield)
				_voice(before, key)
				_check(game.hit_damage == 42 and game.hit_zone == zone and game.hit_shield == shield, "visual unchanged")
	var count := sound.get_child_count()
	game.local_team = 0
	game._hurt(1, 0, 42, Vector3.ZERO, Zones.HEAD, true, Wire.SHIELD_BROKEN)
	game._hurt(30, 1, 42, Vector3.ZERO, Zones.HEAD, true, Wire.SHIELD_BROKEN)
	_check(sound.get_child_count() == count, "ally damage and unrelated hits")
	game._hurt(0, 30, 42, Vector3.ZERO, Zones.HEAD, false, Wire.SHIELD_BROKEN)
	_voice(count, "hurt")
	count = sound.get_child_count()
	game.options.change(game, "effects", 0)
	game._hurt(30, 0, 42, Vector3.ZERO, Zones.HEAD, true, Wire.SHIELD_BROKEN)
	_check(sound.get_child_count() == count, "disabled effects")
	game.options.change(game, "sound", 0)
	game.options.change(game, "effects", 2)
	game.range_session.impact.emit(42, Zones.HEAD, Wire.SHIELD_BROKEN, false)
	_check(sound.get_child_count() == count, "muted range")
	game.online = false

func _mixer() -> void:
	var monitor := AudioEffectCapture.new()
	monitor.buffer_length = 1.0
	AudioServer.add_bus_effect(0, monitor)
	sound.muted = false
	await create_timer(0.15).timeout
	for key: String in KEYS:
		var full := 0.0
		for level: float in [1.0, 0.5]:
			sound.effect_level = level
			monitor.clear_buffer()
			sound.play(key)
			await create_timer(0.26).timeout
			var count := monitor.get_frames_available()
			var peak := Vector2.ZERO
			for sample in monitor.get_buffer(count):
				peak = peak.max(sample.abs())
			_check(count > 1200 and peak.x > 0.01 and peak.x < 0.75, key + " audible and not clipped")
			_check(absf(peak.x - peak.y) < 0.001, key + " centered")
			if level == 1:
				full = peak.x
			else:
				_check(absf(peak.x - full * 0.5) < 0.01, key + " effects gain")
		print(key, " peak dB ", snappedf(linear_to_db(full), 0.1))
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)

func _drain() -> void:
	# Audio has its own clock even with --fixed-fps. Wait for the dummy
	# mixer to release queued playbacks before freeing their WAVs.
	var monitor := AudioEffectCapture.new()
	AudioServer.add_bus_effect(0, monitor)
	var until := Time.get_ticks_msec() + 500
	while monitor.get_frames_available() < AudioServer.get_mix_rate() * 0.06 and Time.get_ticks_msec() < until:
		await process_frame
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)

func _drive() -> void:
	await process_frame
	sound = game.sound
	if AudioServer.get_driver_name() != "Dummy":
		printerr("Hit tone checks require --audio-driver Dummy")
		quit(1)
		return
	_bank()
	_routes()
	await process_frame
	await process_frame
	_check(sound.get_child_count() == 0, "mute released voices")
	if "--mix" in OS.get_cmdline_user_args():
		await _mixer()
	else:
		await _drain()
	game.free()
	if not failed:
		print("PASS hit tones ", checks, " checks, range and online, shield, head, elimination, effects volume")
	quit(1 if failed else 0)
