extends SceneTree
## The host can pick a card but cannot mix in another card's equipment.
const Rules = preload("res://logic/party_rules.gd")
const Match = preload("res://logic/party_match.gd")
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
				check(not Rules.valid(bad), "immutable " + field)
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
	check(match_room.act(11, "config", Rules.defaults()).is_empty(), "return to full")
	if errors == 0:
		print("PASS: fixed cards, validation, seats, readiness and classic defaults")
	quit(int(errors > 0))
