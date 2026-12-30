extends SceneTree
## The room summary and the host's request must always decode the same way.
const Packet = preload("res://logic/party_wire.gd")
const Match = preload("res://logic/party_match.gd")
const Wire = Packet.Wire
const Rules = Packet.Rules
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
		if not failed:
			printerr("FAIL custom rules: ", why)
		failed = true

func exercise(args: Dictionary) -> void:
	var r := Rules.defaults()
	r.merge(args, true)
	var update := Packet.action("config", r, room.state())
	check(Rules.valid(r) and update.size() > 14, "valid " + str(r))
	if update.size() < 15:
		return
	var parsed := Packet.request(update, room.round_id, room.phase)
	check(parsed.get("args") == r and room.act(1, "config", r).is_empty(), "apply options")
	for n in range(13, update.size()):
		check(Packet.request(update.slice(0, n), room.round_id, room.phase).is_empty(), "truncated options")
	update.append(0)
	check(Packet.request(update, room.round_id, room.phase).is_empty(), "trailing bytes")
	var state := room.state()
	var encoded := Packet.packets(state)[0]
	var result := Packet.state(encoded, 1)
	check(result.get("rules") == r and result.get("hint") == state.hint, "guest summary")
	encoded[Packet.HEADER + 1] |= 128
	check(Packet.state(encoded, 1).is_empty(), "unknown field")

func invalid(args: Dictionary) -> void:
	var r := Rules.defaults()
	r.merge(args, true)
	check(not Rules.valid(r) and not room.act(1, "config", r).is_empty() and Packet.action("config", r, room.state()).is_empty(), "bad " + str(args))

func _run() -> void:
	room.admit(1, "Хост")
	room.admit(2, "Гость")
	room.act(2, "ready", {"ready": true})
	var order := {"id": 2, "team": 0}
	var move := Packet.action("move", order, room.state())
	check(Packet.request(move, room.round_id, room.phase).get("args") == order, "transfer packet")
	check(not room.act(2, "move", order).is_empty() and room.members[2].ready, "only host")
	check(room.act(1, "move", order).is_empty() and not room.members[2].ready and Wire.side(room.members[2].slot) == 0, "host transfer")
	for bad in [{"id": 1, "team": 1}, {"id": 4, "team": 0}, {"id": 2, "team": 2}]:
		check(not room.act(1, "move", bad).is_empty(), "illegal transfer")
	check(room.act(1, "move", {"id": 2, "team": 1}).is_empty(), "transfer back")
	for arena in Rules.Options.SIZES.size():
		if Rules.arena_capacity(arena) >= 2:
			exercise({"arena": arena, "size": 1, "bots": false, "single_primary": true, "shields": false, "limit": 20})
	for bad in [{"arena": -1}, {"arena": 1}, {"arena": 100}, {"arena": true}, {"arena": 4.0},
		{"single_primary": 1}, {"shields": 2}, {"unknown": false}, {"limit": 21}]:
		invalid(bad)
	for skill in 3:
		exercise({"skill": skill})
	for limit in 7:
		exercise({"bot_limit": limit})
	invalid({"bot_limit": 7})
	invalid({"bot_limit": -1})
	invalid({"bot_limit": 2, "bots": false})
	invalid({"skill": 3})
	invalid({"skill": 0, "bots": false})
	for item in range(1, Guns.WEAPON_COUNT + 1):
		exercise({"arsenal": 1, "kit": item})
	exercise({"arsenal": 3, "single_primary": true})
	exercise({"arsenal": 2, "allowed_mask": 5, "cash": 400})
	for bad in [{"arsenal": 1, "kit": Guns.WEAPON_COUNT + 1}, {"arsenal": 1, "cash": 400},
			{"arsenal": 2, "allowed_mask": 0}, {"arsenal": 2, "allowed_mask": -1},
			{"arsenal": 2, "allowed_mask": 1 << Guns.WEAPON_COUNT}, {"arsenal": 3, "cash": 150}, {"kit": 1}]:
		invalid(bad)
	check(not room.act(2, "config", Rules.defaults()).is_empty(), "guest")
	exercise({"arena": 4, "size": 1, "single_primary": true, "shields": false, "cash": 400, "skill": 2})
	room.act(2, "ready", {"ready": true})
	check(room.act(1, "start", {}).is_empty(), "start")
	room._launch()
	var f := room.fighters[1]
	check(room._bot_skill == 2, "server bot skill")
	check(f.body.single_primary and f.body.has_weapon(Guns.BLADE) and room.layout.arena == 4, "server slots")
	check(not room.buy(f, Wire.buy(f.life, Guns.LIGHT_SHIELD, 0)) and f.body.credits == 400, "no shields")
	check(room.buy(f, Wire.buy(f.life, 1, 0)) and f.body.credits == 250, "permitted purchase")
	room.rules = Rules.defaults().merged({"arsenal": 2, "allowed_mask": 5})
	room._spawn(f)
	f.body.credits = 400
	check(f.body.weapon == 1 and f.body.owned_mask == 1, "cheapest permitted starter")
	check(not room.buy(f, Wire.buy(f.life, 2)) and room.buy(f, Wire.buy(f.life, 3)), "restrict purchases")
	var packed := Packet.Frame.encode(room.tick, [f], room.scores)
	var full := Wire.state(room.tick, [f], room.scores)
	check(Packet.Frame.players(packed, true, false, 5).size() == 1 and Wire.players(full, true, false, 5).size() == 1, "group wire")
	check(Packet.Frame.players(packed, true, false, 1).is_empty() and Wire.players(full, true).is_empty(), "no extra guns")
	room.rules = Rules.defaults().merged({"arsenal": 3})
	room._spawn(f)
	f.body.credits = 0
	check(room.buy(f, Wire.buy(f.life, 4)) and room.buy(f, Wire.buy(f.life, Guns.HEAVY_SHIELD)), "free practice")
	room._reward(f, Guns.Income.KILL)
	check(f.body.credits == 0 and f.body.armor == 50, "no practice economy")
	room.rules = Rules.defaults().merged({"arsenal": 1, "kit": Guns.PIKE})
	room._spawn(f)
	check(f.body.weapon == Guns.PIKE and f.body.owned_mask == 8 and not room.buy(f, Wire.buy(f.life, 1)), "fixed")
	room._lobby()
	exercise({"bot_limit": 1})
	room.act(2, "ready", {"ready": true})
	check(room.act(1, "start", {}).is_empty(), "capped start")
	room._launch()
	check(room.fighters.size() == 3 and room.fighters.has(-2), "single bot on red")
	room.depart(2)
	check(room.fighters.size() == 2 and room.fighters.has(-1 - Wire.TEAM_SIZE), "one opponent after yellow leaves")
	check(room.state().players.size() == 2, "capped live roster")
	room._lobby()
	exercise({"bot_limit": 3})
	room._launch()
	check(room.fighters.size() == 4 and room.fighters.has(-2 - Wire.TEAM_SIZE), "balanced cap")
	if not failed:
		print("PASS: ", checks, " custom options, immutable cards, authority and bounded guest summary checks")
	quit(int(failed))
