extends "res://tests/short_modes.gd"
## Turn the host into a sixth bot without unlocking a public bot-only lobby.
var shots := 0
var hits := 0
var splash := 0
var longest := 0

func _record(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT:
		shots += 1
	elif data[0] == Wire.Kind.HURT:
		if data[1] == data[2]:
			splash += 1
		else:
			hits += 1

func _angles() -> void:
	var pilot := preload("res://logic/team_brain.gd").SquadPilot.new()
	var offset := Vector3(18.0, -0.55, 0)
	var strafe := Vector3(0, 0, 4)
	var lead := -1.0
	for level in 3:
		pilot.skill = level
		var next := pilot.flight_angles(Guns.BOLT, offset, strafe)
		check(next.x > lead and next.x >= 0.0, "observed horizontal lead increases with skill")
		lead = next.x
		var arc := pilot.flight_angles(Guns.HAMMER, offset, Vector3.ZERO)
		var flight := preload("res://logic/ordnance.gd")
		var velocity := Vector3(cos(arc.y), sin(arc.y), 0) * flight.HAMMER_SPEED
		var point := flight.displacement(Guns.HAMMER, velocity, offset.x / velocity.x)
		check(point.distance_to(offset) < 0.001 and arc.y > 0.0, "arc clears gravity drop")
		check(pilot.flight_angles(Guns.BOLT, offset, Vector3.ZERO).x == 0.0, "no lead while still")

func _run() -> void:
	_angles()
	room.outgoing.connect(_record)
	var count := 12 if "--extended" in OS.get_cmdline_user_args() else 2
	var kills := 0
	for game in count:
		room._rng.seed = 3001 + game
		for i in room._brains.size():
			room._brains[i]._pilot._rng.seed = 940328 + game * 100 + i
		begin(Rules.preset(Rules.BARRAGE), 1)
		room._replace(room.fighters[1],-1000)
		var before := shots
		for step in 181 * 70:
			room.tick += 1
			room.step(DT)
			if room.phase != Rules.LIVE:
				break
		var best := 0
		var total := 0
		for f in room._results:
			best = maxi(best, f.kills)
			total += f.kills
		kills += total
		longest = maxi(longest, room.tick-room.start_tick)
		check(room.phase == Rules.RESULTS and shots > before and best == 6, "winner reaches the limit")
		print("BARRAGE ", game, " elapsed=", (room.tick-room.start_tick)/70, " best=", best, " kills=", total, " shots=", shots-before)
	if not failed:
		print("PASS barrage_bots games=", count, " shots=", shots, " enemy contacts=", hits, " owner=", splash, " kills=", kills, " longest=", longest/70)
	quit(int(failed))
