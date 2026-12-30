extends RefCounted
## Optional room extension: no bytes for ordinary matches. Each member entry
## fits in a byte: six bits of room ID and two of victories or ballot index.
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const SERIES := 1
const POLL := 2
const CHANGED := 4
const FINISHED := 8
const MAX_BYTES := 12 + 2 * Wire.TEAM_SLOTS

static func _integer(value: Variant, low: int, high: int) -> bool:
	return value is int and value >= low and value <= high

static func _arena(value: Variant) -> bool:
	return value is int and Rules.arena_capacity(value) > 0

static func _append_members(data: PackedByteArray, members: Dictionary, arenas: Array, played: int) -> bool:
	if members.size() > Wire.TEAM_SLOTS:
		return false
	data.append(members.size())
	for id in members:
		if not _integer(id, 1, Wire.TEAM_SLOTS):
			return false
	var ids := members.keys()
	ids.sort()
	for id: int in ids:
		var item: Variant = members[id]
		if not item is int:
			return false
		var value: int = item if arenas.is_empty() else arenas.find(item)
		if value < 0 or value > mini(3, played):
			return false
		data.append(id | (value << 6))
	return true

static func _totals(arenas: Array, ballots: Dictionary) -> Array[int]:
	var totals: Array[int] = [0, 0, 0]
	for id: int in ballots:
		totals[arenas.find(ballots[id])] += 1
	return totals

static func pack(state: Dictionary) -> PackedByteArray:
	var empty := PackedByteArray()
	if not (state.get("series", {}) is Dictionary) or not (state.get("poll", {}) is Dictionary):
		return empty
	var series: Dictionary = state.get("series", {})
	var poll: Dictionary = state.get("poll", {})
	if series.is_empty() and poll.is_empty():
		return empty
	var data := PackedByteArray([0])
	if not series.is_empty():
		if not _integer(series.get("played"), 0, 0xffffffff) or not _integer(series.get("red"), 0, 3) \
				or not _integer(series.get("yellow"), 0, 3) or series.red + series.yellow > series.played \
				or not (series.get("wins") is Dictionary) or not (series.get("changed") is bool) \
				or not (series.get("finished") is bool) or (series.changed and series.finished):
			return empty
		data[0] = SERIES | (CHANGED if series.changed else 0) | (FINISHED if series.finished else 0)
		data.resize(6)
		data.encode_u32(1, series.played)
		data[5] = series.red | (series.yellow << 2)
		if not _append_members(data, series.wins, [], series.played):
			return empty
	if not poll.is_empty():
		if not _integer(poll.get("seconds"), 1, 15) or not (poll.get("arenas") is Array) or poll.arenas.size() != 3 \
				or not (poll.get("ballots") is Dictionary) or not (poll.get("votes") is Array) or poll.votes.size() != 3:
			return empty
		data[0] |= POLL
		data.append(poll.seconds)
		for arena in poll.arenas:
			if not _arena(arena) or poll.arenas.count(arena) != 1:
				return empty
			data.append(arena)
		if not _append_members(data, poll.ballots, poll.arenas, 2):
			return empty
		var totals := _totals(poll.arenas, poll.ballots)
		for i in 3:
			if not (poll.votes[i] is int) or poll.votes[i] != totals[i]:
				return empty
	return data

static func _read_members(data: PackedByteArray, at: int, out: Dictionary, arenas: Array, played: int) -> int:
	if at >= data.size() or data[at] > Wire.TEAM_SLOTS or at + 1 + data[at] > data.size():
		return -1
	var count := data[at]
	var last := 0
	at += 1
	for i in count:
		var id := data[at] & 63
		var value := data[at] >> 6
		if id <= last or id > Wire.TEAM_SLOTS or value > played:
			return -1
		out[id] = value if arenas.is_empty() else arenas[value]
		last = id
		at += 1
	return at

static func unpack(data: PackedByteArray) -> Dictionary:
	if data.is_empty() or data.size() > MAX_BYTES:
		return {}
	var mask := data[0]
	if not (mask & (SERIES | POLL)) or mask & ~15 or ((mask & (CHANGED | FINISHED)) and not (mask & SERIES)) \
			or ((mask & CHANGED) and (mask & FINISHED)):
		return {}
	var state := {}
	var at := 1
	if mask & SERIES:
		if data.size() < 7 or data[5] & 0xf0:
			return {}
		var played := data.decode_u32(1)
		var red := data[5] & 3
		var yellow := data[5] >> 2
		if red + yellow > played:
			return {}
		var wins: Dictionary[int, int] = {}
		at = _read_members(data, 6, wins, [], played)
		if at < 0:
			return {}
		state.series = {"played": played, "red": red, "yellow": yellow, "wins": wins,
				"changed": bool(mask & CHANGED), "finished": bool(mask & FINISHED)}
	if mask & POLL:
		if data.size() < at + 5 or data[at] < 1 or data[at] > 15:
			return {}
		var seconds := data[at]
		var arenas: Array[int] = []
		for i in 3:
			var arena := data[at + i + 1]
			if not _arena(arena) or arena in arenas:
				return {}
			arenas.append(arena)
		var ballots: Dictionary[int, int] = {}
		at = _read_members(data, at + 4, ballots, arenas, 2)
		if at < 0:
			return {}
		state.poll = {"seconds": seconds, "arenas": arenas, "votes": _totals(arenas, ballots), "ballots": ballots}
	return state if at == data.size() else {}
