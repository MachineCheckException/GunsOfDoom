extends RefCounted
## Compare the frozen result rows, never the number of notifications this
## client happened to receive. Equal contributions share the distinction.
const Rules = preload("res://logic/party_rules.gd")

static func _ranking(state: Dictionary) -> Dictionary:
	var keys: Array[String] = []
	var reason := "Сначала убийства, затем помощь и урон"
	var cooperative := false
	var objective := false
	for row: Dictionary in state.players:
		cooperative = cooperative or row.has("revives")
		objective = objective or row.has("objective")
	if Rules.race_step(state.rules):
		keys.append("progress")
		reason = "Сначала прогресс в гонке, затем убийства"
	elif Rules.chamber(state.rules):
		keys.append("lives")
		reason = "Сначала оставшиеся жизни, затем убийства"
	elif cooperative:
		keys.assign(["revives", "objective"])
		reason = "Сначала спасения, затем вклад в задачу"
	elif objective:
		keys.append("objective")
		reason = "Сначала вклад в задачу, затем убийства"
	keys.append_array(["kills", "assists", "damage"])
	return {"keys": keys, "reason": reason}

static func _value(row: Dictionary, key: String) -> int:
	if key == "lives":
		return maxi(0, Rules.LIVES - row.deaths)
	return row.get(key, 0)

static func _best(players: Array, keys: Array[String], bot: bool) -> Array[Dictionary]:
	var best: Array[Dictionary] = []
	var score: Array[int] = []
	for row: Dictionary in players:
		if (row.id == 0) != bot:
			continue
		var candidate: Array[int] = []
		for key in keys:
			candidate.append(_value(row, key))
		if candidate.max() == 0:
			continue
		if best.is_empty() or candidate > score:
			score = candidate
			best.clear()
		if candidate == score:
			best.append(row)
	best.sort_custom(func(a: Dictionary, b: Dictionary): return a.slot < b.slot)
	return best

static func evaluate(state: Dictionary) -> Dictionary:
	if state.get("phase") != Rules.RESULTS:
		return {}
	var order := _ranking(state)
	return {"reason": order.reason, "keys": order.keys, "players": _best(state.players, order.keys, false),
			"bots": _best(state.players, order.keys, true), "me": Rules.player(state, state.you)}

static func detail(winner: Dictionary, keys: Array[String]) -> String:
	var titles := {"progress": "Прогресс", "lives": "Жизни", "objective": "Задача", "revives": "Спасения",
			"kills": "Убийства", "assists": "Помощь", "damage": "Урон"}
	var notes := PackedStringArray()
	for key in keys:
		if not winner.has(key) and key != "lives":
			continue
		notes.append("%s   %d" % [titles[key], _value(winner, key)])
	return "      ".join(notes)
