extends "res://tests/party_client.gd"

const Gear = preload("res://logic/ordnance.gd")

func _press_gear(down: bool) -> void:
	var ev = InputEventScreenTouch.new() if a.mobile else InputEventKey.new()
	if a.mobile:
		ev.index = 7
		ev.position = a.equipment.slot.center
	else:
		ev.physical_keycode = KEY_X
	ev.pressed = down
	a._input(ev)

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	var room := server.party
	a = _client(true)
	await _wait(5)
	await _enter(a, "Пламя")
	b = _client()
	await _enter(b, "Стриж")
	var rules := Rules.defaults()
	rules.bots = false
	rules.size = 1
	rules.cash = 400
	rules.devices = true
	a.arena.room_action("config", rules)
	await _wait()
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(234)
	var kit = a.equipment
	_check(a.online and b.online and kit.life == a.life and kit.serial == 1, "private slot ready")
	a.open_armory()
	_check(a.armory.devices.has(Gear.SMOKE), "room devices")
	_key(a, KEY_TAB)
	await _wait(3)
	await _capture("menu")
	var box := a.armory.device_button(Gear.SMOKE)
	box.position += (a.armory.size / 2.0).round()
	_tap(a, box)
	await _wait(24)
	_check(kit.kind == Gear.SMOKE and kit.slot.visible and b.equipment.kind == 0 and a.runner.credits == 350, "private smoke, paid once")
	_press_gear(true)
	await _wait(4)
	_check(kit.slot.preparing() and kit.view.trails.arc.size() > 0, "arc before release")
	await _capture("aim")
	_key(a, KEY_ESCAPE)
	_press_gear(false)
	await _wait(5)
	_check(kit.kind == Gear.SMOKE and not kit.slot.preparing() and not room.devices.flight.active(), "cancel")
	_press_gear(true)
	await _wait(3)
	_press_gear(false)
	await _wait(18)
	_check(kit.kind == 0 and not kit.slot.visible and kit.view.count() == 1 and b.equipment.view.count() == 1, "consumed and in flight")
	await _wait(116)
	var visible: Array = room.devices.flight.snapshot()
	_check(visible.size() == 1 and visible[0].op == Gear.FIELD, "server smoke")
	if visible.size():
		var p: Vector3 = visible[0].pos
		_check(kit.obscured(p - Vector3.RIGHT, p + Vector3.RIGHT) and b.equipment.obscured(p - Vector3.RIGHT, p + Vector3.RIGHT), "both clients block assist")
		await _capture("smoke")
	await _wait(730)
	_check(kit.view.count() == 0 and b.equipment.view.count() == 0, "expiry")
	for game: Run in [a, b, c]:
		if game:
			game.leave_match()
	await _wait()
	_check(room.members.is_empty(), "cleanup")
	a.begin_range()
	a.open_armory()
	_key(a, KEY_TAB)
	_key(a, KEY_1)
	await _wait(8)
	_check(kit.kind == Gear.SMOKE and kit.slot.visible, "range tab grants free kit")
	_press_gear(true)
	await _wait(2)
	_press_gear(false)
	await _wait(8)
	_check(kit.kind == Gear.SMOKE and a.range_session.drill.ordnance.active(), "repeatable practice")
	a._clear_round()
	_check(not kit.slot.visible and not kit.kind and not kit.view.active(), "practice does not leak")
	if not failed:
		print("PASS device_client, live clients, touch=", a.mobile)
	quit(int(failed))
