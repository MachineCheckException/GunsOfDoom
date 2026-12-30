extends "res://tests/barrier_client.gd"
## A private 1v1 on an ephemeral loopback socket. Only the starting positions
## are staged. Shots, shopping, recovery and health all cross the real link.
const MED := Gear.MEDKIT
const Device = preload("res://logic/device_wire.gd")
var reports: Array[Dictionary] = []
var hits := 0

func _client_room() -> void:
	var space := _space()
	space.add_child(server)
	finder.free()
	PORT = 0
	for i in 8:
		var temp := PacketPeerUDP.new()
		if temp.bind(0, HOST) != OK:
			continue
		var port := temp.get_local_port()
		temp.close()
		if port > 1024 and port not in [31819, 31820, 31821] and server.listen(HOST, port) == OK:
			PORT = port
			break
	_check(PORT != 0, "ephemeral bind")
	a = _client(true)
	b = _client()
	a.arena.device_received.connect(func(data: Dictionary):
		if data.op == Device.SLOT:
			reports.append(data))
	await _wait(5)
	await _enter(a, "Пламя")
	await _enter(b, "Стриж")

func _fire_button(client: Run, down: bool) -> void:
	var press: InputEvent
	if client.mobile:
		press = InputEventScreenTouch.new()
		press.position = client.touch.fire
		press.index = 4
	else:
		press = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = down
	client._input(press)

func _shoot(client: Run) -> void:
	_fire_button(client, true)
	await _wait(2)
	_fire_button(client, false)
	await _wait(23)

func _tap_kit() -> void:
	_press_gear(true)
	await _wait(3)
	_check(a.equipment.slot.preparing() and a.equipment.view.trails.arc.is_empty(), "no arc for treatment")
	_press_gear(false)
	await _wait(12)

func _active() -> void:
	_check(not a.equipment.kind and a.equipment.slot.kind == MED, "spent, still shows progress")
	_check(a.equipment.slot.visible and not a.equipment.slot.usable and a.equipment.slot.progress > 0, "timer")
	_check(a.equipment.blocks_trigger() and not a.runner.can_fire(), "local lock")
	_check(not b.equipment.kind and not b.equipment.slot.visible and not b.runner.medkit_until, "private timer")

func _network() -> void:
	var room := server.party
	var rules := Rules.defaults()
	rules.size = 1
	rules.bots = false
	rules.arena = Layout.LAB
	rules.cash = 400
	rules.devices = true
	a.arena.room_action("config", rules)
	await _wait()
	await _ready_both()
	var f := room.fighters[a.arena._peer.get_unique_id()]
	_stage(a, AT, -.20, PI)
	_stage(b, AT + Vector3.LEFT * 2.1, -.20, 0)
	await _wait(18)
	await _choose(MED)
	_check(a.runner.credits == 325 and a.runner.hp == 100 and b.runner.credits == 400, "purchase")
	await _tap_kit()
	_check(a.equipment.kind == MED and a.note == "Здоровье полное", "no charge wasted")
	for i in 5:
		var hp := a.runner.hp
		await _shoot(b)
		_check(a.runner.hp < hp and a.runner.hp == f.body.hp and a.runner.hp > 0, "real pistol hit")
		hits += 1
	var before := a.runner.hp
	_check(before < 65, "wound deep enough for 35 HP")
	_press_gear(true)
	await _wait(4)
	_key(a, KEY_ESCAPE)
	_press_gear(false)
	await _wait(6)
	_check(a.equipment.kind == MED and not f.body.medkit_until, "cancelled before release")
	await _tap_kit()
	_active()
	var deadline := f.body.medkit_until
	var ammo := f.body.ammo()
	_fire_button(a, true)
	await _wait(7)
	_fire_button(a, false)
	_check(f.body.ammo() == ammo and a.runner.ammo() == ammo and b.runner.hp == 100, "no local or remote shot")
	reports.clear()
	await _return(a)
	_active()
	_check(reports.size() == 1 and reports[0].reason == Device.HEALING and reports[0].ticks < 140, "resumed private clock")
	_check(f.body.medkit_until == deadline and a.equipment.slot.progress > .4, "no restart")
	_check(a.hud._status_lines()[0].begins_with("Лечение"), "treatment instead of lobby help")
	await _capture("return")
	await _wait(maxi(1, deadline - room.tick - 2))
	_check(f.body.hp == before and not f.body.can_fire(), "no early grant")
	await _wait(16)
	_check(a.runner.hp == before + 35 and a.runner.hp == f.body.hp, "healed once")
	_check(not a.equipment.kind and not a.equipment.slot.visible and a.runner.can_fire(), "completed")
	_check(a.arena.buy_weapon(Run.Ballistics.LIGHT_SHIELD), "shield request")
	await _wait(23)
	_check(a.runner.armor == 25 and f.body.armor == 25, "shield")
	await _choose(MED)
	await _tap_kit()
	_active()
	await _shoot(b)
	hits += 1
	_check(a.runner.armor < 25 and a.runner.hp == before + 35, "shield-only hit")
	_check(a.runner.can_fire() and not a.equipment.kind and not a.equipment.slot.visible, "no refund")
	_check(reports.back().reason == Device.INTERRUPTED and a.note == "Лечение прервано", "cancel receipt")
	await _capture("interrupted")
	await _shoot(a)
	_check(f.body.ammo() == ammo - 1 and b.runner.hp < 100, "shoot after interruption")
	await _wait(135)
	_check(a.runner.hp == before + 35 and a.runner.credits == 175, "no delayed health or refund")
	await _leave()

func _practice() -> void:
	a.begin_range()
	await _wait(3)
	await _choose(MED)
	_check(a.runner.hp == 65 and a.note.contains("учебное ранение"), "range drill")
	await _capture("training")
	await _tap_kit()
	_active()
	var before := a.runner.ammo()
	await _shoot(a)
	_check(a.runner.ammo() == before and a.runner.hp == 65, "no practice shot")
	a.change_mode(Run.Mode.PAUSE)
	var time := a.ticks
	await _wait(15)
	_check(time == a.ticks and not a.equipment.slot.visible, "pause only in the range")
	a.change_mode(Run.Mode.PLAY)
	await _wait(112)
	_check(a.runner.hp == 100 and not a.equipment.kind and not a.equipment.slot.visible, "practice finish")
	await _choose(MED)
	await _tap_kit()
	a.reset()
	await _wait(4)
	_check(a.runner.hp == 100 and a.runner.can_fire() and not a.equipment.slot.visible, "restart cleared treatment")
	await _choose(MED)
	_check(a.runner.hp == 65, "second drill")
	a._stop_range()
	_check(not a.range_session.active and a.runner.hp == 100 and not a.equipment.kind and not a.note_time,
			"leave restores health and dismisses training hint")
	a.begin_range()
	await _wait(145)
	_check(a.runner.hp == 100 and not a.runner.medkit_until and not a.equipment.slot.visible, "nothing leaked")
	a._clear_round()

func _run() -> void:
	await _client_room()
	await _network()
	await _practice()
	if not failed:
		print("PASS MEDKIT CLIENT hits=", hits, " resume=1 touch=", a.mobile)
	quit(int(failed))
