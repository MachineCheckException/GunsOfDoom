extends RefCounted
## Local record of the user's completed friend-room matches. No names, room
## identifiers or addresses are stored. Match statistics never flow back in.
signal changed
const Honors = preload("res://logic/match_honors.gd")
const Patches = preload("res://logic/personal_patches.gd")
const Finishes = preload("res://logic/personal_finishes.gd")
const Rules = Honors.Rules
const Wire = preload("res://logic/net_wire.gd")
const FILE := "user://personal_log.json"
const VERSION := 1
const EVENINGS := 14
const MAX_BYTES := 32768
const MAX_TOTAL := 999999999
const SUMS := ["kills", "deaths", "assists", "damage", "revives"]
const COUNTS := ["matches", "wins", "ties", "bots", "best"]
var history: Array[Dictionary] = []
var unlocked := Patches.START
var patch := 0
var finish := 0
var error := ""
var _path := ""
var _protected := false
var _active := Vector3i.ZERO
var _settled := Vector3i.ZERO

static func evening(local_time: Dictionary) -> int:
	# Continue a late match night across midnight. Use wall time in the
	# device's local zone, not UTC or the server's clock.
	return clampi((Time.get_unix_time_from_datetime_dict(local_time) - 4 * 3600) / 86400, 0, 2932896)

static func date(day: int) -> String:
	var d := Time.get_date_dict_from_unix_time(day * 86400)
	return "%02d.%02d.%04d" % [d.day, d.month, d.year]

static func _integer(value: Variant, limit := MAX_TOTAL) -> bool:
	return (value is int or value is float) and value >= 0 and value <= limit and value == floor(value)

static func _read_day(source: Variant) -> Dictionary:
	if source is not Dictionary or not _integer(source.get("day"), 2932896) \
			or not _integer(source.get("arena"), 255) or not _integer(source.get("scenario"), 255):
		return {}
	var row := {"day": int(source.day), "arena": int(source.arena), "scenario": int(source.scenario)}
	for key: String in SUMS + COUNTS:
		if not _integer(source.get(key)):
			return {}
		row[key] = int(source[key])
	if not row.matches or row.wins + row.ties > row.matches or row.bots > row.matches or row.best > row.matches:
		return {}
	return row

func _load() -> bool:
	var file := FileAccess.open(_path, FileAccess.READ)
	if not file or file.get_length() > MAX_BYTES:
		return false
	var parsed := JSON.new()
	if parsed.parse(file.get_as_text()) != OK:
		return false
	var data: Variant = parsed.data
	if data is not Dictionary or not _integer(data.get("version")) or data.version != VERSION \
			or data.get("history") is not Array or data.history.size() > EVENINGS:
		return false
	var seen := {}
	var rows: Array[Dictionary] = []
	for value: Variant in data.history:
		var row := _read_day(value)
		if row.is_empty() or seen.has(row.day):
			return false
		seen[row.day] = true
		rows.append(row)
	# Journals predating badges can recover unlocks from retained evenings.
	if not _integer(data.get("unlocked", Patches.START), Patches.ALL) \
			or not _integer(data.get("finish", 0), Finishes.TITLES.size()-1) \
			or not _integer(data.get("patch", 0), Patches.TITLES.size()):
		return false
	var allowed := int(data.get("unlocked", Patches.START)) | Patches.START
	for row in rows:
		allowed |= Patches.earned(row)
	var choice := int(data.get("patch", 0))
	if not Patches.available(allowed, choice):
		return false
	history = rows
	unlocked = allowed
	patch = choice
	finish = int(data.get("finish", 0))
	return true

func open(path := FILE) -> void:
	leave()
	_path = path
	history.clear()
	unlocked = Patches.START
	patch = 0
	finish = 0
	_protected = not path.is_empty() and FileAccess.file_exists(path) and not _load()
	error = "Ошибка чтения. Файл не изменён." if _protected else ""
	changed.emit()

func _store() -> bool:
	if _path.is_empty():
		return true
	var temporary := _path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if not file:
		return false
	var payload := {"version": VERSION, "history": history, "unlocked": unlocked, "patch": patch, "finish": finish}
	var ok := file.store_string(JSON.stringify(payload))
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	var src := ProjectSettings.globalize_path(temporary)
	if ok and DirAccess.rename_absolute(src, ProjectSettings.globalize_path(_path)) == OK:
		return true
	DirAccess.remove_absolute(src)
	return false

func _save() -> void:
	if not _protected:
		error = "" if _store() else "Не удалось сохранить изменения."
	changed.emit()

func select_patch(id: int) -> bool:
	if not Patches.available(unlocked, id):
		return false
	if patch != id:
		patch = id
		_save()
	return true

func select_finish(id: int) -> bool:
	if id < 0 or id >= Finishes.TITLES.size():
		return false
	if finish != id:
		finish = id
		_save()
	return true

func clear() -> bool:
	var previous := history
	var old_unlocked := unlocked
	var old_patch := patch
	var old_finish := finish
	history = []
	unlocked = Patches.START
	patch = 0
	finish = 0
	if not _store():
		history = previous
		unlocked = old_unlocked
		patch = old_patch
		finish = old_finish
		error = "Не удалось очистить журнал."
		changed.emit()
		return false
	_protected = false
	error = ""
	changed.emit()
	return true

func leave() -> void:
	_active = Vector3i.ZERO
	_settled = Vector3i.ZERO

func update(state: Dictionary, day := -1) -> void:
	var phase: int = state.get("phase", -1)
	if phase not in [Rules.LIVE, Rules.RESULTS]:
		_active = Vector3i.ZERO
		return
	var key := Vector3i(state.get("round_id", 0), state.get("start_tick", 0), state.get("you", 0))
	if not key.z or key == _settled or Rules.training(state.rules):
		return
	if phase == Rules.LIVE:
		_active = key
		return
	# RESULTS is also sent on readiness, voting and reconnect. Only consume
	# an observed LIVE once, even when the map changes after a vote.
	if key != _active:
		return
	var player := Rules.player(state, key.z)
	if player.is_empty() or player.get("left", false):
		return
	_active = Vector3i.ZERO
	_settled = key
	_record(state, player, evening(Time.get_datetime_dict_from_system()) if day < 0 else day)
	_save()

func _record(state: Dictionary, me: Dictionary, day: int) -> void:
	var row := {"day": day}
	for prior in history:
		if prior.day == day:
			if prior.matches >= MAX_TOTAL:
				return
			row = prior
			history.erase(prior)
			break
	for key: String in SUMS:
		row[key] = clampi(row.get(key, 0) + me.get(key, 0), 0, MAX_TOTAL)
	var side: int = me.slot
	if Rules.co_op(state.rules):
		side = 0
	elif state.rules.mode == Rules.TEAMS or Rules.infection(state.rules):
		side = me.get("team", Wire.side(me.slot))
	var bots := Rules.co_op(state.rules)
	for player: Dictionary in state.players:
		if not player.id:
			bots = true
			break
	row.arena = Rules.arena(state.rules)
	row.scenario = Rules.scenario(state.rules)
	row.matches = row.get("matches", 0) + 1
	row.wins = row.get("wins", 0) + int(side == state.winner)
	row.ties = row.get("ties", 0) + int(state.winner < 0)
	row.bots = row.get("bots", 0) + int(bots)
	row.best = row.get("best", 0) + int(me in Honors.evaluate(state).players)
	unlocked |= Patches.earned(row)
	history.push_front(row)
	if history.size() > EVENINGS:
		history.pop_back()
