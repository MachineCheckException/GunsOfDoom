extends "res://tests/barrier_client.gd"
## Two independent clients in survival. Rejoin during arming, then let a
## real wave member trigger the deployed mine while an ally stands on it.
func _armed(expect: bool) -> void:
	for game: Run in [a,b]:
		var row := game.equipment.field._live.values()[0] as Field.Device
		_check(row.model.armed == expect and row.model.is_processing() != expect,"arming light")

func _run() -> void:
	await _client_room()
	await _card(a,Rules.SURVIVAL)
	await _ready_both()
	var room := server.party
	await _choose(Gear.MINE)
	_check(a.runner.credits == 50 and Gear.BARRIER in a.armory.devices,"mine price and barrier in co-op")
	await _hold(false)
	await _release()
	_check(a.equipment.kind == Gear.MINE and not room.devices.field.active(),"no spawn trapping")
	_stage(a,AT,-.8)
	await _wait(26)
	await _hold(true,"mine_preview")
	await _release()
	_check_rows(Gear.MINE,20)
	_armed(false)
	_check(not a.equipment.kind,"slot consumed")
	await _capture("arming")
	await _return(b)
	_check_rows(Gear.MINE,20)
	await _wait(40)
	_armed(true)
	var place: Vector3 = room.devices.field.snapshot(0)[0].pos
	_check(place.distance_to(AT+Vector3.LEFT*Field.OFFSET) < .01,"server footprint")
	await _capture("armed")
	_stage(b,place+Vector3.RIGHT*.7,-.8)
	await _wait(14)
	_check_rows(Gear.MINE,20)
	_check(a.runner.hp == 100 and b.runner.hp == 100,"safe for allies")
	var mode = room.variant
	mode._until = room.tick+2
	await _wait(10)
	var bot = room._active_bot(Server.Wire.TEAM_SIZE)
	_check(bot and bot.bot and not mode.buying,"first wave")
	bot.body.reset(place+Vector3.LEFT*.55)
	bot.body.hp = 42
	await _wait(5)
	await _capture("blast")
	await _wait(13)
	_check(mode.defeated == 1 and a.kills == 1 and b.kills == 0,"owner gets kill")
	for game: Run in [a,b]:
		_check(not game.equipment.field.active() and game.runner.hp == 100,"single explosion, allied safety")
		_check(game.trace(place+Vector3.UP,place+Vector3.UP*.03).is_empty(),"no stale collision")
	await _leave()
	if not failed:
		print("PASS mine_client, two allies, hold, spawn rejection, reconnect, armed wave kill, touch=",a.mobile)
	quit(int(failed))
