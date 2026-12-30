extends Node
## Short original samples, positional voices and synthesized UI / mission effects.
const RATE := 24000
const Acoustics = preload("res://logic/weapon_acoustics.gd")
const GUNS := [
	preload("res://art/effects/pulse.wav"),
	preload("res://art/effects/scatter.wav"),
	preload("res://art/effects/viper.wav"),
	preload("res://art/effects/pike.wav"),
	preload("res://art/effects/dart.wav"),
	preload("res://art/effects/rivet.wav"),
]
const GUN_DB := [-2.0, -4.0, -5.0, -3.0, -4.5, -5.0]
# Level in dB, first-person clip and optional world mix. World mixes leave
# the shooter's mechanical action in the background. All sources are mono.
const REPORTS := {
	7: [-7.0, preload("res://art/effects/arsenal/blade.wav"),
		preload("res://art/effects/arsenal/blade_world.wav")],
	8: [-3.5, preload("res://art/effects/arsenal/judge.wav"),
		preload("res://art/effects/arsenal/judge_world.wav")],
	9: [-2.5, preload("res://art/effects/arsenal/trident.wav"),
		preload("res://art/effects/arsenal/trident_world.wav")],
	10: [-6.0, preload("res://art/effects/arsenal/double.wav"),
		preload("res://art/effects/arsenal/double_world.wav")],
	11: [-3.0, preload("res://art/effects/arsenal/fang.wav"),
		preload("res://art/effects/arsenal/fang_world.wav")],
	12: [-8.0, preload("res://art/effects/arsenal/whisper.wav"),
		preload("res://art/effects/arsenal/whisper_world.wav")],
	13: [-4.0, preload("res://art/effects/arsenal/twin.wav"),
		preload("res://art/effects/arsenal/twin_world.wav")],
	14: [-4.5, preload("res://art/effects/arsenal/bolt.wav"),
		preload("res://art/effects/arsenal/bolt_world.wav")],
	15: [-5.5, preload("res://art/effects/arsenal/hammer.wav"),
		preload("res://art/effects/arsenal/hammer_world.wav")],
}
const FLIGHTS := {
	14: [-6.0, preload("res://art/effects/arsenal/bolt_flight.wav")],
	15: [-4.0, preload("res://art/effects/arsenal/hammer_flight.wav")],
}
const IMPACTS := {
	7: [-5.0, preload("res://art/effects/arsenal/blade_impact.wav")],
	14: [-4.5, preload("res://art/effects/arsenal/bolt_impact.wav")],
	15: [-6.5, preload("res://art/effects/arsenal/hammer_impact.wav")],
}
const STEPS := [
	preload("res://art/effects/step_01.wav"),
	preload("res://art/effects/step_02.wav"),
	preload("res://art/effects/step_03.wav"),
	preload("res://art/effects/step_04.wav"),
	preload("res://art/effects/step_05.wav"),
	preload("res://art/effects/step_06.wav"),
	preload("res://art/effects/step_07.wav"),
	preload("res://art/effects/step_08.wav"),
]
const LAND := preload("res://art/effects/land.wav")
const MUFFLED_BUS := &"DuskCover"
const TEAM_SHOTS := 10
const TEAM_STEPS := 5
var team_mix := false
var _shots: Array[AudioStreamPlayer3D] = []
var _steps: Array[AudioStreamPlayer3D] = []
var _last_step := [-1, -1]
var _sound_rng := RandomNumberGenerator.new()
# Seconds, starting Hz, ending Hz, pitch curve, sine, noise, filtered noise, volume dB
const VOICES := {
	"pulse":  [0.135, 510, 75, 4.2, 0.50, 0.30, 0.72, -7],
	"burst":  [0.395, 148, 38, 2.0, 0.36, 0.55, 2.40, -6],
	"blast":  [0.520, 101, 28, 1.5, 0.48, 0.27, 2.35, -6],
	"hit":    [0.095, 1240, 270, 1.0, 0.16, 0.50, 0.30, -10],
	"hurt":   [0.240, 156, 49, 1.0, 0.71, 0.19, 1.20, -8],
	"bolt":   [0.236, 910, 110, 2.0, 0.44, 0.05, 0.30, -7],
	"item":   [0.185, 420, 1200, 1.0, 0.43, 0.01, 0.00, -9],
	"hatch":  [0.680,  52,  83, 1.0, 0.34, 0.08, 1.70, -9],
	"switch": [0.165, 190, 620, 1.0, 0.16, 0.19, 0.89, -12],
	"splash": [0.139, 280,  72, 1.4, 0.08, 0.48, 0.68, -16],
	"empty":  [0.063, 930, 115, 2.0, 0.14, 0.30, 0.51, -12],
	"charge": [0.268, 210, 920, 0.7, 0.36, 0.04, 0.30, -11],
	"head":   [0.159, 1950, 1590, 4.0, 0.23, 0.31, 0.64, -10],
	"release":[0.098, 1050, 340, 3.4, 0.07, 0.38, 0.65, -12],
	"insert": [0.132,  385,  95, 4.5, 0.24, 0.30, 1.25, -10],
	"rack":   [0.097,  305, 715, 0.8, 0.06, 0.25, 0.56, -14],
	"latch":  [0.078,  910, 160, 4.0, 0.15, 0.40, 0.96, -12],
	"shield_break": [0.126, 3270, 2280, 3.7, 0.20, 0.45, 0.10, -10],
	"elimination":  [0.175,  480,  990, 1.8, 0.34, 0.02, 0.19, -10],
}
var clips: Dictionary[String, AudioStreamWAV] = {}
var gun_level := 1.0
var step_level := 1.0
var effect_level := 1.0
var muted := false:
	set(value):
		muted = value
		if muted:
			stop_all()

func _ready() -> void:
	_sound_rng.randomize()
	var noise := RandomNumberGenerator.new()
	noise.seed = 1957
	for key in VOICES:
		clips[key] = _synthesize(key, VOICES[key], noise)

func _synthesize(key: String, spec: Array, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var length := roundi(float(spec[0]) * RATE)
	var pcm := PackedByteArray()
	pcm.resize(length * 2)
	var phase := 0.0
	var bass := 0.0
	for i in length:
		var t := float(i) / length
		var tail := 1.0 - t
		var n := rng.randf_range(-1, 1)
		bass = lerpf(bass, n, 0.18)
		phase += TAU * lerpf(spec[2], spec[1], pow(tail, spec[3])) / RATE
		var v: float = sin(phase) * spec[4] + n * spec[5] + bass * spec[6]
		var envelope := tail * tail
		if key == "hatch":
			envelope = minf(1, tail * 15) * (0.50 + 0.14 * sin(phase / 4))
		elif key == "charge":
			envelope = t * minf(1, tail * 13)
		elif key == "shield_break":
			# Short brittle attack and a quieter second crack. Keep the high
			# frequencies brief so rapid hits never become a continuous hiss.
			var echo := maxf(0.0, t - 0.21)
			envelope *= exp(-11 * t) + minf(1, echo * 120) * exp(-8 * echo)
			v += 0.29 * sin(phase * 0.61)
		elif key == "elimination":
			# A lower, rising confirmation with a soft mechanical onset.
			v += 0.16 * sin(phase * 0.5) + 0.34 * n * exp(-22 * t)
			envelope = tail * minf(1, tail * 2)
		pcm.encode_s16(i * 2, int(30000 * tanh(v * envelope * minf(1, i / 35.0))))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	clip.data = pcm
	return clip

func stop_all() -> void:
	_shots.clear()
	_steps.clear()
	for voice in get_children():
		voice.stop()
		voice.queue_free()

func confirm_hit(head: bool, broken: bool, lethal: bool) -> void:
	# All outcomes of a single hit share one local effects voice.
	if lethal:
		play("elimination")
	elif broken:
		play("shield_break")
	else:
		play("head" if head else "hit")

func play(key: String) -> void:
	if muted or effect_level <= 0.0:
		return
	var voice := AudioStreamPlayer.new()
	voice.stream = clips[key]
	voice.volume_db = VOICES[key][7] + linear_to_db(effect_level)
	add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()

func play_at(key: String, origin: Vector3) -> void:
	if muted or effect_level <= 0.0:
		return
	var voice := AudioStreamPlayer3D.new()
	voice.stream = clips[key]
	voice.volume_db = VOICES[key][7] + linear_to_db(effect_level)
	voice.unit_size = 5.0
	voice.max_db = voice.volume_db + 1.5
	voice.max_distance = 23.0
	voice.position = origin
	add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()

func _local_clip(clip: AudioStream, volume: float, pitch: float) -> void:
	var local := AudioStreamPlayer.new()
	local.stream = clip
	local.volume_db = volume
	local.pitch_scale = pitch
	add_child(local)
	local.finished.connect(local.queue_free)
	local.play()

func _cover_bus() -> StringName:
	if AudioServer.get_bus_index(MUFFLED_BUS) < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, MUFFLED_BUS)
		AudioServer.set_bus_send(index, &"Master")
		var low_pass := AudioEffectLowPassFilter.new()
		low_pass.cutoff_hz = 2600.0
		low_pass.resonance = 0.25
		AudioServer.add_bus_effect(index, low_pass)
	return MUFFLED_BUS

func _reserve(shot: bool, volume: float) -> AudioStreamPlayer3D:
	# Local feedback never competes with the crowd. Keep gunfire and steps
	# separate so a long volley cannot mask the next nearby opponent's feet.
	var voices := _shots if shot else _steps
	var quietest: AudioStreamPlayer3D
	for voice in voices:
		if not voice.playing:
			return voice
		if not quietest or voice.volume_db < quietest.volume_db:
			quietest = voice
	if voices.size() < (TEAM_SHOTS if shot else TEAM_STEPS):
		var voice := AudioStreamPlayer3D.new()
		voices.append(voice)
		return voice
	if volume < quietest.volume_db + 2.0:
		return null
	quietest.stop()
	return quietest

func _spatial_clip(clip: AudioStream, origin: Vector3, volume: float, pitch: float,
		shot: bool, radius := 0.0) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var eye := camera.global_position
	var distance := eye.distance_to(origin)
	if radius > 0.0:
		# Fade before the AI hearing boundary. Out-of-range effects need
		# neither an occlusion ray nor a slot in the team mix.
		var gain := 1.0 - smoothstep(radius * 0.56, radius, distance)
		if gain <= 0.0001:
			return
		volume += linear_to_db(gain)
	if not shot and distance >= 44.0:
		return
	# Compute one gain curve. Godot normally applies both inverse distance and
	# a separate fade at max_distance, which buried gunfire across a courtyard.
	if shot:
		volume -= minf(18.0, maxf(0, distance - 7.0) * 0.225)
	else:
		volume -= maxf(0, distance - 4.0) * 0.505 + smoothstep(26.0, 44.0, distance) * 30.0
	if team_mix:
		volume -= 3.0 + 8.0 * smoothstep(25.0, 65.0, distance)
	var ray := PhysicsRayQueryParameters3D.create(eye, origin, 1)
	var covered := not camera.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
	if covered:
		volume -= 3.5 if shot else 5.0
	var voice := _reserve(shot, volume) if team_mix else AudioStreamPlayer3D.new()
	if not voice:
		return
	voice.stream = clip
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	voice.panning_strength = 1.32
	voice.pitch_scale = pitch
	voice.max_db = 0.0
	voice.bus = _cover_bus() if covered else &"Master"
	voice.volume_db = volume
	if not voice.is_inside_tree():
		add_child(voice)
		if not team_mix:
			voice.finished.connect(voice.queue_free)
	voice.global_position = origin
	voice.play()

func footfall(speed: float, low: bool, landing: bool, origin := Vector3.INF, gain_db := 0.0, heavy := false) -> void:
	if muted or step_level <= 0.0:
		return
	var remote := origin.is_finite()
	var channel := 1 if remote else 0
	var clip: AudioStream = LAND
	if not landing:
		var id := _sound_rng.randi_range(0, STEPS.size() - 2)
		if id >= _last_step[channel]:
			id += 1
		_last_step[channel] = id
		clip = STEPS[id]
	var pitch := _sound_rng.randf_range(0.91, 1.06)
	var volume := (-5.0 if remote else -15.0) + linear_to_db(step_level) + _sound_rng.randf_range(-1.5, 0.8)
	if heavy:
		pitch *= 0.67
		volume += 2.4
	if landing:
		pitch *= 0.90
		volume += 3.0
	else:
		volume -= 8.0 if low else 3.2 * (1.0 - clampf(speed / 7.6, 0, 1))
	if remote:
		_spatial_clip(clip, origin, volume + gain_db, pitch, false)
	else:
		_local_clip(clip, volume, pitch)

func gun(weapon: int, from: Vector3 = Vector3.INF, gain_db := 0.0) -> void:
	if muted or gun_level <= 0.0 or weapon < 1:
		return
	if weapon > GUNS.size():
		_weapon_cue(weapon, &"shot", REPORTS, from, gain_db)
		return
	var volume: float = GUN_DB[weapon - 1] + linear_to_db(gun_level)
	var clip: AudioStream = GUNS[weapon - 1]
	var pitch := _sound_rng.randf_range(0.962, 1.035)
	if from.is_finite():
		_spatial_clip(clip, from, volume + gain_db, pitch, true)
	else:
		_local_clip(clip, volume, pitch)

func _weapon_cue(weapon: int, event: StringName, bank: Dictionary,
		origin: Vector3, gain_db: float) -> void:
	if muted or gun_level <= 0.0 or not bank.has(weapon):
		return
	var cue: Array = bank[weapon]
	var level: float = cue[0] + gain_db + linear_to_db(gun_level)
	var pitch := _sound_rng.randf_range(0.962, 1.035)
	if origin.is_finite():
		_spatial_clip(cue[-1], origin, level, pitch, true, Acoustics.radius(weapon, event))
	else:
		_local_clip(cue[1], level, pitch)

func flight(weapon: int, origin: Vector3, gain_db := 0.0) -> void:
	_weapon_cue(weapon, &"flight", FLIGHTS, origin, gain_db)

func impact(weapon: int, origin: Vector3 = Vector3.INF, gain_db := 0.0) -> void:
	_weapon_cue(weapon, &"impact", IMPACTS, origin, gain_db)
