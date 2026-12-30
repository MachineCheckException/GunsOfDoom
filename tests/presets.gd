extends SceneTree
## The host can pick a card but cannot mix in another card's equipment.
const Rules = preload("res://logic/party_rules.gd")
const Match = preload("res://logic/party_match.gd")
const Wire = preload("res://logic/net_wire.gd")
const Guns = preload("res://logic/ballistics.gd")
var errors := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL presets: " + why)
		errors += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var duel := Rules.preset(Rules.LONG_DUEL)
	check(Rules.preset(0) == Rules.defaults() and Rules.arena(Rules.defaults()) == 0, "classic defaults")
	check(Rules.capacity(duel) == 2 and Rules.arena(duel) == 1 and Rules.fixed_weapon(duel) == 1, "duel")
	for id: int in Rules.presets():
		var card := Rules.preset(id)
		check(Rules.valid(card) and Rules.scenario(card) == id, "valid card %d" % id)
		check(not Rules.title(id).is_empty() and not Rules.summary(id).is_empty(), "description")
		if id:
			for field in ["mode", "minutes", "limit", "cash", "size", "bots"]:
				var bad := card.duplicate()
				bad[field] = not card[field] if field == "bots" else card[field] + 1
				check(Rules.valid(bad) == (field == "size" and bad.size in Rules.squad_sizes(id)), "permitted fields " + field)
	for key in [-1, 0, true, "1", 1.0, 255]:
		var broken := duel.duplicate()
		broken.scenario = key
		check(not Rules.valid(broken), "bad id")
	check(not Rules.valid(Rules.defaults().merged({"extra": 0})), "extra field")
	var match_room := Match.new()
	root.add_child(match_room)
	for id in [11, 12, 13]:
		match_room.admit(id, str(id))
	check(not match_room.act(11, "config", duel).is_empty() and match_room.members.size() == 3, "no silent eviction")
	match_room.depart(13)
	match_room.act(12, "ready", {"ready": true})
	check(match_room.act(11, "config", duel).is_empty() and not match_room.members[12].ready, "readiness reset")
	match_room.act(12, "ready", {"ready": true})
	check(match_room.act(11, "start", {}).is_empty(), "start duel")
	match_room.tick = match_room.start_tick
	match_room.step(1.0 / Wire.HZ)
	var red: Match.Fighter = match_room.fighters[11]
	var yellow: Match.Fighter = match_room.fighters[12]
	for f: Match.Fighter in [red, yellow]:
		check(f.body.hp == 100 and f.body.weapon == 1 and f.body.owned_mask == (1 | Guns.STARTER_MASK), "spawn kit")
		check(f.body.credits == 0 and f.body.armor == 0, "no money or shield")
	red.body.credits = 1000
	check(not match_room.buy(red, Wire.buy(red.life, Guns.HEAVY_SHIELD)), "reject even a funded purchase")
	check(red.body.credits == 1000 and red.body.armor == 0, "rejected purchase has no effect")
	red.body.credits = 0
	red.body.magazines[0] = 2
	red.body.reload_ticks = 40
	yellow.body.magazines[0] = 16
	match_room._die(red, yellow)
	match_room._spawn(red)
	check(red.body.magazines[0] == 30 and red.body.reload_ticks == 0 and red.body.weapon == 1, "fresh kit after death")
	check(yellow.body.magazines[0] == 16 and yellow.body.credits + red.body.credits == 0, "no remote refill or income")
	match_room.scores.assign([9, 9])
	match_room._die(yellow, red)
	match_room.tick += 1
	match_room.step(1.0 / Wire.HZ)
	check(match_room.state().reason == Rules.LIMIT and match_room.state().winner == 0, "10 to 9")
	var first_result := match_room.state()
	for i in 3:
		var old_slot: int = match_room.members[11].slot
		check(match_room.act(12, "again", {}).is_empty() and match_room.members[11].slot == old_slot, "vote preserves sides")
		check(match_room.act(11, "again", {}).is_empty() and match_room.members[11].slot != old_slot, "rematch swaps sides")
		match_room.tick = match_room.start_tick
		match_room.step(1.0 / Wire.HZ)
		var fresh: Match.Fighter = match_room.fighters[11]
		check(fresh.kills == 0 and fresh.queue.is_empty() and fresh.body.magazines[0] == 30, "clean rematch")
		check(match_room.scores == [0, 0] and match_room.state().seconds == 300 and match_room.round_id == 2 + i, "clean score and timer")
		match_room.tick += 300 * int(Wire.HZ)
		match_room.step(1.0 / Wire.HZ)
		check(match_room.state().reason == Rules.TIME and match_room.state().winner == -1, "time draw")
	check(first_result.red == 10 and first_result.yellow == 9, "first result immutable")
	match_room.act(11, "lobby", {})
	check(match_room.act(11, "config", Rules.defaults()).is_empty() and Rules.shop_enabled(match_room.rules), "return to full")
	if errors == 0:
		print("PASS: fixed cards, validation, seats, readiness and classic defaults")
	quit(int(errors > 0))
