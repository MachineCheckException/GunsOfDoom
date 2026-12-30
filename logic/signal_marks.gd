extends RefCounted
## A short list of confirmed positions, never references to moving players.
const Net = preload("res://logic/net_wire.gd")
const Rules = preload("res://logic/party_rules.gd")
const PER_SLOT := 2
const TICKS := int(Net.HZ * 4)
const SOLO := -2
const OFF := -1
enum Kind { HERE, A, B, COVER, HELP, ENEMY }
const TITLES := ["Метка", "На A", "На B", "Прикрой", "Нужна помощь", "Противник"]
const ICONS := ["•", "A", "B", "", "+", "!"]
const COLORS := [Color("9ddaff"), Color("ffbf64"), Color("ffbf64"),
		Color("9ddaff"), Color("7df0c0"), Color("ff866f")]
var rows: Array[Dictionary] = []

static func channel(run) -> int:
	if not run.online and not run.friends and not run.connecting and not run.bot_mode:
		return SOLO
	return side(run)

static func side(run) -> int:
	if not run.online or run.local_team not in [0, 1] or run.local_slot < 0 or run.local_slot >= Net.TEAM_SLOTS:
		return -1
	if run.friends:
		var room: Dictionary = run.arena.room_state
		if room.get("phase") != Rules.LIVE:
			return -1
		if room.get("rules", {}).get("mode", Rules.FFA) != Rules.TEAMS and not room.get("objective", {}).get("sides", false):
			return -1
		var member := Rules.by_slot(room, run.local_slot)
		if member.is_empty() or member.get("team", Net.side(run.local_slot)) != run.local_team:
			return -1
	elif Net.side(run.local_slot) != run.local_team:
		return OFF
	return run.local_team

func receive(run, slot: int, team: int, kind: int, at: Vector3) -> bool:
	if team not in [0, 1] or slot < 0 or slot >= Net.TEAM_SLOTS or team != side(run):
		return false
	var nick := "Игрок %02d" % (slot + 1)
	if run.friends:
		var member := Rules.by_slot(run.arena.room_state, slot)
		if member.is_empty() or member.get("left", false) or member.get("away", false) \
				or member.get("team", Net.side(slot)) != team:
			return false
		nick = member.name
	elif Net.side(slot) != team:
		return false
	return put(slot, team, kind, at, "Вы" if slot == run.local_slot else nick, run.ticks)

func put(slot: int, team: int, kind: int, at: Vector3, author: String, now: int) -> bool:
	if kind < 0 or kind >= TITLES.size() or not at.is_finite() or at.length() > 250:
		return false
	prune(team, now)
	var count := 0
	for i in rows.size():
		if rows[i].slot != slot:
			continue
		count += 1
		if rows[i].kind == kind or count == PER_SLOT:
			rows.remove_at(i)
			break
	rows.push_front({"slot": slot, "team": team, "kind": kind, "at": at,
			"author": author, "expires": now + TICKS})
	return true

func prune(team: int, now: int) -> bool:
	var changed := false
	for i in range(rows.size() - 1, -1, -1):
		var row := rows[i]
		if row.team != team or now >= row.expires or now < row.expires - TICKS:
			rows.remove_at(i)
			changed = true
	return changed
