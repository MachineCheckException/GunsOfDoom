extends SceneTree
## Only the server can spend a life or issue a replacement cartridge.
const Match = preload("res://logic/party_match.gd")
const Packet = preload("res://logic/party_wire.gd")
const Rules = Packet.Rules
const Wire = Packet.Wire
const Guns = Wire.Ballistics
var room := Match.new()
var checks := 0
var failed := false

func _initialize() -> void:
	root.add_child(room)
	_run.call_deferred()

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL chamber: ", why)
		failed = true

func _run() -> void:
	for id in [Rules.CHAMBER, Rules.CHAMBER_MID]:
		var card := Rules.preset(id)
		for p in range(1, card.size + 1):
			room.admit(p, "P%d" % p)
		check(room.act(1, "config", card).is_empty(), "card")
		for p in range(2, card.size + 1):
			room.act(p, "ready", {"ready": true})
		check(room.act(1, "start", {}).is_empty(), "start")
		room.tick = room.start_tick
		room.step(1.0 / Wire.HZ)
		check(room.fighters.size() == card.size and room.phase == Rules.LIVE, "roster")
		var a := room.fighters[1]
		var b := room.fighters[2]
		var body := a.body
		check(body.one_round and body.ammo() == 1 and body.has_weapon(Guns.BLADE) and body.credits == 0, "kit")
		check(not room.buy(a, Wire.buy(a.life, 1)), "shop")
		var whole := Wire.players(Wire.state(room.tick, room.fighters.values(), room.scores), true)
		var quick := Packet.Frame.players(Packet.Frame.encode(room.tick, room.fighters.values(), room.scores), true)
		check(whole.size() == card.size and quick.size() == card.size and whole[0].extra == quick[0].extra, "packets")
		body.magazines[Guns.PISTOL - 1] = 2
		check(not Wire.valid_gear(body.gear(), 0, body.weapon, false, body.extra_gear()), "two rounds rejected")
		body.restore_gear(whole[0])
		# Isolate this volley beyond the roof of the actual playing field.
		var start := Vector3(0, 60, 0)
		room._start_life(a, 0, start, 0.0)
		room._fire(a, [a])
		for i in 200:
			body.replay_equipment(Guns.PISTOL, true, true)
		check(body.ammo() == 0 and not body.can_fire() and body.reload_ticks == 0, "no reload on miss")
		body.select(Guns.BLADE, null)
		for life in 3:
			room.tick += 100
			a.view_tick = room.tick
			var distance := 1.15 if life == 0 else 4.0
			room._start_life(b, 1, start + Vector3.RIGHT * distance, PI)
			b.history.record(room.tick, b.body.position, false)
			body.cooldown = 0
			body.pitch = -0.15 if not life else -0.29
			if life:
				body.select(Guns.PISTOL, null)
				for i in Match.Runner.SWAP_TICKS:
					body.replay_equipment(body.weapon, false, false)
			room._fire(a, [a, b])
			check(b.deaths == life + 1 and b.body.hp == 0, "lethal shot %d" % life)
			check(body.magazines[Guns.PISTOL - 1] == 1 and body.credits == 0, "one round restored %d" % life)
			room._die(b, a)
			check(b.deaths == life + 1 and a.kills == life + 1, "double award")
			check(b.eliminated == (life == 2), "last life")
		var old := b.life
		for i in 250:
			room._move(b, 1.0 / Wire.HZ)
		check(b.life == old and b.body.hp == 0 and not room._at_limit(), "spectator until end")
		for f: Match.Fighter in room.fighters.values():
			if f != a and f != b:
				f.deaths = 2
				room._die(f, a)
		check(room._at_limit() and room._leader() == a.slot, "last survivor")
		room.step(1.0 / Wire.HZ)
		check(room.phase == Rules.RESULTS and room.state().winner == a.slot, "result")
		for p in room.members.keys():
			room.depart(p)
	if not failed:
		print("PASS chamber both arenas, idle reload, melee, leg shots, packets, three lives, end: ", checks)
	quit(int(failed))
