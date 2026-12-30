extends "res://tests/party_board.gd"
## Scripted room messages only. The temporary file belongs to this process.
const Book = preload("res://logic/personal_log.gd")
const TODAY := 20817
var checks := 0

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL personal log ", label)

func _result(book: Book, state: Dictionary, winner: int, day := TODAY) -> void:
	state.phase = Rules.LIVE
	book.update(state, day)
	state.phase = Rules.RESULTS
	state.winner = winner
	book.update(state, day)

func _rooms() -> void:
	var book := Book.new()
	book.open("")
	var state := _round(false, 5)
	var me := Rules.player(state, state.you)
	state.phase = Rules.RESULTS
	book.update(state)
	_check(book.history.is_empty(), "results without a match")
	_result(book, state, 0)
	var row := book.history[0]
	_check(row.matches == 1 and row.wins == 1 and row.bots == 1 and not row.best, "team")
	for field: String in ["kills","deaths","assists","damage"]:
		_check(row[field] == me[field], "personal totals " + field)
	var frozen := book.history.duplicate(true)
	state.rules.arena = 8
	for i in 12:
		state.tick += Wire.HZ
		book.update(state, TODAY)
	_result(book, state, 0)
	_check(book.history == frozen, "heartbeat, map vote, repeated result")
	state.round_id += 1
	state.rules.arsenal = 3
	_result(book,state,0)
	_check(book.history == frozen, "training")
	state.rules.erase("arsenal")
	state.round_id += 1
	me.left = true
	_result(book,state,0)
	_check(book.history == frozen, "left before finish")
	me.erase("left")
	state.round_id += 1
	state.phase = Rules.LIVE
	book.update(state)
	book.leave()
	state.phase = Rules.RESULTS
	book.update(state)
	_check(book.history == frozen, "abandoned room")
	state = _round(true,3)
	state.round_id = 5
	state.you = 1
	_result(book,state,0)
	_check(row.wins == 2 and row.best == 1 and row.bots == 1, "FFA uses slot, not team")
	state.round_id += 1
	_result(book,state,-1)
	_check(row.matches == 3 and row.ties == 1, "draw")
	state.round_id += 1
	state.rules = Rules.preset(Rules.INFECTION)
	state.players[0].team = 1
	_result(book,state,1)
	_check(row.wins == 3, "infection uses current side")
	state.round_id += 1
	state.rules = Rules.preset(Rules.SURVIVAL)
	state.players[0].revives = 2
	_result(book,state,0)
	_check(row.wins == 4 and row.revives == 2 and row.bots == 2, "survival")
	_check(row.scenario == Rules.SURVIVAL and row.arena == Rules.arena(state.rules), "last completed mode")
	_check(book.clear(), "local reset")
	book.update(state,TODAY)
	_check(book.history.is_empty(), "reset not undone by results refresh")

func _put(path: String, data: String) -> void:
	var file := FileAccess.open(path,FileAccess.WRITE)
	_check(file != null and file.store_string(data), "prepare bad save")
	file.close()

func _disk() -> void:
	var path := "user://personal-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var book := Book.new()
	book.open(path)
	var state := _round(true,4)
	for i in Book.EVENINGS + 3:
		state.round_id += 1
		_result(book,state,0,TODAY+i)
		_check(book.error.is_empty() and not FileAccess.file_exists(path + ".tmp"), "atomic replacement")
	var newest := TODAY + Book.EVENINGS + 2
	_check(book.history.size() == Book.EVENINGS and book.history[0].day == newest and book.history[-1].day == TODAY + 3, "bounded history")
	var copy := Book.new()
	copy.open(path)
	_check(copy.history == book.history and copy.error.is_empty(), "round trip")
	state.round_id += 1
	_result(copy,state,1,newest)
	_check(copy.history.size() == Book.EVENINGS and copy.history[0].matches == 2, "same evening after restart")
	var raw := FileAccess.get_file_as_string(path)
	for player in state.players:
		_check(player.name not in raw, "name leaked")
	_check("start_tick" not in raw and "round_id" not in raw and "players" not in raw, "unexpected identifiers")
	var data := JSON.parse_string(raw) as Dictionary
	var broken := ["{broken", "null", "[]", "x".repeat(Book.MAX_BYTES + 1), '{"version":87,"history":[]}',
			'{"version":1,"history":[4]}', '{"version":"1","history":[]}']
	for entry: Array in [["kills", -1],["assists",.5],["day",1e18],["arena",{}],["wins",1234567],["ties","1"]]:
		var source := data.duplicate(true)
		source.history[0][entry[0]] = entry[1]
		broken.append(JSON.stringify(source))
	data.history[0].day = data.history[1].day
	broken.append(JSON.stringify(data))
	for invalid: String in broken:
		_put(path,invalid)
		copy.open(path)
		_check(copy.history.is_empty() and not copy.error.is_empty(), "bad data was accepted")
		_result(copy,state,0)
		_check(FileAccess.get_file_as_string(path) == invalid, "did not protect damaged or newer file")
	_check(copy.clear(), "explicit recovery")
	copy.open(path)
	_check(copy.history.is_empty() and copy.error.is_empty(), "clean file after recovery")
	_result(copy,state,0)
	copy._path = path + "/unwritable"
	_check(not copy.clear() and copy.history.size() == 1 and not copy.error.is_empty(), "unsuccessful clear rolls back")
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "temporary journal")

func _run() -> void:
	root.add_child(board)
	var time := {"year":2026,"month":12,"day":30,"hour":3,"minute":59}
	_check(Book.date(Book.evening(time)) == "29.12.2026", "after midnight")
	time.hour = 4
	time.minute = 0
	_check(Book.date(Book.evening(time)) == "30.12.2026", "evening cutoff")
	_rooms()
	_disk()
	board.free()
	if not failures:
		print("PASS personal log ", checks, " checks")
	quit(1 if failures else 0)
