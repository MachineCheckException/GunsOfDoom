extends "res://server/rooms/meetings.gd"
## Exercise a complete co-op mission with two real invitation tickets. Both
## players only see server snapshots. They never write the authoritative world.
const Mission = preload("res://logic/mission_match.gd")
const Sluice = Mission.Deck
var tracks := [PackedVector2Array(), PackedVector2Array()]
var lives := [0, 0]
var driving := false
var pause_seen := false
var controls_seen := 0

func _initialize() -> void:
	var http := OS.get_environment("DUSK_TEST_HTTP_PORT").to_int()
	if http < 1024:
		printerr("FAIL use python3 server/rooms/test_mission.py")
		quit(1)
		return
	scenario = "mission"
	api = "http://127.0.0.1:%d" % http
	root.add_child(layout)
	root.add_child(directory)
	directory.allocated.connect(_allocated)
	directory.refused.connect(func(reason): _check(false, "directory " + reason))
	_run.call_deferred()

func _path(seat: Seat) -> void:
	var line := PackedVector2Array()
	var lane := -1 if seat._slot == 0 else 1
	if seat.room_state.objective.stage != Mission.Stage.EXIT:
		line.append_array([Vector2(-16, 0), Vector2(-12, 0), Vector2(-12, -4.5), Vector2(-9.5, -4.5)])
		if seat._slot == 0:
			line.append(Vector2(-9.5, -9.5))
		line.append_array([Vector2(-8.5, -4.5), Vector2(-8.5, 3), Vector2(1.4, 3)])
		if lane < 0:
			line.append(Vector2(1.4, -4.0))
		line.append(Vector2(3, 7.25 * lane))
	else:
		line.append_array([Vector2(6.6, 2.4 * lane), Vector2(6.6, -2.25), Vector2(11.25, -2.25),
				Vector2(11.25, 2.4), Vector2(16.5, 2.4), Vector2(20, 3.5 + lane * .55)])
	tracks[seat.number] = line
	lives[seat.number] = seat.last.life

func _drive(seat: Seat) -> void:
	if not seat._member or seat.phase() != Rules.LIVE or seat.last.is_empty() or seat.last.hp <= 0:
		return
	var state: Dictionary = seat.room_state.objective
	if state.frozen:
		seat.hold(false)
		return
	if lives[seat.number] != seat.last.life:
		_path(seat)
	var cmd := Seat.Command.new()
	var path: PackedVector2Array = tracks[seat.number]
	seat.body.position = seat.last.position
	seat.body.weapon = seat.last.weapon
	cmd.reload = seat.last.ammo == 0 and not seat.last.reload_ticks
	var enemy := seat._visible()
	var here := Vector2(seat.last.position.x, seat.last.position.z)
	while not path.is_empty() and path[0].distance_to(here) < .24:
		path.remove_at(0)
	if not enemy.is_empty():
		var offset: Vector3 = enemy.position - seat.last.position
		var flat := Vector2(offset.x, offset.z)
		seat.body.yaw = flat.angle()
		seat.body.pitch = atan2(offset.y, flat.length())
		cmd.aim = true
		cmd.shoot = not cmd.reload
	elif not path.is_empty():
		var diff := path[0] - here
		seat.body.yaw = diff.angle()
		seat.body.pitch = 0.0
		cmd.move.x = minf(1, diff.length() * 1.2)
		cmd.sprint = diff.length() > 1.6
	var pressed: bool = path.is_empty() and enemy.is_empty() and state.stage == Mission.Stage.RELAY
	seat.hold(pressed)
	if pressed:
		controls_seen |= 1 << seat.number
	seat.submit(cmd, seat.body)

func _physics_process(_dt: float) -> bool:
	for seat in seats:
		if seat.phase() == Rules.LIVE and seat.room_state.get("objective", {}).get("title", "") == "Пауза":
			pause_seen = true
		if driving:
			_drive(seat)
	return false

func _launch(again := false) -> void:
	var host := _host()
	for seat in seats:
		seat.reset_match()
		if seat != host:
			var vote := seat.room_action("again") if again else seat.room_action("ready", {"ready": true})
			_check(vote, "guest ready")
	await _until(func(): return host.room_state.can_start, "ready votes")
	_check(host.room_action("again" if again else "start"), "host starts")
	await _until(func(): return seats.all(func(c):
		return c.phase() == Rules.LIVE and c.frames >= 7 and c.room_state.has("objective")), "launch")
	for seat in seats:
		_check(seat._team == 0 and seat.room_state.objective.marks == [Sluice.FUSE], "fresh fuse")
		_check(seat.last.weapon == 1 and seat.last.hp == 100, "initial loadout")

func _run() -> void:
	for i in 2:
		await _add()
		if failed:
			return
	var rules := Rules.preset(Rules.MISSION)
	_check(_host().room_action("config", rules), "select mission")
	await _until(func(): return seats.all(func(c): return c.room_state.rules == rules), "shared mission")
	layout.configure(Rules.arena(rules), false)
	await _launch()
	if failed:
		return
	driving = true
	await _until(func(): return seats.all(func(c):
		return c.phase() == Rules.LIVE and c.room_state.objective.stage == Mission.Stage.EXIT), "activate relay", 65)
	driving = false
	if failed:
		return
	_check(controls_seen == 3, "both clients sent HOLD")
	for seat in seats:
		seat.hold(false)
	for i in 35:
		await physics_frame
	await _until(_settled, "settle before loss")
	await _disconnect(0, 1)
	if failed:
		return
	_check(pause_seen, "partner sees connection pause")
	for seat in seats:
		_check(seat.room_state.objective.marks == [Sluice.PAD], "checkpoint after resume")
		_path(seat)
	driving = true
	await _until(func(): return seats.all(func(c): return c.phase() == Rules.RESULTS), "extraction", 65)
	driving = false
	if failed:
		return
	var kills := 0
	for row in seats[0].room_state.players:
		kills += row.kills
	for seat in seats:
		var result := seat.room_state
		_check(result.winner == 0 and result.objective.reason == seats[0].room_state.objective.reason,
				"shared result")
		_check(seat.acknowledged and seat.distance > 10, "real movement")
	_check(kills > 0 and seats[0].hits + seats[1].hits > 0, "combat against guards")
	await _launch(true)
	if failed:
		return
	seats[0].leave()
	var partner := seats[1]
	await _until(func(): return partner.phase() == Rules.RESULTS, "teammate cancellation")
	_check(partner.room_state.winner == -1 and partner.room_state.reason == Rules.LEFT, "cancelled fairly")
	partner.leave()
	for i in 48:
		await physics_frame
	if not failed:
		print("MISSION PASS clients=2 kills=",kills," checkpoint=1 resume=1 cancelled=1 checks=",checks)
	quit(1 if failed else 0)
