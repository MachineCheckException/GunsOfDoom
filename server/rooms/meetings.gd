extends SceneTree
## Three matches on the same live server. Launched by test_meetings.py.
const Seat = preload("res://server/rooms/meeting_runner.gd")
const Directory = preload("res://logic/room_directory.gd")
const Rules = Seat.Rules
const HOST := "127.0.0.1"
const PLANS := {
	"duel": [2, Rules.LONG_DUEL, Rules.SNIPERS],
	"odd": [3, Rules.TRIO, Rules.HEADS],
	"teams": [4, Rules.SNIPER_PAIRS, Rules.PAIRS],
}
var scenario := OS.get_environment("DUSK_TEST_GROUP")
var api := ""
var directory := Directory.new()
var layout := Seat.Layout.new()
var seats: Array[Seat] = []
var bridge := PackedStringArray()
var room_port := 0
var invitation := ""
var ticket := PackedByteArray()
var checks := 0
var failed := false

func _initialize() -> void:
	var http := OS.get_environment("DUSK_TEST_HTTP_PORT").to_int()
	if not PLANS.has(scenario) or http < 1024:
		printerr("FAIL use python3 server/rooms/test_meetings.py")
		quit(1)
		return
	api = "http://127.0.0.1:%d" % http
	bridge = OS.get_environment("DUSK_TEST_ROUTES").split(",", false)
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	root.add_child(layout)
	root.add_child(directory)
	directory.allocated.connect(_allocated)
	directory.refused.connect(func(reason): _check(false, "directory " + reason))
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok or failed:
		return
	failed = true
	printerr("MEETING FAIL ", scenario, " ", label)
	for seat in seats:
		printerr("seat ", seat.number, " phase=", seat.phase(), " slot=", seat._slot, " server_tick=",
				seat._server_tick, " fault=", seat.fault, " frames=", seat.frames, " shots=", seat.shots,
				" position=", seat.last.get("position"), " kills=", seat.last.get("kills"))
	quit(1)

func _until(done: Callable, label: String, seconds := 12) -> void:
	var deadline := Time.get_ticks_msec() + seconds * 1000
	while not failed and not done.call() and Time.get_ticks_msec() < deadline:
		for seat in seats:
			if not seat.fault.is_empty():
				_check(false, label + " " + seat.fault)
				return
		await physics_frame
	_check(done.call(), label)

func _allocated(code: String, host: String, port: int, proof: PackedByteArray) -> void:
	_check(host == HOST and proof.size() == 16 and (not room_port or room_port == port), "worker endpoint")
	if invitation.is_empty():
		room_port = port
		invitation = code
		if not bridge.is_empty():
			var file := FileAccess.open(OS.get_environment("DUSK_TEST_SELECTED"), FileAccess.WRITE)
			_check(file != null, "route file")
			file.store_string(str(port))
			file.close()
	_check(invitation == code, "different invitation")
	ticket = proof

func _add(seat: Seat = null) -> void:
	ticket = PackedByteArray()
	directory.open(api, invitation)
	await _until(func(): return ticket.size() == 16, "create or join", 15)
	if failed:
		return
	if not seat:
		seat = Seat.new()
	seat.layout = layout
	seat.number = seats.size()
	seat.port = room_port if bridge.is_empty() else bridge[seat.number].to_int()
	seat.nick = "Player%d" % (seat.number + 1)
	root.add_child(seat)
	seats.append(seat)
	_check(seat.join_friends(HOST, seat.port, seat.nick, ticket) == OK, "connect")
	await _until(func(): return seats.all(func(c):
		return c.phase() == Rules.LOBBY and c.room_state.players.size() == seats.size()), "shared lobby")
	_check(seat._member == seats.size(), "distinct member")

func _host() -> Seat:
	for seat in seats:
		if seat._member and seat._member == seat.room_state.get("host"):
			return seat
	return null

func _disconnect(index: int, number: int) -> void:
	var seat := seats[index]
	var other := seats[(index + 1) % seats.size()]
	var peer := seat._peer.get_unique_id()
	var slot := seat._slot
	var member := seat._member
	var before := seat.last
	var previous := seat.return_packet()
	var owner := _host() == seat
	var frames := seat.frames
	var net_loss := not bridge.is_empty() and number == 2
	var flag := OS.get_environment("DUSK_TEST_SELECTED") + ".stop-" + str(index)
	if net_loss:
		# Silence only this seat's two UDP directions until both ends
		# detect loss. Use the proof emitted by the real lost signal.
		seat.outage = true
		FileAccess.open(flag, FileAccess.WRITE).close()
		await _until(func(): return not seat.recovered.is_empty(), "client detected outage")
		seat.outage = false
		_check(seat.recovered == previous, "interrupted confirmation")
		previous = seat.recovered
	else:
		seat.leave(false)
	await _until(func(): return Rules.player(other.room_state, member).get("away", false), "server reserved seat")
	if net_loss:
		_check(DirAccess.remove_absolute(flag) == OK, "restore virtual link")
	_check(not owner or other.room_state.host == member, "host retained until reservation expires")
	var host: int = other.room_state.host
	for i in 28:
		await physics_frame
	_check(seat.resume_friends(HOST, seat.port, seat.nick, previous) == OK, "fresh socket")
	await _until(func(): return seat.frames > frames and seats.all(func(c):
		return c.phase() == Rules.LIVE and c.room_state.host == host and not Rules.player(c.room_state, member).away),
		"return to same live match")
	if failed:
		return
	_check(seat._peer.get_unique_id() != peer and seat.return_packet() != previous, "rotate proof and peer")
	_check(seat._member == member and seat._slot == slot and seat.room_state.round_id == number, "preserved identity")
	for key in ["life", "hp", "ammo", "kills", "deaths", "weapon", "credits"]:
		_check(seat.last[key] == before[key], "changed on return " + key)
	_check(seat.last.position.distance_to(before.position) < 0.1, "moved on return")
	print("RESUME ", scenario, " match=", number, " seat=", member, " host_returned=", owner,
			" udp_outage=", net_loss, " kills=", seat.last.kills, " deaths=", seat.last.deaths)

func _scored() -> bool:
	return seats.any(func(c): return c.last.get("kills", 0) > 0)

func _settled() -> bool:
	return seats.all(func(c):
		return c.last.hp > 0 and not c.last.reload_ticks and c.last.velocity.length() < 0.1)

func _result(seat: Seat) -> Array:
	var s := seat.room_state
	var summary := [s.round_id, s.reason, s.winner, s.red, s.yellow, Rules.scenario(s.rules)]
	var damage := 0
	var kills := 0
	for other in seats:
		var row := Rules.player(s, other._member)
		_check(row.name == other.nick and not row.left and not row.away, "full roster at finish")
		damage += row.damage
		kills += row.kills
		summary.append([row.id, row.slot, row.kills, row.deaths, row.assists, row.damage, row.get("progress", 0)])
	_check(s.players.size() == seats.size() and damage > 0 and kills > 0, "play without substitutes")
	_check(s.reason == Rules.LIMIT and s.winner >= 0, "match ended by scoring")
	if s.rules.mode == Rules.TEAMS:
		_check(maxi(s.red, s.yellow) == s.rules.limit and s.winner == int(s.yellow > s.red), "team score")
	else:
		var leader: Array = s.players.filter(func(p): return p.slot == s.winner)
		var key := "progress" if Rules.race_step(s.rules) else "kills"
		_check(leader.size() == 1 and leader[0][key] >= s.rules.limit, "individual winner")
	return summary

func _round(number: int, card: int) -> void:
	var host := _host()
	var swap := number == 2 and Rules.swap_sides(Rules.preset(card))
	var old_slot := Rules.player(host.room_state, host._member).slot as int
	if number == 3:
		_check(host.room_action("lobby"), "return to lobby")
		await _until(func(): return seats.all(func(c): return c.phase() == Rules.LOBBY), "mode change")
	if number != 2:
		var rules := Rules.preset(card)
		_check(host.room_action("config", rules), "select mode")
		await _until(func(): return seats.all(func(c): return c.room_state.rules == rules), "shared rules")
		layout.configure(Rules.arena(rules), false)
	for seat in seats:
		seat.reset_match()
		if seat != host:
			var vote := seat.room_action("again") if number == 2 else seat.room_action("ready", {"ready": true})
			_check(vote, "guest ready")
	await _until(func(): return host.room_state.can_start, "ready votes")
	_check(host.room_action("again" if number == 2 else "start"), "host starts")
	await _until(func(): return seats.all(func(c): return c.phase() == Rules.COUNTDOWN), "countdown")
	await _until(func(): return seats.all(func(c): return c.phase() == Rules.LIVE and c.frames >= 7), "new live snapshots")
	if failed:
		return
	for seat in seats:
		var s := seat.room_state
		_check(s.round_id == number and Rules.scenario(s.rules) == card, "round and mode")
		_check(s.red == 0 and s.yellow == 0 and seat.last.kills == 0, "new scoreboard")
	if swap:
		_check(abs(host._slot - old_slot) == Seat.Wire.TEAM_SIZE, "rematch exchanges sides")
	for seat in seats:
		seat.playing = true
	var start := Time.get_ticks_msec()
	await _until(_scored, "first elimination", 50)
	# Stop sending controls until every seat has respawned and no shot
	# is pending. A real hit during a disconnect would legitimately change HP.
	for seat in seats:
		seat.playing = false
	for tick in 35:
		await physics_frame
	await _until(_settled, "settle before loss")
	if failed:
		return
	var index := host.number if number == 2 else (host.number + 1) % seats.size()
	if number == 3:
		for seat in seats:
			if seat.last.kills:
				index = seat.number
				break
	await _disconnect(index, number)
	if failed:
		return
	for seat in seats:
		seat.playing = true
	await _until(func(): return seats.all(func(c): return c.phase() == Rules.RESULTS), "scoreboard", 322)
	if failed:
		return
	var result := _result(seats.front())
	var fired := 0
	var hits := 0
	for seat in seats:
		seat.playing = false
		fired += seat.shots
		hits += seat.hits
		_check(seat.distance >= 0.5 and seat.frames > 35 and seat.acknowledged, "movement and input ACK")
		_check(_result(seat) == result, "participants disagree on results")
	_check(fired > 0 and hits > 0, "weapon events")
	print("MATCH ", scenario, " ", JSON.stringify({"round": number, "mode": card, "winner": result[2],
			"red": result[3], "yellow": result[4], "shots": fired, "hits": hits,
			"seconds": (Time.get_ticks_msec() - start) / 1000.0, "stats": result.slice(6)}))

func _run() -> void:
	var plan: Array = PLANS[scenario]
	_check(bridge.is_empty() or bridge.size() == plan[0], "one route per client")
	for i in plan[0]:
		await _add()
		if failed:
			return
	for number in range(1, 4):
		await _round(number, plan[1] if number < 3 else plan[2])
		if failed:
			return
	for seat in seats:
		seat.leave()
	for i in 48:
		await physics_frame
	print("MEETING PASS ", scenario, " seats=", seats.size(), " matches=3 resumes=3 checks=", checks)
	quit()
