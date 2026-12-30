extends SceneTree
## Clocks supplied by the test exercise the 20-second boundary without sleeps.
const Match = preload("res://logic/party_match.gd")
const Rules = Match.Rules
const Packet = preload("res://logic/party_wire.gd")
const Guns = Match.Ballistics
const DT := 1.0 / Match.Wire.HZ
var room := Match.new()
var checks := 0
var failed := false

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL reservations ", why)
		failed = true

func _initialize() -> void:
	root.add_child(room)
	_run.call_deferred()

func _run() -> void:
	var events: Array[String] = []
	room.disconnected_member.connect(func(code): events.append(code))
	var setup := Rules.defaults()
	setup.size = 1
	setup.bots = false
	setup.cash = 400
	room.admit(100, "А")
	room.act(100, "config", setup)
	room.admit(101, "Б")
	var removed := room.suspend(101, 1000)
	check(room.members.size() == 2 and room.admit(102, "Б") == 0, "name cannot reclaim a seat")
	check(room.act(100, "start", {}) != "", "wait in lobby")
	check(room.reclaim(removed, 102, 4000), "3 second return")
	check(not room.reclaim(removed, 101, 4001), "one connection")
	room.act(102, "ready", {"ready": true})
	room.act(100, "start", {})
	removed = room.suspend(100, 5000)
	check(room.host == 1 and room.members[removed].away, "countdown keeps reserved host")
	room.tick = room.start_tick
	room.step(DT)
	var a: Match.Fighter = room.fighters[removed]
	check(not a.bot and a.body.hp == 100 and room.state().players.size() == 2, "disconnected during countdown")
	var snapshot := Packet.state(Packet.packets(room.state())[0], 2)
	check(Rules.player(snapshot, 1).away and not Rules.player(snapshot, 2).away, "visible presence")
	check(room.reclaim(removed, 103, 17000) and room.host == 1 and room.members[103].ready, "12 second return restores host")
	check(room.buy(a, Match.Wire.buy(a.life, 1)), "purchase")
	a.body.select(1, null)
	a.body.magazines[0] = 9
	a.body.hp = 42
	a.kills = 4
	a.assists = 3
	a.held_aim = true
	a.body.velocity = Vector3(3, -1.5, 6)
	var life := a.life
	a.queue.append({"seq": 25, "seen": 123, "cmd": Match.Command.new()})
	removed = room.suspend(103, 18000)
	check(a.id == removed and a.queue.is_empty() and not a.held_aim and a.body.velocity == Vector3(0, -1.5, 0), "stop controls")
	check(room.reclaim(removed, 104, 37999) and room.fighters[104] == a and a.life == life, "same fighter")
	check(a.body.ammo() == 9 and a.body.credits == 250 and a.body.hp == 42 and a.kills == 4 and a.assists == 3, "retained state")
	check(a.ack == 0 and a.received == 0 and not room.fighters.has(103), "discard old inputs")
	removed = room.suspend(104, 38000)
	room._die(a, room.fighters[102])
	check(a.deaths == 1 and a.body.hp == 0, "body remains vulnerable")
	room._spawn(a)
	var after := a.body.credits
	check(room.reclaim(removed, 105, 41000) and a.life > life and a.body.credits == after and a.body.weapon == Guns.PISTOL, "single respawn payout")
	removed = room.suspend(105, 42000)
	room._finish(Rules.TIME, room._leader())
	check(room.reclaim(removed, 106, 46000) and room.state().phase == Rules.RESULTS, "return to results")
	check(Rules.player(room.state(), 1).deaths == 1 and not Rules.player(room.state(), 1).away, "frozen stats, fresh presence")
	removed = room.suspend(106, 47000)
	room.expire_reservations(66999)
	check(room.host == 1 and room.members.has(removed), "19.999 seconds still reserved")
	check(not room.reclaim(removed, 107, 67000), "exact expiry")
	room.expire_reservations(67000)
	check(room.host == 2 and room.members[102].ready, "guest becomes host exactly at expiry")
	room.expire_reservations(72000)
	check(room.members.size() == 1 and Rules.player(room.state(), 1).left, "25 second absence")
	room.suspend(102, 75000)
	room.expire_reservations(96000)
	check(room.members.is_empty() and room.reservations.is_empty() and room.rules == Rules.defaults(), "last seat expires")
	check(events.count("lost") == 7 and events.count("timeout") == 2 and events.count("rejoin") == 5, "aggregated reasons")
	# The first socket to come back need not be the host. Newcomers
	# cannot claim the reservation simply by connecting ahead of it.
	var original := room.admit(111, "A")
	var guest := room.admit(112, "B")
	var owner_seat := room.suspend(111, 90000)
	var guest_seat := room.suspend(112, 90001)
	var next := room.admit(113, "C")
	check(original and guest and next and room.host == original, "empty lobby holds host")
	check(room.reclaim(guest_seat,114,93000) and room.host == original and not room.members[114].ready, "guest returns first")
	check(not room.act(114, "config", Rules.defaults()).is_empty(), "no temporary config power")
	check(room.reclaim(owner_seat,115,95000) and room.host == original and room.members[115].ready, "host reclaims readiness")
	room.depart(115)
	check(room.host == next and room.members[113].ready, "explicit departure hands over immediately")
	if not failed:
		print("PASS: ", checks, " reserved seats, 3/12/25s, host, inventory, vulnerable body, results and expiry")
	quit(int(failed))
