extends "res://tests/personal_ui.gd"
## Permanent, local achievements must outlive the 14-day journal window.
const Patches = Book.Patches

func _earn(local: Book) -> void:
	var state := _round(true, 3)
	var me := Rules.player(state, state.you)
	me.assists = 1
	_result(local, state, me.slot)
	_check(local.unlocked == 3, "first match")
	for n in 2:
		state.round_id += 1
		_result(local, state, me.slot)
	_check(local.unlocked == 0b100111, "three wins, three assists in one evening")
	state.round_id += 1
	state.rules = Rules.preset(Rules.SURVIVAL)
	me.revives = 1
	_result(local, state, 0)
	_check(local.unlocked == Patches.ALL, "top player and revive")

func _saved_patches() -> void:
	var path := "user://patch-test-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var local := Book.new()
	local.open(path)
	_check(Patches.ALL + 1 == 1 << Patches.TITLES.size(), "mask")
	_check(Patches.THREAD.size() == Patches.TITLES.size() and Patches.GOALS.size() == Patches.TITLES.size(), "metadata")
	_check(not local.patch and local.unlocked == Patches.START, "starter")
	for bad: int in [-100, -1, 2, 4, 6, 7, 100000]:
		_check(not local.select_patch(bad) and not local.patch, "locked or invalid")
	_earn(local)
	_put(path, JSON.stringify({"version": 1, "history": local.history}))
	local.open(path)
	_check(local.unlocked == Patches.ALL and not local.patch, "migrate journal")
	_check(local.select_patch(5), "wear")
	var state := _round(true, 3)
	var me := Rules.player(state, state.you)
	me.assists = 0
	for n in Book.EVENINGS:
		state.round_id += 1
		_result(local, state, 0, TODAY+n+1)
	local.open(path)
	_check(local.unlocked == Patches.ALL and local.patch == 5, "older achievement kept")
	for row in local.history:
		_check(not row.revives and not row.assists and not row.wins, "expired record")
	local._path = path + "/unwritable"
	_check(not local.clear() and local.patch == 5 and local.unlocked == Patches.ALL, "failed wipe rollback")
	local.open(path)
	_check(local.select_patch(0) and not local.patch and local.unlocked == Patches.ALL, "take off")
	_check(local.clear(), "wipe")
	local.open(path)
	_check(not local.patch and local.unlocked == Patches.START and local.history.is_empty(), "cleared all")
	for entry: Array in [["unlocked", -1],["unlocked",64],["unlocked","3"],["patch",2],["patch",1.3],["patch",[]]]:
		var payload := {"version":1,"history":[]}
		payload[entry[0]] = entry[1]
		var raw := JSON.stringify(payload)
		_put(path, raw)
		local.open(path)
		_check(not local.patch and not local.error.is_empty(), "bad optional value")
		local.select_patch(1)
		_check(FileAccess.get_file_as_string(path) == raw, "protect invalid save")
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "temporary journal")

func _pick() -> void:
	run.open_settings()
	_key(KEY_9)
	_hit(panel.button("patches"))
	_check(panel.tab == "patches", "patch list")
	await _capture("locked")
	for i in Patches.TITLES.size():
		_check(panel.measure(Patches.GOALS[i], 10) < 90, "goal fits")
		_check(panel.measure(Patches.TITLES[i], 14, true) < 90, "name fits")
		_check(panel.button("patch_%d" % (i+1)).has_area() == (i == 0), "locked button")
	_hit(panel.button("patch_1"))
	_check(book.patch == 1 and panel.button("clear_log").has_area(), "starter with no history")
	var locked := panel.get_global_transform() * (panel._offset + panel._card(2).get_center() * panel._zoom)
	_point(locked, true)
	_point(locked, false)
	_check(book.patch == 1, "locked tap ignored")
	_hit(panel.button("patch_1"))
	_check(not book.patch and not panel.button("clear_log").has_area(), "take off without wiping")
	_earn(book)
	_hit(panel.button("patch_6"))
	_check(book.patch == 6, "wear by pointer")
	await _capture("patches")
	_key(KEY_1)
	_check(panel.tab == "journal" and panel.visible, "go to evenings")
	_key(KEY_2)
	# Tab goes to Back first, then the two tabs, then available patches.
	for i in panel._keys.find("patch_4")+1:
		_key(KEY_TAB)
	_key(KEY_ENTER)
	_check(book.patch == 4 and panel.tab == "patches", "keyboard wear")
	_key(KEY_ENTER)
	_check(not book.patch, "keyboard remove")
	_key(KEY_ENTER)
	_check(book.patch == 4, "keyboard reapply")
	_key(KEY_ESCAPE)
	run.navigate_back()

func _post_match() -> void:
	var state := _round(false, 5)
	state.phase = Rules.RESULTS
	state.winner = 0
	_show_results(state)
	var recap := board.moments
	var album := recap.collection
	var before := state.duplicate(true)
	var strength := run.runner.hp
	var weapon := run.runner.weapon
	var credits := run.runner.credits
	_check(album.book.patch == 4, "selection visible from moments")
	await _capture("badge")
	_key(KEY_C)
	_hit(album.button("patches"))
	for bounds: Vector2 in SIZES:
		recap.place(bounds * .5, minf(1, minf(bounds.x / 480.0, bounds.y / 270.0)))
		_bounds(album, Rect2(Vector2.ZERO, bounds))
		_hit(album.button("patch_5"))
		_check(book.patch == 5, "transformed target")
		_hit(album.button("patch_1"))
	_hit(album.button("back"))
	_check(recap.visible and not album.visible and book.patch == 1, "return with starter")
	_check(run.runner.hp == strength and run.runner.weapon == weapon and run.runner.credits == credits, "unchanged combat")
	_check(state == before and not run.online, "unchanged match data")
	await _capture("sunset")

func _run() -> void:
	_saved_patches()
	await _start_ui()
	await _pick()
	await _post_match()
	_finish_ui("personal patches")
