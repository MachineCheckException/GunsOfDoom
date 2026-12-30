extends "res://tests/party_client.gd"
const Wire = preload("res://logic/net_wire.gd")
const Gear = preload("res://logic/ordnance.gd")
const Zones = preload("res://logic/hit_zones.gd")

func _strike(killer: Run, victim: Run, power: int, zone: int) -> void:
	var room := server.party
	var shooter := room.fighters[killer.arena._peer.get_unique_id()]
	var enemy := room.fighters[victim.arena._peer.get_unique_id()]
	var start := shooter.body.eye()
	room._broadcast(Wire.shot(shooter.slot, start, PackedVector3Array([enemy.body.eye()]), shooter.body.weapon))
	room._apply_hit(shooter, enemy, power, zone, start)

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	c = _client()
	await _wait(5)
	await _enter(a, "Пламя")
	await _enter(b, "Стриж")
	await _enter(c, "Беркут")
	var config := Rules.defaults()
	config.bots = false
	config.friendly_fire = true
	config.devices = true
	a.arena.room_action("config", config)
	await _wait()
	await _lobby(b, "primary")
	await _lobby(c, "primary")
	await _lobby(a, "primary")
	await _wait(226)
	var room := server.party
	_check(a.online and room.friendly_fire and room.fighters.size() == 3, "teams without bots")
	var actor := room.fighters[a.arena._peer.get_unique_id()]
	var report := a.review
	# The two spawns are farther apart than a pistol round can travel.
	var rival := room.fighters[b.arena._peer.get_unique_id()]
	rival.body.position = actor.body.position + Vector3(3, 0, 0)
	actor.body.armor = 25
	_strike(a, b, 33, Zones.BODY)
	_strike(b, a, 18, Zones.LEGS)
	_strike(b, a, 223, Zones.HEAD)
	await _wait(11)
	_check(report.confirmed and a.runner.hp == 0 and not report.friendly and not report.fall, "killed by rival")
	_check(report.taken == 125 and report.dealt == 33, "actual absorbed and lethal damage, no overkill")
	_check(report.weapon == Wire.Ballistics.PISTOL and report.zone == Zones.HEAD and report.distance > 0, "shot details")
	_check(report.name == "Стриж" and report.budget(a) == 150 and a.runner.credits == 0, "predicted credits")
	await _capture("enemy")
	await _wait(178)
	_check(a.runner.hp == 100 and not report.confirmed and report.taken == 0 and report.dealt == 0, "new life clears review")
	_check(a.runner.credits == 150, "predicted income matches server")
	actor.body.credits = 235
	_strike(c, a, 118, Zones.BODY)
	await _wait(11)
	_check(report.friendly and not report.fall and report.name == "Беркут", "friendly fire attribution")
	_check(report.weapon == Wire.Ballistics.PISTOL and report.budget(a) == 235, "no invented credit for friendly fire")
	_check(c.review.dealt == 0 and c.frag_label.is_empty() and c.kills == 0 and c.income_ticks == 0, "no positive feedback for team kill")
	_check(c.highlights._rows[0].friendly and c.highlights._rows[0].mine and b.highlights._rows[0].friendly, "public cause, not a fall")
	await _capture("friendly")
	await _wait(178)
	_check(a.runner.credits == 235 and not report.confirmed, "same balance after friendly fire")
	room._die(actor, null)
	await _wait(8)
	_check(report.fall and not report.friendly and report.distance == -1 and report.weapon == 0, "fall has no weapon or distance")
	_check(report.budget(a) == 235 and report.taken == 0, "fall has no bonus or fake damage")
	await _capture("fall")
	_check(not a.spectator.active and a.runner.camera.current, "ordinary respawn does not reveal other cameras")
	var before := actor.kills
	for kind in [Gear.HAMMER, Gear.FRAG, Gear.FIRE]:
		await _wait(183)
		_check(not report.confirmed and not report.accidental, "fresh life")
		actor.body.hp = 5
		room.devices.gather()
		if kind == Gear.HAMMER:
			var origin := actor.body.position + Vector3.UP * .55
			_check(room.devices.flight.launch(kind, actor.slot, origin, Vector3.DOWN, actor.team) > 0, "self blast")
		else:
			room.devices._impact(actor.slot, actor.slot, 60, 0, actor.body.position, kind, 1)
		await _wait(15)
		_check(report.confirmed and report.accidental and not report.fall and not report.friendly, "own damage")
		_check(report.weapon == kind and report.distance == -1 and report.budget(a) == 235, "self cause and budget")
		_check(actor.kills == before and a.highlights._rows[0].attacker == -1 and b.highlights._rows[0].weapon == kind, "no killer credit")
		await _capture("self%d" % kind)
	a.leave_match()
	b.leave_match()
	c.leave_match()
	await _wait()
	_check(not report.confirmed and report.taken == 0 and report.name == "", "leave clears review")
	if not failed:
		print("PASS death cause, FF, fall, three own blasts, real shield damage, attribution, respawn budget, touch=", a.mobile)
	quit(int(failed))
