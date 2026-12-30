extends "res://tests/team_drill.gd"
## Cargo moves only with an attacker physically within two metres.
var delivered := 0
var checkpoints := 0
var longest := 0
var defended := 0
var escorts := 0

func _leg(team: int) -> void:
	var squad := _spawn(team, 3)
	var path: Array[Vector3] = goals.route.duplicate()
	if team:
		path.reverse()
	var cargo := path[0]
	var leg := 1
	var stalled := 0
	var peak := 0
	var engaged := false
	var stage := 0
	_check(tactics.payload(team, cargo, false) == 3, "missing defenders")
	_check(tactics.payload(-1, cargo, true) == 0 and tactics.payload(team, Vector3.INF, true) == 0, "invalid target")
	for i in 8400:
		if i % 35 == 0:
			_check(tactics.payload(team, cargo, true) == 3, "missing attackers")
		_tick()
		var present := false
		for f in squad:
			if f.body.position.distance_squared_to(cargo) <= 4.0:
				present = true
				break
		if not present:
			if engaged:
				stalled += 1
				longest = maxi(longest, stalled)
				peak = maxi(peak, stalled)
			if stalled >= 350:
				break
			continue
		engaged = true
		stalled = 0
		cargo = cargo.move_toward(path[leg], 1.8 * DT)
		if cargo == path[leg]:
			leg += 1
			while stage < 3 and (leg - 1) * 3 >= (stage + 1) * (path.size() - 1):
				checkpoints += 1
				stage += 1
			if leg == path.size():
				delivered += 1
				break
	if leg != path.size() or peak >= 210:
		for f in squad:
			var brain := room._brains[f.slot]
			print("DELAY slot=",f.slot," at=",f.body.position," role=",brain.task.role," target=",brain.task.point,
					" steer=",brain._pilot.steering_point)
		_check(false, "team=%d cargo=%s step=%d/%d pause=%d" % [team,cargo,leg,path.size(),peak])
	print("CARGO arena=",arena," team=",team," markers=",stage," longest=",peak)
	for f in squad:
		room._detach_fighter(f)
		f.body.free()

func _battle() -> void:
	_spawn(0, 3)
	_spawn(1, 3)
	var cargo: Vector3 = goals.center
	for i in 2100:
		if i % 35 == 0:
			tactics.payload(0, cargo, true)
			tactics.payload(1, cargo, false)
		_tick()
		var contact := 0
		for f: Room.Fighter in room.fighters.values():
			if f.body.hp > 0 and f.body.position.distance_squared_to(cargo) <= 4.0:
				contact |= 1 << f.team
		if contact == 1:
			escorts += 1
			cargo = tactics._ahead(cargo, 1.8 * DT)
		if contact & 2:
			defended += 1
		if cargo.distance_squared_to(goals.yellow) < 0.01:
			break
	_check(room.scores[0] + room.scores[1] > 0, "teams did not engage at cargo")

func _exercise() -> void:
	_leg(0)
	_leg(1)
	if arena in [Board.MALL, Board.SITE_B, Board.FACTORY]:
		_battle()
	if trial == maps.size() - 1:
		_check(defended > 0 and escorts > 0, "missing escort or interception")

func _result() -> String:
	return "PAYLOAD trips=%d gates=%d longest_pause_ticks=%d defended=%d moved=%d" % [
			delivered, checkpoints, longest, defended, escorts]
