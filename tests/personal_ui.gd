extends "res://tests/personal_log.gd"
## Real input routing through both the settings and friend-room results.
## Network packets are replaced with the client's own room_updated signal.
const Run = preload("res://logic/dust_run.gd")
const CollectionPanel = preload("res://logic/personal_panel.gd")
const Settings = preload("res://logic/settings_panel.gd")
var run: Run
var book: Book
var panel: CollectionPanel

func _start_ui() -> void:
	root.add_child(board)
	board.free()
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	await physics_frame
	board = run.party.board
	book = run.highlights.personal
	panel = run.settings.collection
	_check(book == panel.book and board.moments.collection.book == book, "shared collection")
	_check(book._path.is_empty() and not run.online, "automated profile")
	_check(Run.FrontMenu.HOME == ["play", "settings", "exit"], "unchanged menu")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	run._input(event)

func _point(pos: Vector2, down: bool, cancel := false, finger := 0) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if run.mobile else InputEventMouseButton.new()
	if run.mobile:
		event.index = finger
	else:
		event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.canceled = cancel
	event.position = pos
	run._input(event)

func _hit(area: Rect2) -> void:
	_check(area.has_area(), "missing button")
	_point(area.get_center(), true)
	_point(area.get_center(), false)

func _settings() -> void:
	_hit(run.front.button("settings"))
	_check(run.mode == Run.Mode.SETTINGS, "open settings")
	await _capture("options")
	var box := run.settings.rect(Settings.PERSONAL)
	box.position += run.settings._origin()
	_hit(box)
	_check(panel.visible and not panel.button("clear_log").has_area(), "empty journal")
	await _capture("empty")
	run.navigate_back()
	_check(not panel.visible and run.mode == Run.Mode.SETTINGS, "Android back to settings")
	_key(KEY_9)
	_check(panel.visible, "keyboard shortcut")
	_key(KEY_ESCAPE)
	_check(not panel.visible and run.mode == Run.Mode.SETTINGS, "escape to settings")
	run.navigate_back()

func _finished() -> Dictionary:
	var state := _round(false, 5)
	_result(book, state, -1, Book.evening(Time.get_datetime_dict_from_system()) - 1)
	state.round_id += 1
	state.phase = Rules.LIVE
	run.arena.room_updated.emit(state)
	run.highlights._evening._offer("head", {"killer": state.players[0], "weapon": 1, "tick": state.tick}, 2)
	run.highlights._replay._clip = {"test": true}
	state.phase = Rules.RESULTS
	state.winner = 0
	state.reason = Rules.LIMIT
	run.arena.room_updated.emit(state)
	run.arena.room_updated.emit(state)
	_check(book.history.size() == 2 and book.history[0].matches == 1, "one result per match")
	return state

func _show_results(state: Dictionary) -> void:
	run.party.show_room(state, false)
	run.change_mode(Run.Mode.FRIENDS)
	run.friends = true
	_hit(board.button("moments"))
	_check(board.moments.visible, "open from standings")

func _bounds(view: CollectionPanel, frame: Rect2) -> void:
	var seen: Array[Rect2] = []
	for key in view._keys:
		var box := view.button(key)
		_check(frame.encloses(box) and box.size.x >= 31.99 and box.size.y >= 31.99, "small " + key)
		for other in seen:
			_check(not other.intersects(box), "overlap " + key)
		seen.append(box)
		for pos: Vector2 in [box.position + Vector2.ONE, box.end - Vector2.ONE]:
			_check(view._target(pos) == view._keys.find(key), "hit test " + key)

func _moments(state: Dictionary) -> void:
	_show_results(state)
	var recap := board.moments
	_check(recap._keys.size() == 4, "all footer actions")
	await _capture("moments")
	_hit(recap.button("collection"))
	var album := recap.collection
	_check(album.visible and album.index == 0, "open via moments")
	await _capture("journal")
	var original := recap.position
	var scale := recap.scale.x
	for bounds: Vector2 in SIZES:
		recap.place(bounds * .5, minf(1, minf(bounds.x / 480.0, bounds.y / 270.0)))
		_bounds(album,Rect2(Vector2.ZERO,bounds))
		for key: String in recap._keys:
			var area := recap.button(key)
			_check(area.size.y >= 31.99 and Rect2(Vector2.ZERO,bounds).encloses(area), "compact footer")
			_check(recap._target(area.get_center()) == recap._keys.find(key), "footer " + key)
	recap.place(original + recap.PANEL * scale * .5, scale)
	_hit(album.button("next"))
	_check(album.index == 1, "old evening")
	_key(KEY_LEFT)
	_check(album.index == 0, "new evening")
	_key(KEY_PAGEUP)
	_check(album.index == 1, "wrap")
	_key(KEY_PAGEDOWN)
	_check(album.index == 0, "paging")
	run.navigate_back()
	_check(not album.visible and recap.visible, "back to moments")
	_key(KEY_C)
	_check(album.visible, "open by C")
	run.party.show_room(state, false)
	_check(album.visible and recap.visible, "refresh keeps journal")
	_hit(album.button("back"))
	_check(not album.visible and recap.visible, "tap back to moments")
	run.navigate_back()
	_check(not recap.visible and board.visible, "back to standings")
	run.friends = false
	run.change_mode(Run.Mode.TITLE)

func _reset() -> void:
	run.open_settings()
	var prefs := run.options.values.duplicate(true)
	_key(KEY_9)
	var original := book.history.duplicate(true)
	_key(KEY_R)
	_key(KEY_R)
	_key(KEY_2)
	_check(panel._confirm and book.history == original, "confirm before erase")
	await _capture("reset")
	_key(KEY_ENTER)
	_check(not panel._confirm and book.history == original, "default cancel")
	_hit(panel.button("clear_log"))
	run.navigate_back()
	_check(panel.visible and not panel._confirm and book.history == original, "back cancels")
	_hit(panel.button("clear_log"))
	var area := panel.button("erase_all").get_center()
	_point(area, true)
	if run.mobile:
		_point(area, false, false, 1)
		_check(panel._confirm and book.history == original, "second finger")
	_point(area, false, true)
	_check(panel._confirm and book.history == original, "canceled press")
	_point(area, true)
	_point(panel.button("cancel").get_center(), false)
	_check(panel._confirm and book.history == original, "release elsewhere")
	_hit(panel.button("erase_all"))
	_check(not panel._confirm and book.history.is_empty(), "erase on confirmation")
	_check(prefs == run.options.values and not run.online, "settings unchanged")
	_result(book, _round(), 1)
	_key(KEY_R)
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_check(book.history.is_empty() and not panel._confirm, "keyboard reset")

func _finish_ui(label: String) -> void:
	if not failures:
		print("PASS ", label, " ", checks, " checks, touch=", run.mobile)
	quit(1 if failures else 0)

func _run() -> void:
	await _start_ui()
	await _settings()
	await _moments(_finished())
	await _reset()
	_finish_ui("personal UI")
