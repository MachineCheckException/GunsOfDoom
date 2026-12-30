extends "res://tests/barrier_client.gd"
## A live throw on low and high settings, a far-side reconnect while the
## pool is burning, then a real smoke throw to put it out.
func _send_throw(item: int) -> void:
	_press_gear(true)
	await _wait(4)
	_check(a.equipment.slot.preparing() and a.equipment.view.trails.arc.size() > 0,"throw arc")
	await _release()
	_check(not a.equipment.kind,"spent once")
	var rows := server.party.devices.flight.snapshot()
	_check(not rows.is_empty() and rows.back().kind == item,"server throw")

func _run() -> void:
	await _client_room()
	var r := Rules.defaults()
	r.arena = Layout.LAB
	r.bots = false
	r.size = 1
	r.cash = 400
	r.devices = true
	a.arena.room_action("config",r)
	await _wait()
	await _ready_both()
	var room := server.party
	var flight := room.devices.flight
	a.options.change(a,"quality",0)
	b.options.change(b,"quality",2)
	await _choose(Gear.FIRE)
	_check(a.runner.credits == 300,"paid")
	_stage(a,AT,-1.49)
	_stage(b,AT+Vector3.LEFT*1.4,-.22,0)
	await _wait(24)
	_press_gear(true)
	await _wait(3)
	_key(a,KEY_ESCAPE)
	await _release()
	_check(a.equipment.kind == Gear.FIRE and not flight.active(),"cancelled")
	await _send_throw(Gear.FIRE)
	var row := flight.snapshot()[0]
	_check(row.op == Gear.FIELD and row.ticks > 320,"early ground impact")
	_check(a.runner.hp == 90 and b.runner.hp == 90,"initial burn")
	var f := room.fighters[a.arena._peer.get_unique_id()]
	for body: Run.Runner in [a.runner,f.body]:
		body.position = AT + Vector3.RIGHT*3
		body.pitch = -.33
		body.update_camera()
	await _wait(16)
	var shape := Rect2()
	for game: Run in [a,b]:
		var view := game.equipment.view
		_check(view.count() == 1 and view._props.has(row.id),"replicated")
		var prop := view._props[row.id]
		_check(prop.op == Gear.FIELD and prop.kind == Gear.FIRE and prop.pos.is_equal_approx(row.pos),"correct fire")
		var bounds := prop.body.mesh.get_aabb()
		var extent := Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z)
		_check(not shape.has_area() or extent == shape,"same low and high boundary")
		shape = extent
	var alarm := a.equipment.view.overlay
	_check(alarm.warning == Gear.FIRE and alarm.tenths > 35,"remaining time")
	await _capture("pool")
	await _return(b)
	var left: int = flight.snapshot()[0].ticks
	var synced := b.equipment.view._props[row.id]
	_check(synced.kind == Gear.FIRE and absf(synced.remaining*Gear.HZ-left)<5,"remaining fire on rejoin")
	_check(a.runner.hp == 90 and b.runner.hp < 90,"leave the pool to stop damage")
	await _choose(Gear.SMOKE)
	for body: Run.Runner in [a.runner,f.body]:
		body.pitch = -1.49
		body.update_camera()
	await _wait(7)
	await _send_throw(Gear.SMOKE)
	await _wait(Gear.SMOKE_FUSE)
	var rows := flight.snapshot()
	_check(rows.size()==1 and rows[0].kind == Gear.SMOKE and rows[0].op == Gear.FIELD,"extinguished")
	var hp := b.runner.hp
	_check(hp > 0 and hp < 90 and a.runner.hp == 90,"survived")
	await _wait(94)
	_check(b.runner.hp == hp,"no lingering damage")
	for game: Run in [a,b]:
		var view := game.equipment.view
		_check(view.count() == 1 and not view._props.has(row.id) and not view.overlay.warning,"no stray heat")
	await _capture("extinguished")
	await _leave()
	if not failed:
		print("PASS fire_client ENet, low and high, escape, return and smoke, touch=",a.mobile)
	quit(int(failed))
