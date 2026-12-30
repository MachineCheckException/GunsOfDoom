extends RefCounted
## Two bytes per game, plus a bounded copy of each departed player's name.
## Names of connected and reconnecting players already travel in the roster.
const Bracket = preload("res://logic/tournament_bracket.gd")
const Rules = preload("res://logic/party_rules.gd")
const NICK := Rules.MAX_NAME * 2
const MAX_BYTES := 3 + 2 * 7 + Bracket.MAX_PLAYERS * (1 + NICK)

static func _integer(value: Variant, lo: int, hi: int) -> bool:
	return value is int and value >= lo and value <= hi

static func _valid(draw: Dictionary) -> bool:
	if draw.get("games") is not Array or draw.games.size() not in [1,3,7]:
		return false
	var games: Array = draw.games
	if not _integer(draw.get("index"), 0, games.size()) or not _integer(draw.get("gone"), 0, 255) \
			or draw.get("labels") is not Dictionary or draw.labels.size() > Bracket.MAX_PLAYERS:
		return false
	var seen := 0
	var count := 0
	var early := int((games.size()+1)/2)
	for i in games.size():
		if games[i] is not Dictionary:
			return false
		var row: Dictionary = games[i]
		var need := 2 if i == games.size()-1 else 1
		for field: String in ["first","second","winner"]:
			if not _integer(row.get(field),-1,7):
				return false
		if not _integer(row.get("left"),0,need) or not _integer(row.get("right"),0,need):
			return false
		if i < early:
			if row.first < 0:
				return false
			for slot: int in [row.first, row.second]:
				if slot < 0:
					continue
				if seen & (1 << slot):
					return false
				seen |= 1 << slot
				count += 1
		else:
			var child := 2*(i-early)
			if row.first != games[child].winner or row.second != games[child+1].winner:
				return false
		if row.left and row.first < 0 or row.right and row.second < 0:
			return false
		if i >= draw.index:
			if row.winner != -1 or row.left >= need or row.right >= need:
				return false
			if i == draw.index:
				if Bracket.remaining(row, draw.gone).size() != 2:
					return false
			elif row.left or row.right:
				return false
		elif row.left >= need or row.right >= need:
			if row.left == row.right or row.winner != (row.first if row.left > row.right else row.second):
				return false
		else:
			# A disconnected winner may subsequently have left. What matters
			# is that the unplayed opposite seat was empty or forfeited.
			if row.winner >= 0 and row.winner not in [row.first, row.second]:
				return false
			for slot in Bracket.remaining(row, draw.gone):
				if slot != row.winner:
					return false
	if count <= early or draw.gone & ~seen:
		return false
	var named := 0
	for slot in draw.labels:
		if not _integer(slot, 0, 7):
			return false
		var nick: Variant = draw.labels[slot]
		if nick is not String or nick.is_empty() or nick != Rules.clean(nick):
			return false
		named |= 1 << slot
	return named == draw.gone

static func pack(state: Dictionary) -> PackedByteArray:
	var data := PackedByteArray()
	if state.get("bracket") is not Dictionary or not _valid(state.bracket):
		return data
	var draw: Dictionary = state.bracket
	data.append_array(PackedByteArray([draw.games.size(), draw.index, draw.gone]))
	for row: Dictionary in draw.games:
		data.append((row.first+1) | ((row.second+1) << 4))
		data.append(row.left | (row.right << 2) | ((row.winner+1) << 4))
	for slot in Bracket.MAX_PLAYERS:
		if draw.gone & (1 << slot):
			var bytes: PackedByteArray = draw.labels[slot].to_utf8_buffer()
			data.append(bytes.size())
			data.append_array(bytes)
	return data

static func unpack(data: PackedByteArray) -> Dictionary:
	if data.size() < 5 or data.size() > MAX_BYTES or data[0] not in [1,3,7] or data.size() < 3 + data[0]*2:
		return {}
	var games: Array[Dictionary] = []
	var at := 3
	for i in data[0]:
		games.append({"first": (data[at]&15)-1, "second": (data[at]>>4)-1,
				"left": data[at+1]&3, "right": (data[at+1]>>2)&3, "winner": (data[at+1]>>4)-1})
		at += 2
	var labels: Dictionary[int,String] = {}
	for slot in Bracket.MAX_PLAYERS:
		if not data[2] & (1 << slot):
			continue
		if at >= data.size() or data[at] < 1 or data[at] > NICK or at+1+data[at] > data.size():
			return {}
		var size := data[at]
		at += 1
		var bytes := data.slice(at, at+size)
		var name := bytes.get_string_from_utf8()
		if name.to_utf8_buffer() != bytes:
			return {}
		labels[slot] = name
		at += size
	var draw := {"games": games, "index": data[1], "gone": data[2], "labels": labels}
	return {"bracket": draw} if at == data.size() and _valid(draw) else {}
