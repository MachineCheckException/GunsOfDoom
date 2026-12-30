extends "res://tests/royale_match.gd"
## One observer stands still with the starting pistol. Every other seat plays
## the match via TeamBrain, including navigation, pickup, combat and death.
var _shots := 0
var _equipped := 0
var _kills := 0
var _falls := 0
var _stage := 0
var _runs := 0
var _routes := {}
var _elapsed := 0
var _all := "--all" in OS.get_cmdline_user_args()

func _event(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Room.Wire.Kind.SHOT:
		_shots += 1

func _battle(count: int, seed_value: int) -> void:
	_start(count, 1, seed_value)
	var found := {}
	var moved := {}
	var exits := {}
	var start := room.tick
	var previous := _shots
	var last := 0
	var max_second := 0
	_routes[mode._route] = true
	while room.phase == Rules.LIVE and room.tick - start < Zone.DURATION + Zone.HZ:
		_advance()
		last = maxi(last, mode.zone.stage)
		for f in room.fighters.values():
			if not f.bot:
				continue
			if f.body.in_slot(Room.Ballistics.Slot.PRIMARY):
				found[f.slot] = true
			if f.body.position.distance_to(Zone.LANDINGS[f.last_spawn][0]) > 4:
				moved[f.slot] = true
			if f.eliminated:
				if not exits.has(f.slot):
					if f.body.position.y < -8:
						_falls += 1
					exits[f.slot] = true
				_check(f.deaths == 1 and not f.respawn, "bot respawn")
		if room.phase == Rules.LIVE and (room.tick - start) % Zone.HZ == 0:
			var view := _state()
			max_second = maxi(max_second, 120 - view.seconds)
			_check(view.players.size() == count and view.red >= 2, "invalid live population")
	_check(room.phase == Rules.RESULTS, "no conclusion")
	var final := _state()
	var total := 0
	var dead := 0
	for row: Dictionary in final.players:
		total += row.kills
		dead += row.deaths
		_check(row.deaths <= 1, "more than one life")
	_check(dead == count - int(final.winner >= 0), "death count")
	_check(found.size() == count - 1, "bot did not collect weapon")
	_check(moved.size() >= count - 2, "stayed at spawn")
	_check(_shots > previous and total > 0, "no bot combat")
	print("ROYALE BATTLE seats=",count," route=",mode._route," pickups=",found.size()," moved=",moved.size(),
			" shots=",_shots - previous," kills=",total," winner=",final.winner," stage=",last," seconds=",max_second)
	_equipped += found.size()
	_kills += total
	_stage = maxi(_stage, last)
	_elapsed += room.tick - start
	_runs += 1

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	step += 1
	if step == 1:
		room.outgoing.connect(_event)
	var count := 12 if _all else 2
	if step <= count:
		_battle(6 + ((step - 1) * 6) % 7, 15310 + step * 547)
		return false
	_check(_falls == 0, "off-map fall")
	if not failures:
		print("PASS ROYALE BATTLES matches=",_runs," routes=",_routes.size()," max_stage=",_stage,
				" pickups=",_equipped," shots=",_shots," kills=",_kills," ticks=",_elapsed)
	quit(1 if failures else 0)
	return false
