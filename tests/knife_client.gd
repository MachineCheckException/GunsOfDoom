extends "res://tests/barrier_client.gd"
## Two independent ENet clients compete for the same replica after a reconnect.
func _take(game: Run) -> void:
	if game.mobile:
		_tap(game, game.action.button)
	else:
		_key(game, KEY_E)

func _run() -> void:
	await _client_room()
	var r := Rules.defaults()
	r.arena = Layout.LAB
	r.bots = false
	r.size = 1
	r.cash = 400
	r.devices = true
	a.arena.room_action("config", r)
	await _wait()
	await _ready_both()
	var room := server.party
	var flight := room.devices.flight
	_stage(a, AT, -1.05, 0)
	_stage(b, AT + Vector3.RIGHT * 4, 0)
	await _wait(24)
	await _choose(Gear.KNIFE)
	_press_gear(true)
	await _wait(4)
	_check(a.equipment.slot.preparing() and a.equipment.view.trails.arc.size() > 1, "throw preview")
	await _capture("throw")
	await _release()
	var id := flight.outstanding_knife(a.local_slot)
	_check(id and not a.equipment.kind and a.runner.credits == 350, "charged once")
	_check(a.equipment.view.outstanding_knife(a.local_slot) == id and b.equipment.view.outstanding_knife(a.local_slot) == id, "one shared replica")
	await _return(b)
	_check(b.equipment.view.outstanding_knife(a.local_slot) == id and flight.count() == 1, "restored item after rejoin")
	var point: Vector3 = flight.snapshot()[0].pos
	_stage(a, point + Vector3.LEFT * .85, -1.05, 0)
	_stage(b, point + Vector3.RIGHT * .85, -1.05)
	await _wait(24)
	for game: Run in [a, b]:
		_check(game.action.visible and game.action.kind == &"knife" and game.action.item == id, "same item in reach")
	await _capture("collect")
	_take(b)
	_take(a)
	await _wait(18)
	var count := int(a.equipment.kind == Gear.KNIFE) + int(b.equipment.kind == Gear.KNIFE)
	_check(count == 1 and not flight.count(), "one winner")
	_check(not a.equipment.view.count() and not b.equipment.view.count(), "despawn delivered to both")
	_check(a.runner.credits == 350 and b.runner.credits == 400, "pickup costs nothing")
	var winner: Run = a if a.equipment.kind else b
	await _return(winner)
	_check(winner.equipment.kind == Gear.KNIFE and not flight.count(), "ownership survives recovery")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS knife_client ENet throw, shared pickup, contest, two returns, touch=", a.mobile)
	quit(int(failed))
