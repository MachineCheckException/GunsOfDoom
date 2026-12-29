extends RefCounted
## Rules shared by the host controls, the packet reader and the match authority.
const LOBBY := 0
const COUNTDOWN := 1
const LIVE := 2
const RESULTS := 3
const TEAMS := 0
const FFA := 1
const NONE := 0
const TIME := 1
const LIMIT := 2
const LEFT := 3
const TEAM_SIZES := [1, 2, 3, 4, 5, 6, 10, 15, 30]
const FFA_SIZES := [2, 3, 4, 5, 6, 8, 10, 12]
const MINUTES := [3, 5, 10, 15, 0]
const LIMITS := [10, 25, 50, 100, 0]
const CASH := [0, 150, 400, 1000]
const MAX_NAME := 12

static func defaults() -> Dictionary:
	return {"mode": TEAMS, "size": 3, "bots": true, "minutes": 5, "limit": 25, "cash": 0}

static func sizes(mode: int) -> Array:
	return TEAM_SIZES if mode == TEAMS else FFA_SIZES

static func valid(r: Dictionary) -> bool:
	if r.size() != 6 or not (r.get("bots") is bool):
		return false
	for key in ["mode", "size", "minutes", "limit", "cash"]:
		if not (r.get(key) is int):
			return false
	return r.mode in [TEAMS, FFA] and r.size in sizes(r.mode) and (r.mode == TEAMS or not r.bots) \
			and r.minutes in MINUTES and r.limit in LIMITS and (r.minutes + r.limit > 0) and r.cash in CASH

static func capacity(r: Dictionary) -> int:
	return r.size * (2 if r.mode == TEAMS else 1)

static func clean(value: String) -> String:
	var name := ""
	for i in mini(value.length(), 96):
		var c := value.unicode_at(i)
		if (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) \
				or (c >= 1040 and c <= 1103) or c in [1025, 1105, 45, 95] \
				or (c == 32 and not name.is_empty() and not name.ends_with(" ")):
			name += value[i]
			if name.length() == MAX_NAME:
				break
	return name.strip_edges()

static func player(state: Dictionary, id: int) -> Dictionary:
	if id > 0:
		for row: Dictionary in state.get("players", []):
			if row.id == id:
				return row
	return {}

static func by_slot(state: Dictionary, slot: int) -> Dictionary:
	for row: Dictionary in state.get("players", []):
		if row.slot == slot:
			return row
	return {}

static func clock(seconds: int) -> String:
	return "%02d:%02d" % [seconds / 60, seconds % 60]
