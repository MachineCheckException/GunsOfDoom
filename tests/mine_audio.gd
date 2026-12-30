extends "res://tests/device_audio.gd"
## The initial click, the arming latch and the blast each play once.
## Reconciliation and joining a running match must never replay them.
func _initialize() -> void:
	root.audio_listener_enable_3d = true
	root.add_child(Camera3D.new())
	root.add_child(sound)
	root.add_child(devices)
	monitor.buffer_length = .4
	AudioServer.add_bus_effect(0,monitor)
	devices.configure(Devices.PRIVATE_LAYER,true,PackedVector3Array(),true)
	devices.sound = sound
	await create_timer(.08).timeout
	var row := {"kind":Gear.MINE,"id":1,"op":Gear.FIELD,"owner":-1,
			"pos":Vector3(3,0,-2),"vel":Vector3(0,20,-1),"ticks":106}
	await _listen(row)
	row.ticks = 1
	await _listen(row)
	row.op = Gear.END
	row.ticks = 0
	await _listen(row)
	_check(heard.size() == 3,"three distinct cues")
	row.op = Gear.FIELD
	row.id = 2
	row.ticks = 35
	_check(devices.sync([row]),"reconnect before arming")
	row.ticks = 1
	_check(devices.sync([row]) and sound.get_child_count() == 0,"silent arming on resync")
	row.op = Gear.CLEAR
	row.ticks = 0
	row.vel.y = 0
	await _listen(row)
	_check(heard.size() == 3,"disarm uses a click without blast")
	devices.reset()
	AudioServer.remove_bus_effect(0,0)
	print("FAIL " if errors else "PASS ", "mine position, activation, damage and resync errors=",errors)
	quit(1 if errors else 0)
