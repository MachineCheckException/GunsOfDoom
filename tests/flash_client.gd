extends "res://tests/barrier_client.gd"
## Exercise the normal shop and throw controls over ENet. Compare the two
## accessibility settings during the same exposure, then reconnect.
func _run() -> void:
	await _client_room()
	var r := Rules.defaults()
	r.arena = Layout.LAB
	r.bots = false
	r.size = 1
	r.cash = 400
	r.devices = true
	r.auto_fire = true
	a.arena.room_action("config",r)
	await _wait()
	await _ready_both()
	await _choose(Gear.FLASH)
	var room := server.party
	_check(a.runner.credits == 350,"cost")
	a.options.change(a,"flash",0)
	_stage(a,AT,-1.49)
	_stage(b,AT+Vector3.LEFT*3,1.25)
	await _wait(24)
	_press_gear(true)
	await _wait(4)
	_check(a.equipment.slot.preparing() and a.equipment.view.trails.arc.size()>0,"indicator")
	_key(a,KEY_ESCAPE)
	await _release()
	_check(a.equipment.kind == Gear.FLASH and not room.devices.flight.active(),"cancelled")
	_press_gear(true)
	await _wait(4)
	await _release()
	_check(not a.equipment.kind and a.equipment.view.count() == 1 and b.equipment.view.count() == 1,"one throw on both")
	var left: int = room.devices.flight.snapshot()[0].ticks
	await _wait(maxi(1,left-12))
	var view := a.equipment.view
	_check(not view.blinded() and view.overlay.warning == Gear.FLASH,"visible countdown")
	await _capture("warning")
	await _wait(18)
	var short: int = room.devices.flight.flash_left(b.local_slot)
	var long: int = room.devices.flight.flash_left(a.local_slot)
	_check(short < 22 and long > 112,"facing matters %s %s" % [short,long])
	_check(view.blinded() and view.overlay.shade > .96 and view.overlay.soft,"dark mode")
	_check(a.equipment.obscured(a.runner.eye(),b.runner.eye()),"auto trigger disabled")
	await _capture("dark")
	var before := view._veil
	a.options.change(a,"flash",1)
	await _wait(4)
	_check(not view.overlay.soft and view.overlay.shade > .96 and view._veil < before,"contrast only")
	await _capture("regular")
	a.options.change(a,"flash",0)
	await _return(a)
	view = a.equipment.view
	var ticks: int = room.devices.flight.flash_left(a.local_slot)
	_check(ticks > 0 and ticks < long and absf(view._veil*Gear.HZ-ticks)<6,"restored remainder")
	_check(not b.equipment.view.blinded() and b.runner.hp == 100,"turned away")
	await _wait(ticks+8)
	_check(not view.blinded() and view.overlay.shade == 0 and not view.count(),"natural end")
	_check(not a.equipment.obscured(a.runner.eye(),b.runner.eye()),"aim assistance restored")
	_check(a.runner.hp == 100 and b.runner.hp == 100 and not a.kills,"not a damage event")
	await _leave()
	if not failed:
		print("PASS flash_client ENet desktop and touch path, warning, fade, comfort, return, touch=",a.mobile)
	quit(int(failed))
