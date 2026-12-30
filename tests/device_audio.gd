extends SceneTree
## Run headless without --fixed-fps to capture the real mixer.
const Devices = preload("res://logic/field_devices.gd")
const Gear = Devices.Gear
const Sound = preload("res://logic/sound.gd")
var sound := Sound.new()
var monitor := AudioEffectCapture.new()
var devices := Devices.new()
var errors := 0
var heard := {}

func _check(ok: bool, why: String) -> void:
	if not ok:
		errors += 1
		push_error(why)

func _listen(record: Dictionary) -> void:
	monitor.clear_buffer()
	_check(devices.apply(record), "event rejected")
	devices.apply(record)
	_check(sound.get_child_count() == 1, "duplicate or missing voice")
	if sound.get_child_count() == 1:
		var voice := sound.get_child(0) as AudioStreamPlayer3D
		heard[hash(voice.stream.data)] = true
	await create_timer(.17).timeout
	var peak := Vector2.ZERO
	for sample in monitor.get_buffer(monitor.get_frames_available()):
		peak = peak.max(sample.abs())
	_check(peak.y > .003 and peak.y < .99 and peak.y > 1.15 * peak.x, "mute, clipping or pan %s" % peak)
	sound.stop_all()
	await create_timer(.10).timeout

func _initialize() -> void:
	root.audio_listener_enable_3d = true
	root.add_child(Camera3D.new())
	root.add_child(sound)
	root.add_child(devices)
	monitor.buffer_length = .4
	AudioServer.add_bus_effect(0,monitor)
	devices.configure(Devices.PRIVATE_LAYER,true,PackedVector3Array())
	devices.sound = sound
	await create_timer(.08).timeout
	var record := {"kind":Gear.BARRIER,"id":2,"op":Gear.FIELD,"owner":-1,
			"pos":Vector3(3,0,-2),"vel":Vector3(0,180,-1),"ticks":1260}
	_check(devices.sync([record]) and sound.get_child_count() == 0, "replayed placement during reconnect")
	devices.reset()
	await _listen(record)
	record.vel.y = 42
	_check(devices.apply(record) and sound.get_child_count() == 0, "replayed placement during hit")
	record.vel.y = 0
	record.ticks = 0
	record.op = Gear.CLEAR
	await _listen(record)
	_check(heard.size() == 2, "indistinguishable samples")
	record.op = Gear.FIELD
	record.vel.y = 180
	record.ticks = 1260
	sound.muted = true
	record.id = 3
	devices.apply(record)
	sound.muted = false
	sound.effect_level = 0
	record.id = 4
	devices.apply(record)
	_check(sound.get_child_count() == 0, "ignored sound settings")
	devices.reset()
	AudioServer.remove_bus_effect(0,0)
	print("FAIL " if errors else "PASS ", "barrier positional audio errors=",errors)
	quit(1 if errors else 0)
