extends RefCounted
## Low-rate room traffic stays out of the 35 Hz motion stream. Reliable
## fragments have their own tag and assembly so a roster can't evict a frame.
const Wire = preload("res://logic/net_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const Rules = preload("res://logic/party_rules.gd")
enum Kind { JOIN = 32, ADMIT, ACTION, ROOM, PIECE, NOTICE, PING, RESUME, WAIT, REQUESTS, HOLD }
enum ErrorCode { BUSY = 61, FULL, VERSION, BAD_NAME, TICKET, EXPIRED, DENIED }
const MAP_CARD := 253
const PROOF_BYTES := 16
const VERSION := 19
const Extras = preload("res://logic/room_extras.gd")
const EXTENSIONS := 128
const MAX_REQUESTS := 12
const AWAY := 128
const COMMANDS := ["config", "team", "ready", "start", "again", "lobby", "approval", "answer", "move", "series", "poll", "vote"]
const MAX_NICK_BYTES := 2 * Rules.MAX_NAME
const MAX_TEXT := 144
const HEADER := 37
const ROW := 13
const READY := 64
const LEFT := 128

static func resume(number: int, round_id: int, proof: PackedByteArray) -> PackedByteArray:
	if proof.size() != PROOF_BYTES or number < 1 or number > Wire.TEAM_SLOTS:
		return PackedByteArray()
	var data := Wire.packet(Kind.RESUME, 7)
	data[1] = VERSION
	data[2] = number
	data.encode_u32(3, round_id)
	data.append_array(proof)
	return data

static func join(nick: String) -> PackedByteArray:
	var data := Wire.packet(Kind.JOIN, 7)
	data.encode_u32(1, Wire.MAGIC)
	data[5] = Wire.REVISION
	data[6] = VERSION
	data.append_array(Rules.clean(nick).to_utf8_buffer())
	return data

static func invitation(nick: String, ticket: PackedByteArray) -> PackedByteArray:
	if ticket.size() != 16:
		return PackedByteArray()
	var payload := join(nick)
	return payload.slice(0, 1) + ticket + payload.slice(1)

static func nickname(data: PackedByteArray) -> String:
	if data.size() < 8 or data.size() > 7 + MAX_NICK_BYTES or data[0] != Kind.JOIN \
			or data.decode_u32(1) != Wire.MAGIC or data[5] != Wire.REVISION or data[6] != VERSION:
		return ""
	return _name(data.slice(7))

static func _name(raw: PackedByteArray) -> String:
	var text := Rules.clean(raw.get_string_from_utf8())
	return text if text.to_utf8_buffer() == raw else ""

static func hold(life: int, held: bool) -> PackedByteArray:
	var data := Wire.packet(Kind.HOLD, 6)
	data.encode_u32(1, life)
	data[5] = int(held)
	return data

static func notice(text: String) -> PackedByteArray:
	var data := Wire.packet(Kind.NOTICE, 1)
	data.append_array(text.left(MAX_TEXT / 2).to_utf8_buffer())
	return data

static func _put_rules(data: PackedByteArray, at: int, r: Dictionary) -> void:
	data[at] = r.mode
	data[at + 1] = r.size
	data[at + 2] = int(r.bots)
	data[at + 3] = r.minutes
	data[at + 4] = r.limit
	data[at + 5] = Rules.CASH.find(r.cash)
	data[at + 6] = Rules.scenario(r)
	if data[at + 6] and r.has("arena"):
		data[at + 6] = MAP_CARD
		data.append(Rules.scenario(r))
		data.append(r.arena)
	elif not data[at + 6] and r.size() > 6:
		data[at + 6] = Rules.Options.CUSTOM
		Rules.Options.append(data, r)

static func _rules(data: PackedByteArray, at: int, extension: int) -> Dictionary:
	if data[at + 2] > 1 or data[at + 5] >= Rules.CASH.size():
		return {}
	var r := {"mode": data[at], "size": data[at + 1], "bots": bool(data[at + 2]),
			"minutes": data[at + 3], "limit": data[at + 4], "cash": Rules.CASH[data[at + 5]]}
	if data[at + 6] == MAP_CARD:
		if extension + 2 > data.size():
			return {}
		r.scenario = data[extension]
		r.arena = data[extension + 1]
		extension += 2
	elif data[at + 6] == Rules.Options.CUSTOM:
		extension = Rules.Options.read(data, extension, r)
		if extension < 0:
			return {}
	elif data[at + 6]:
		r.scenario = data[at + 6]
	return {"rules": r, "next": extension} if Rules.valid(r) else {}

static func request_list(queue: Dictionary) -> PackedByteArray:
	var data := Wire.packet(Kind.REQUESTS, 2)
	data[1] = queue.size()
	for entry: Dictionary in queue.values():
		var nick: PackedByteArray = entry.name.to_utf8_buffer()
		var at := data.size()
		data.resize(at + 3)
		data.encode_u16(at, entry.id)
		data[at + 2] = nick.size()
		data.append_array(nick)
	return data

static func requests(data: PackedByteArray) -> Array:
	if data.size() < 2 or data[0] != Kind.REQUESTS or data[1] > MAX_REQUESTS:
		return []
	var result := []
	var seen := {}
	var at := 2
	for i in data[1]:
		if at + 3 > data.size():
			return []
		var id := data.decode_u16(at)
		var count := data[at + 2]
		at += 3
		if id == 0 or seen.has(id) or count > MAX_NICK_BYTES or count < 1 or at + count > data.size():
			return []
		var nick := _name(data.slice(at, at + count))
		if nick.is_empty():
			return []
		seen[id] = true
		result.append({"id": id, "name": nick})
		at += count
	return result if at == data.size() else []

static func action(what: String, args: Dictionary, state: Dictionary) -> PackedByteArray:
	var index := COMMANDS.find(what)
	if index < 0 or state.is_empty():
		return PackedByteArray()
	var data := Wire.packet(Kind.ACTION, 7)
	data.encode_u32(1, state.round_id)
	data[5] = state.phase
	data[6] = index
	match what:
		"config":
			if not Rules.valid(args):
				return PackedByteArray()
			data.resize(14)
			_put_rules(data, 7, args)
		"move":
			if args.size() != 2 or not (args.get("id") is int) or args.id < 1 or args.id > Wire.TEAM_SLOTS \
					or not (args.get("team") is int) or args.team not in [0, 1]:
				return PackedByteArray()
			data.append(args.id)
			data.append(args.team)
		"series":
			if args.size() != 1 or not (args.get("keep") is bool):
				return PackedByteArray()
			data.append(int(args.keep))
		"poll":
			if not args.is_empty():
				return PackedByteArray()
		"vote":
			if args.size() != 1 or not (args.get("arena") is int) or Rules.arena_capacity(args.arena) <= 0:
				return PackedByteArray()
			data.append(args.arena)
		"team":
			if args.get("team") not in [0, 1]:
				return PackedByteArray()
			data.append(args.team)
		"approval":
			if not args.get("enabled") is bool:
				return PackedByteArray()
			data.append(int(args.enabled))
		"answer":
			if not args.get("id") is int or args.id < 1 or args.id > 65535 or not args.get("allow") is bool:
				return PackedByteArray()
			data.resize(10)
			data.encode_u16(7, args.id)
			data[9] = int(args.allow)
		"ready":
			if not (args.get("ready") is bool):
				return PackedByteArray()
			data.append(int(args.ready))
	return data

static func request(data: PackedByteArray, round_id: int, phase: int) -> Dictionary:
	if data.size() < 7 or data[0] != Kind.ACTION or data.decode_u32(1) != round_id \
			or data[5] != phase or data[6] >= COMMANDS.size():
		return {}
	var what: String = COMMANDS[data[6]]
	var args := {}
	match what:
		"config":
			if data.size() < 14:
				return {}
			var config := _rules(data, 7, 14)
			if config.is_empty() or config.next != data.size():
				return {}
			args = config.rules
		"approval":
			if data.size() != 8 or data[7] > 1:
				return {}
			args = {"enabled": bool(data[7])}
		"answer":
			if data.size() != 10 or not data.decode_u16(7) or data[9] > 1:
				return {}
			args = {"id": data.decode_u16(7), "allow": bool(data[9])}
		"move":
			if data.size() != 9 or not data[7] or data[7] > Wire.TEAM_SLOTS or data[8] > 1:
				return {}
			args = {"id": data[7], "team": data[8]}
		"series":
			if data.size() != 8 or data[7] > 1:
				return {}
			args = {"keep": bool(data[7])}
		"vote":
			if data.size() != 8 or Rules.arena_capacity(data[7]) <= 0:
				return {}
			args = {"arena": data[7]}
		"team", "ready":
			if data.size() != 8 or data[7] > 1:
				return {}
			args = {"team": data[7]} if what == "team" else {"ready": bool(data[7])}
		_:
			if data.size() != 7:
				return {}
	return {"what": what, "args": args}

static func packets(state: Dictionary) -> Array[PackedByteArray]:
	var hint: PackedByteArray = state.hint.left(MAX_TEXT / 2).to_utf8_buffer()
	var data := Wire.packet(Kind.ROOM, HEADER)
	data.encode_u32(1, state.tick)
	data.encode_u32(5, state.round_id)
	data.encode_u32(9, state.start_tick)
	data[13] = state.phase
	data[14] = state.host
	data.encode_u16(15, state.seconds)
	data.encode_u32(17, state.red)
	data.encode_u32(21, state.yellow)
	data[25] = state.winner + 1
	data[26] = state.reason
	data[27] = int(state.can_start) | (2 if state.get("approval", false) else 0)
	_put_rules(data, 28, state.rules)
	data[35] = hint.size()
	data[36] = state.players.size()
	data.append_array(hint)
	var race := Rules.race_step(state.rules) > 0
	for p: Dictionary in state.players:
		var at := data.size()
		var nick: PackedByteArray = p.name.to_utf8_buffer()
		data.resize(at + ROW)
		data[at] = p.slot
		data[at + 1] = p.id | (AWAY if p.get("away", false) else 0)
		data[at + 2] = nick.size() | (READY if p.ready else 0) | (LEFT if p.get("left", false) else 0)
		data.encode_u16(at + 3, mini(p.kills, 65535))
		data.encode_u16(at + 5, mini(p.deaths, 65535))
		data.encode_u16(at + 7, mini(p.assists, 65535))
		data.encode_u32(at + 9, p.damage)
		if race:
			data.append(p.get("progress", 0))
		data.append_array(nick)
	if Extras.append(data, state):
		data[27] |= EXTENSIONS
	return Frame.packets(data, Kind.PIECE)

static func state(data: PackedByteArray, you: int) -> Dictionary:
	if data.size() < HEADER or data[0] != Kind.ROOM or data.size() > Wire.TEAM_STATE_BYTES \
			or data[13] > Rules.RESULTS or data[14] < 1 or data[14] > Wire.TEAM_SLOTS \
			or data[26] > Rules.LEFT or (data[27] & ~EXTENSIONS) > 3 or data[35] > MAX_TEXT or you < 1 or you > Wire.TEAM_SLOTS:
		return {}
	var config := _rules(data, 28, HEADER)
	if config.is_empty():
		return {}
	var r: Dictionary = config.rules
	var hint_at: int = config.next
	var count := data[36]
	var at := hint_at + data[35]
	if r.is_empty() or count < 1 or count > Rules.capacity(r) or at + count * (ROW + 1) > data.size():
		return {}
	var race := Rules.race_step(r) > 0
	var width := ROW + int(race)
	var phase := data[13]
	var winner := data[25] - 1
	var ffa: bool = r.mode == Rules.FFA
	if winner >= (r.size if ffa else 2) or (phase != Rules.RESULTS and (winner >= 0 or data[26] != Rules.NONE)):
		return {}
	var entries: Array[Dictionary] = []
	var slots := 0
	var ids := 0
	var connected := 0
	var present := 0
	for i in count:
		if at + width >= data.size():
			return {}
		var slot := data[at]
		var away := bool(data[at + 1] & AWAY)
		var id := data[at + 1] & 127
		var size := data[at + 2] & 63
		var left := bool(data[at + 2] & LEFT)
		if slot >= Wire.TEAM_SLOTS or (slots & (1 << slot)) or id > Wire.TEAM_SLOTS \
				or (id and (ids & (1 << id))) or (not id and not r.bots) \
				or (away and (not id or left)) or (left and phase != Rules.RESULTS) or (ffa and slot >= r.size) \
				or size == 0 or size > MAX_NICK_BYTES or at + width + size > data.size():
			return {}
		var nick := _name(data.slice(at + width, at + width + size))
		if nick.is_empty():
			return {}
		slots |= 1 << slot
		ids |= 1 << id
		if not left and id:
			present |= 1 << id
		if not left and not away:
			connected |= 1 << id
		entries.append({"id": id, "slot": slot, "name": nick, "ready": bool(data[at + 2] & READY),
				"left": left, "away": away, "kills": data.decode_u16(at + 3), "deaths": data.decode_u16(at + 5),
				"assists": data.decode_u16(at + 7), "damage": data.decode_u32(at + 9)})
		if race:
			var progress := data[at + ROW]
			if progress > r.limit or progress > entries[-1].kills:
				return {}
			entries[-1].progress = progress
		at += width + size
	if not (connected & (1 << you)) or not (present & (1 << data[14])):
		return {}
	var result := {"you": you, "tick": data.decode_u32(1), "round_id": data.decode_u32(5), "start_tick": data.decode_u32(9),
			"phase": phase, "host": data[14], "seconds": data.decode_u16(15),
			"red": data.decode_u32(17), "yellow": data.decode_u32(21), "winner": winner,
			"reason": data[26], "can_start": bool(data[27] & 1), "approval": bool(data[27] & 2), "rules": r, "players": entries,
			"hint": data.slice(hint_at, hint_at + data[35]).get_string_from_utf8()}
	if data[27] & EXTENSIONS:
		if not Extras.read(data, at, result):
			return {}
		if result.has("poll") and phase != Rules.RESULTS:
			return {}
		if result.has("series") and not r.get("series", 0):
			return {}
	elif at != data.size():
		return {}
	var tournament := Rules.scenario(r) == Rules.TOURNAMENT and phase in [Rules.LIVE, Rules.RESULTS]
	if tournament != result.has("bracket"):
		return {}
	if tournament:
		var bracket: Dictionary = result.bracket
		if not result.has("objective") or (phase == Rules.RESULTS) != (bracket.index == bracket.games.size()):
			return {}
		if phase == Rules.RESULTS and winner != bracket.games[-1].winner:
			return {}
		var drawn: int = bracket.gone
		for i in int((bracket.games.size()+1)/2):
			var game: Dictionary = bracket.games[i]
			for seat: int in [game.first, game.second]:
				if seat < 0:
					continue
				if not ((slots | bracket.gone) & (1 << seat)):
					return {}
				drawn |= 1 << seat
		if slots & ~drawn or (phase == Rules.LIVE and slots & bracket.gone):
			return {}
	preload("res://logic/objective_wire.gd").apply(result)
	return result
